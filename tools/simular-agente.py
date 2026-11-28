#!/usr/bin/env python3
"""Simula una sesión de Claude Code mandando eventos de hooks al socket de Notchly.

Sirve para diseñar y probar el área de agentes sin correr Claude Code de verdad.
Uso:  python3 tools/simular-agente.py [--rapido] [--permiso] [--agente NOMBRE]
  --rapido          menos espera entre pasos
  --permiso         a mitad de la tarea pide permiso (estado "Necesita tu respuesta")
  --falla           la tarea termina con un error de la API (StopFailure) en vez de Stop
  --cursor          manda los eventos con el formato de los hooks de Cursor (implica --agente cursor)
  --demo            pasa por todos los estados (y animaciones) del agente, uno por uno, con pausas largas
  --explosion       solo la explosión de luz al terminar: primero Claude Code y después Cursor
  --permiso-notch   a mitad de la tarea pide permiso para un comando, como el hook real: espera lo que
                    elijas en el notch (Allow, Always allow, Deny o Terminal) y lo muestra
  --agente NOMBRE   claude (por defecto), codex, cursor, opencode o antigravity
"""
import json
import os
import socket
import sys
import time
import uuid

SOCKET = os.path.expanduser("~/Library/Application Support/com.notchly.Notchly/agents.sock")
SESSION = f"simulada-{uuid.uuid4().hex[:8]}"
CWD = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAUSA = 0.6 if "--rapido" in sys.argv else 1.6
CURSOR = "--cursor" in sys.argv
AGENTE = "cursor" if CURSOR else (sys.argv[sys.argv.index("--agente") + 1] if "--agente" in sys.argv else "claude")


def enviar(evento, **campos):
    mensaje = {"session_id": SESSION, "hook_event_name": evento, "cwd": CWD, "notchly_agent": AGENTE, **campos}
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.connect(SOCKET)
            s.sendall(json.dumps(mensaje).encode())
    except (FileNotFoundError, ConnectionRefusedError):
        sys.exit("Notchly is not running (socket not found).")
    detalle = campos.get("tool_name", "")
    print(f"→ {evento} {detalle}")
    time.sleep(PAUSA)


def herramienta(nombre, **entrada):
    enviar("PreToolUse", tool_name=nombre, tool_input=entrada)
    time.sleep(PAUSA)
    enviar("PostToolUse", tool_name=nombre, tool_input=entrada, tool_response={"success": True})


def sesion_cursor():
    """Una tarea de Cursor: sus hooks avisan cuando cada herramienta ya terminó."""
    comunes = {"conversation_id": SESSION, "generation_id": uuid.uuid4().hex, "workspace_roots": [CWD],
               "cursor_version": "3.32.10", "model": "auto"}

    def cursor(evento, **campos):
        mensaje = {"hook_event_name": evento, "notchly_agent": "cursor", **comunes, **campos}
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCKET)
                s.sendall(json.dumps(mensaje).encode())
        except (FileNotFoundError, ConnectionRefusedError):
            sys.exit("Notchly is not running (socket not found).")
        print(f"→ {evento} {campos.get('tool_name', '')}")
        time.sleep(PAUSA)

    archivo = f"{CWD}/Notchly/Notch/NotchViewModel.swift"
    cursor("sessionStart", session_id=SESSION, is_background_agent=False, composer_mode="agent")
    cursor("beforeSubmitPrompt", prompt="Add haptic feedback when the notch opens", attachments=[])
    cursor("postToolUse", tool_name="Read", tool_input={"target_file": f"{CWD}/README.md"}, cwd=CWD,
           tool_output="{}", duration=120)
    cursor("postToolUse", tool_name="Grep", tool_input={"pattern": "hoverChanged"}, cwd=CWD,
           tool_output="{}", duration=80)
    cursor("afterFileEdit", file_path=archivo,
           edits=[{"old_string": "pending?.cancel()", "new_string": "pending?.cancel()\nhaptic()\n// ..."}])
    cursor("postToolUse", tool_name="Write", tool_input={"file_path": archivo}, cwd=CWD,
           tool_output="{}", duration=300)
    cursor("postToolUse", tool_name="Shell", tool_input={"command": "xcodebuild -scheme Notchly build"},
           cwd=CWD, tool_output="{}", duration=9000)
    if "--falla" in sys.argv:
        cursor("stop", status="error", loop_count=0)
    else:
        cursor("afterAgentResponse", text="Done: the notch now **taps** the trackpad when it opens. I added `haptic()` to "
                                          "`hoverChanged` and it builds with no errors.")
        cursor("stop", status="completed", loop_count=0)
    print("Done.")
    sys.exit(0)


if CURSOR:
    sesion_cursor()


def demo():
    """Todos los estados del agente, uno por uno, para ver cada animación."""
    def estado(nombre, segundos, evento, **campos):
        print(f"{nombre:<14} ({segundos} s)")
        enviar_rapido(evento, **campos)
        time.sleep(segundos)

    archivo = f"{CWD}/Notchly/Notch/NotchViewModel.swift"
    estado("Esperando", 4, "SessionStart", source="startup")
    estado("Pensando", 6, "UserPromptSubmit", prompt="Show me every animation")
    estado("Leyendo", 5, "PreToolUse", tool_name="Read", tool_input={"file_path": f"{CWD}/README.md"})
    enviar_rapido("PostToolUse", tool_name="Read", tool_input={"file_path": f"{CWD}/README.md"})
    estado("Editando", 6, "PreToolUse", tool_name="Edit",
           tool_input={"file_path": archivo, "old_string": "a", "new_string": "a\nb\nc"})
    enviar_rapido("PostToolUse", tool_name="Edit", tool_input={"file_path": archivo})
    estado("Ejecutando", 5, "PreToolUse", tool_name="Bash",
           tool_input={"command": "xcodebuild build", "description": "Build Notchly"})
    estado("Te necesita", 6, "Notification", message="Claude needs your permission to use Bash",
           notification_type="permission_prompt")
    enviar_rapido("PostToolUse", tool_name="Bash", tool_input={"command": "xcodebuild build"})
    estado("Terminado", 7, "Stop", stop_hook_active=False, last_assistant_message=(
        "Done: that was every animation.\n\n- Idle\n- Thinking\n- Reading\n- Editing\n- Running\n- Needs you"))
    enviar_rapido("UserPromptSubmit", prompt="Now fail")
    time.sleep(2)
    estado("Error", 7, "StopFailure", error="server_error", error_details="Demo error")
    enviar_rapido("SessionEnd", reason="other")
    print("Listo.")
    sys.exit(0)


def enviar_rapido(evento, **campos):
    mensaje = {"session_id": SESSION, "hook_event_name": evento, "cwd": CWD, "notchly_agent": AGENTE, **campos}
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.connect(SOCKET)
            s.sendall(json.dumps(mensaje).encode())
    except (FileNotFoundError, ConnectionRefusedError):
        sys.exit("Notchly is not running (socket not found).")


if "--demo" in sys.argv:
    demo()


def explosion():
    """La explosión de luz al terminar, de Claude Code y después de Cursor.

    Manda el final de la tarea sin el mensaje del principio: Notchly no sabe cuánto duró, así que
    avisa (y explota) al instante, sin esperar los 5 s mínimos de una tarea."""
    def mandar(mensaje):
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCKET)
                s.sendall(json.dumps(mensaje).encode())
        except (FileNotFoundError, ConnectionRefusedError):
            sys.exit("Notchly is not running (socket not found).")

    claude = f"explosion-claude-{uuid.uuid4().hex[:6]}"
    cursor = f"explosion-cursor-{uuid.uuid4().hex[:6]}"

    print("Claude Code termina…")
    mandar({"session_id": claude, "hook_event_name": "SessionStart", "cwd": CWD, "notchly_agent": "claude"})
    time.sleep(0.3)
    mandar({"session_id": claude, "hook_event_name": "Stop", "cwd": CWD, "notchly_agent": "claude",
            "last_assistant_message": "Done: Claude Code finished the task."})
    time.sleep(4)

    print("Cursor termina…")
    comunes = {"conversation_id": cursor, "workspace_roots": [CWD], "cursor_version": "3.32.10",
               "notchly_agent": "cursor"}
    mandar({"hook_event_name": "sessionStart", "session_id": cursor, **comunes})
    time.sleep(0.3)
    mandar({"hook_event_name": "afterAgentResponse", "text": "Done: Cursor finished the task.", **comunes})
    mandar({"hook_event_name": "stop", "status": "completed", "loop_count": 0, **comunes})
    time.sleep(4)

    # Se quitan las dos sesiones de prueba.
    mandar({"session_id": claude, "hook_event_name": "SessionEnd", "notchly_agent": "claude"})
    mandar({"hook_event_name": "sessionEnd", "session_id": cursor, "reason": "completed", **comunes})
    print("Done.")
    sys.exit(0)


if "--explosion" in sys.argv:
    explosion()


HELPER = os.path.expanduser("~/Library/Application Support/com.notchly.Notchly/bin/notchly-hook")


def pedir_permiso(comando):
    """Como el hook PermissionRequest de Claude Code: pasa por el helper real y espera la respuesta."""
    import subprocess
    evento = {"session_id": SESSION, "hook_event_name": "PermissionRequest", "cwd": CWD,
              "tool_name": "Bash", "tool_input": {"command": comando, "description": "Clean the build"},
              "permission_suggestions": [{"type": "addRules", "behavior": "allow", "destination": "localSettings",
                                          "rules": [{"toolName": "Bash", "ruleContent": "rm -rf build:*"}]}]}
    print("→ PermissionRequest Bash (esperando tu respuesta en el notch…)")
    salida = subprocess.run([HELPER, AGENTE, "PermissionRequest"], input=json.dumps(evento).encode(),
                            capture_output=True, timeout=300).stdout.decode().strip()
    if not salida:
        print("  Sin decisión: Claude Code preguntaría en la terminal.")
        return None
    decision = json.loads(salida)["hookSpecificOutput"]["decision"]
    extra = " + regla guardada" if "updatedPermissions" in decision else ""
    print(f"  Decisión: {decision['behavior']}{extra}")
    return decision["behavior"]

enviar("SessionStart", source="startup")
enviar("UserPromptSubmit", prompt="Add haptic feedback when the notch opens")
herramienta("Read", file_path=f"{CWD}/README.md")
herramienta("Grep", pattern="hoverChanged")
herramienta("Read", file_path=f"{CWD}/Notchly/Notch/NotchViewModel.swift")
if "--permiso" in sys.argv:
    enviar("Notification", message="Claude needs your permission to use Bash",
           notification_type="permission_prompt")
    time.sleep(PAUSA * 2)
if "--permiso-notch" in sys.argv:
    comando = "rm -rf build && xcodebuild -scheme Notchly build"
    enviar("PreToolUse", tool_name="Bash", tool_input={"command": comando})
    if pedir_permiso(comando) == "allow":
        enviar("PostToolUse", tool_name="Bash", tool_input={"command": comando}, tool_response={"success": True})
    else:
        enviar("PostToolUseFailure", tool_name="Bash", tool_input={"command": comando})
herramienta("Edit", file_path=f"{CWD}/Notchly/Notch/NotchViewModel.swift",
            old_string="func hoverChanged(_ hovering: Bool) {\n    pending?.cancel()",
            new_string="func hoverChanged(_ hovering: Bool) {\n    pending?.cancel()\n    if hovering {\n        haptic()\n    }\n    // ...\n")
herramienta("Bash", command="xcodebuild -scheme Notchly build", description="Compilar Notchly")
if "--falla" in sys.argv:
    enviar("StopFailure", error="rate_limit", error_details="5-hour limit reached ∙ resets 6pm")
else:
    enviar("Stop", stop_hook_active=False, last_assistant_message=(
        "Done: the notch now **taps** the trackpad when it opens. It builds with no errors.\n\n"
        "**What changed**\n"
        "- Added `haptic()` to `hoverChanged`.\n"
        "- The tap only fires with the notch closed.\n"
        "- New toggle in **Settings → General**.\n"
        "- Respects the system haptics setting.\n\n"
        "To try it, hover over the notch with a finger on the trackpad."))
print("Done. The session stays in the agents area and is removed after 30 minutes.")
