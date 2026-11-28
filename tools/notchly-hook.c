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
// - Siempre sale con código 0, aunque Notchly esté cerrado o algo falle.
// - Tarda ~1 ms y no espera respuesta (salvo los permisos, abajo).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <poll.h>

#define MAX_INPUT (8 * 1024 * 1024)
// Cuánto se espera tu respuesta a un permiso. El hook tiene que tener un `timeout` mayor (300 s).
#define PERMISSION_WAIT_MS (290 * 1000)

static void send_all(int fd, const char *data, size_t length) {
    while (length > 0) {
        ssize_t sent = send(fd, data, length, 0);
        if (sent <= 0) return;
        data += sent;
        length -= (size_t)sent;
    }
}

int main(int argc, char **argv) {
    if (argc > 2 && strcmp(argv[2], "beforeSubmitPrompt") == 0) {
        fputs("{\"continue\":true}\n", stdout);
        fflush(stdout);
    }

    const char *home = getenv("HOME");
    if (!home) return 0;

    // Todo el evento.
    size_t capacity = 64 * 1024, length = 0;
    char *input = malloc(capacity);
    if (!input) return 0;
    ssize_t count;
    while ((count = read(STDIN_FILENO, input + length, capacity - length)) > 0) {
        length += (size_t)count;
        if (length == capacity) {
            if (capacity >= MAX_INPUT) break;
            capacity *= 2;
            char *bigger = realloc(input, capacity);
            if (!bigger) return 0;
            input = bigger;
        }
    }

    struct sockaddr_un address;
    memset(&address, 0, sizeof address);
    address.sun_family = AF_UNIX;
    int written = snprintf(address.sun_path, sizeof address.sun_path,
                           "%s/Library/Application Support/com.notchly.Notchly/agents.sock", home);
    if (written <= 0 || (size_t)written >= sizeof address.sun_path) return 0;

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return 0;
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    if (connect(fd, (struct sockaddr *)&address, sizeof address) != 0) return 0;  // Notchly cerrado

    // Con nombre de agente: "{" → "{"notchly_agent":"claude",".
    size_t start = 0;
    while (start < length && (input[start] == ' ' || input[start] == '\n' || input[start] == '\t')) start++;
    int asksPermission = argc > 2 && strcmp(argv[2], "PermissionRequest") == 0;
    if (argc > 1 && start < length && input[start] == '{' && strlen(argv[1]) < 64) {
        char prefix[96];
        int prefixLength = snprintf(prefix, sizeof prefix, "{\"notchly_agent\":\"%s\",", argv[1]);
        send_all(fd, prefix, (size_t)prefixLength);
        send_all(fd, input + start + 1, length - start - 1);
    } else {
        send_all(fd, input, length);
    }
    // Fin del mensaje. Los permisos lo marcan con un byte nulo y dejan la conexión abierta: si se
    // cerrara la escritura, Notchly no podría distinguirlo de que el helper se fue.
    if (!asksPermission) shutdown(fd, SHUT_WR);
    else send_all(fd, "", 1);

    // Permisos: la decisión llega por la misma conexión.
    if (asksPermission) {
        char answer[16 * 1024];
        size_t used = 0;
        struct pollfd waiting = { .fd = fd, .events = POLLIN };
        int timeout = PERMISSION_WAIT_MS;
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
        }
    }
    close(fd);
    return 0;
}
