// notchly-hook: el helper que los hooks de los agentes ejecutan en cada evento.
//
// Lee el JSON del evento por stdin y lo reenvía tal cual al socket de Notchly
// (~/Library/Application Support/com.notchly.Notchly/agents.sock). Si se le pasa el nombre del
// agente (`notchly-hook claude`), lo agrega como "notchly_agent".
//
// Reglas, para no molestar nunca al agente:
// - No imprime nada (en algunos eventos, lo que se imprime le llega al modelo). La excepción es
//   `beforeSubmitPrompt` de Cursor, que espera una respuesta: con `notchly-hook cursor
//   beforeSubmitPrompt` imprime {"continue":true} antes de hacer cualquier otra cosa, así el
//   mensaje sale aunque Notchly esté cerrado.
// - Con `notchly-hook claude PermissionRequest` espera la respuesta de Notchly (lo que elegiste en el
//   notch) y la imprime para Claude Code. Si Notchly está cerrado, no contestas a tiempo o eliges
//   "Terminal", no imprime nada y Claude Code pregunta en la terminal como siempre.
// - Con `notchly-hook claude AskUserQuestion` (un PreToolUse sin async, solo para esa herramienta)
//   hace lo mismo con las preguntas de Claude: espera lo que contestes en el notch y lo imprime. Agrega
//   "notchly_question":true para que Notchly lo distinga del PreToolUse de siempre.
// - Con `notchly-hook cursor beforeShellExecution|beforeMCPExecution` (permisos de Cursor) y
//   `notchly-hook <agente> AskUserQuestion` (la herramienta de preguntas de Codex, Cursor y Copilot,
//   que se niega con tu respuesta de motivo) pasa lo mismo. Cursor bloquea la acción si el hook no
//   imprime un JSON válido, así que ahí SIEMPRE se imprime algo: lo que contestes en el notch o, si no
//   hay respuesta, `{}` (sin decisión: Cursor sigue como si el hook no existiera). Nunca `allow` ni
//   `ask`: saltarían las reglas que tengas en Cursor.
// - Siempre sale con código 0, aunque Notchly esté cerrado o algo falle.
// - Tarda ~1 ms y no espera respuesta (salvo los permisos, abajo).
//
// `notchly-hook statusline [COMANDO]` es otro modo: sirve de statusline de Claude Code. Claude le pasa
// por stdin un JSON con, entre otras cosas, el uso de tus límites (`rate_limits`: la ventana de 5 horas
// y la de 7 días). Se guarda en ~/Library/Application Support/com.notchly.Notchly/usage/claude.json y
// después se ejecuta COMANDO (tu statusline de antes) con el mismo stdin, para que la línea de estado
// se vea igual. No usa el socket: funciona con Notchly cerrado.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <poll.h>
#include <time.h>
#include <errno.h>
#include <signal.h>
#include <sys/stat.h>

#define MAX_INPUT (8 * 1024 * 1024)
// Cuánto se espera tu respuesta a un permiso. El hook tiene que tener un `timeout` mayor (300 s).
#define PERMISSION_WAIT_MS (290 * 1000)
// Las preguntas esperan menos: mientras tanto, la terminal no las muestra. Su hook usa `timeout` 130.
#define QUESTION_WAIT_MS (120 * 1000)

// Lo que se imprime si no hay respuesta (NULL: nada). Solo Cursor lo necesita (ver arriba).
static const char *g_fallback = NULL;
static int g_printed = 0;

static int done(void) {
    if (g_fallback && !g_printed) {
        fputs(g_fallback, stdout);
        fflush(stdout);
        g_printed = 1;
    }
    return 0;
}

static void send_all(int fd, const char *data, size_t length) {
    while (length > 0) {
        ssize_t sent = send(fd, data, length, 0);
        if (sent <= 0) return;
        data += sent;
        length -= (size_t)sent;
    }
}

// Lee todo stdin (hasta `limit` bytes). El resultado se libera con free().
static char *read_all(size_t limit, size_t *outLength) {
    size_t capacity = 16 * 1024, length = 0;
    char *buffer = malloc(capacity + 1);
    if (!buffer) return NULL;
    ssize_t count;
    while ((count = read(STDIN_FILENO, buffer + length, capacity - length)) > 0) {
        length += (size_t)count;
        if (length == capacity) {
            if (capacity >= limit) break;
            capacity *= 2;
            char *bigger = realloc(buffer, capacity + 1);
            if (!bigger) { free(buffer); return NULL; }
            buffer = bigger;
        }
    }
    buffer[length] = 0;
    *outLength = length;
    return buffer;
}

// El objeto `{...}` que sigue a `"rate_limits":` (sin parsear todo el JSON: se cuentan las llaves,
// saltando lo que va entre comillas). Devuelve el inicio y deja en `outLength` su largo; NULL si no está.
static const char *find_rate_limits(const char *json, size_t length, size_t *outLength) {
    const char *key = strstr(json, "\"rate_limits\"");
    if (!key) return NULL;
    const char *cursor = key + strlen("\"rate_limits\"");
    const char *end = json + length;
    while (cursor < end && (*cursor == ' ' || *cursor == ':' || *cursor == '\n' || *cursor == '\t')) cursor++;
    if (cursor >= end || *cursor != '{') return NULL;
    const char *start = cursor;
    int depth = 0, inString = 0;
    for (; cursor < end; cursor++) {
        char c = *cursor;
        if (inString) {
            if (c == '\\') cursor++;
            else if (c == '"') inString = 0;
        } else if (c == '"') {
            inString = 1;
        } else if (c == '{') {
            depth++;
        } else if (c == '}' && --depth == 0) {
            *outLength = (size_t)(cursor - start) + 1;
            return start;
        }
    }
    return NULL;
}

static void make_directory(const char *path) {
    if (mkdir(path, 0700) != 0 && errno != EEXIST) return;
}

// Guarda los límites de uso de Claude de forma atómica (se escribe aparte y se renombra), para que
// Notchly nunca lea un archivo a medias.
static void save_claude_usage(const char *home, const char *limits, size_t limitsLength) {
    char directory[1024], path[1100], temporary[1120];
    snprintf(directory, sizeof directory, "%s/Library/Application Support/com.notchly.Notchly", home);
    make_directory(directory);
    snprintf(directory, sizeof directory, "%s/Library/Application Support/com.notchly.Notchly/usage", home);
    make_directory(directory);
    snprintf(path, sizeof path, "%s/claude.json", directory);
    snprintf(temporary, sizeof temporary, "%s.%d", path, (int)getpid());
    FILE *file = fopen(temporary, "w");
    if (!file) return;
    fprintf(file, "{\"at\":%ld,\"rate_limits\":", (long)time(NULL));
    fwrite(limits, 1, limitsLength, file);
    fputs("}\n", file);
    if (fclose(file) != 0 || rename(temporary, path) != 0) unlink(temporary);
}

static int run_statusline(int argc, char **argv) {
    const char *home = getenv("HOME");
    size_t length = 0;
    char *input = read_all(1024 * 1024, &length);
    if (!input) return 0;

    size_t limitsLength = 0;
    const char *limits = home ? find_rate_limits(input, length, &limitsLength) : NULL;
    if (limits && limitsLength > 2) save_claude_usage(home, limits, limitsLength);

    // Tu statusline de antes: recibe el mismo JSON y su salida es la que Claude Code muestra.
    if (argc > 2 && argv[2][0] != 0) {
        FILE *original = popen(argv[2], "w");
        if (original) {
            signal(SIGPIPE, SIG_IGN);
            fwrite(input, 1, length, original);
            pclose(original);
        }
    }
    free(input);
    return 0;
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "statusline") == 0) return run_statusline(argc, argv);

    if (argc > 2 && strcmp(argv[2], "beforeSubmitPrompt") == 0) {
        fputs("{\"continue\":true}\n", stdout);
        fflush(stdout);
    }

    if (argc > 2 && strcmp(argv[1], "cursor") == 0
        && (strcmp(argv[2], "beforeShellExecution") == 0 || strcmp(argv[2], "beforeMCPExecution") == 0
            || strcmp(argv[2], "AskUserQuestion") == 0))
        g_fallback = "{}\n";

    const char *home = getenv("HOME");
    if (!home) return done();

    // Todo el evento.
    size_t capacity = 64 * 1024, length = 0;
    char *input = malloc(capacity);
    if (!input) return done();
    ssize_t count;
    while ((count = read(STDIN_FILENO, input + length, capacity - length)) > 0) {
        length += (size_t)count;
        if (length == capacity) {
            if (capacity >= MAX_INPUT) break;
            capacity *= 2;
            char *bigger = realloc(input, capacity);
            if (!bigger) return done();
            input = bigger;
        }
    }

    struct sockaddr_un address;
    memset(&address, 0, sizeof address);
    address.sun_family = AF_UNIX;
    int written = snprintf(address.sun_path, sizeof address.sun_path,
                           "%s/Library/Application Support/com.notchly.Notchly/agents.sock", home);
    if (written <= 0 || (size_t)written >= sizeof address.sun_path) return done();

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return done();
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    if (connect(fd, (struct sockaddr *)&address, sizeof address) != 0) return done();  // Notchly cerrado

    // Con nombre de agente: "{" → "{"notchly_agent":"claude",".
    size_t start = 0;
    while (start < length && (input[start] == ' ' || input[start] == '\n' || input[start] == '\t')) start++;
    int asksPermission = argc > 2 && strcmp(argv[2], "PermissionRequest") == 0;
    int asksQuestion = argc > 2 && strcmp(argv[2], "AskUserQuestion") == 0;
    int cursorGate = argc > 2 && strcmp(argv[1], "cursor") == 0
        && (strcmp(argv[2], "beforeShellExecution") == 0 || strcmp(argv[2], "beforeMCPExecution") == 0);
    int waits = asksPermission || asksQuestion || cursorGate;
    if (argc > 1 && start < length && input[start] == '{' && strlen(argv[1]) < 64) {
        char prefix[128];
        int prefixLength = snprintf(prefix, sizeof prefix, "{\"notchly_agent\":\"%s\",%s", argv[1],
                                    asksQuestion ? "\"notchly_question\":true," : "");
        send_all(fd, prefix, (size_t)prefixLength);
        send_all(fd, input + start + 1, length - start - 1);
    } else {
        send_all(fd, input, length);
    }
    // Fin del mensaje. Los permisos y las preguntas lo marcan con un byte nulo y dejan la conexión
    // abierta: si se cerrara la escritura, Notchly no podría distinguirlo de que el helper se fue.
    if (!waits) shutdown(fd, SHUT_WR);
    else send_all(fd, "", 1);

    // Permisos y preguntas: la respuesta llega por la misma conexión (con las preguntas va entera la
    // entrada de la herramienta, así que cabe más).
    if (waits) {
        static char answer[1024 * 1024];
        size_t used = 0;
        struct pollfd waiting = { .fd = fd, .events = POLLIN };
        int timeout = asksQuestion ? QUESTION_WAIT_MS : PERMISSION_WAIT_MS;
        while (used < sizeof answer - 1 && poll(&waiting, 1, timeout) > 0) {
            ssize_t got = recv(fd, answer + used, sizeof answer - 1 - used, 0);
            if (got <= 0) break;
            used += (size_t)got;
            timeout = 2000;  // el resto de la respuesta llega enseguida
        }
        if (used > 0) {
            fwrite(answer, 1, used, stdout);
            fputc('\n', stdout);
            fflush(stdout);
            g_printed = 1;
        }
    }
    close(fd);
    return done();
}
