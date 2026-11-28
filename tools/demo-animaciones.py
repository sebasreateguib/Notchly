#!/usr/bin/env python3
"""Demo corta de las animaciones del notch.

Primero Claude Code, y enseguida Cursor, uno detrás del otro.
Notchly tiene que estar abierto. Manda este archivo y corre:

  python3 demo-animaciones.py
"""
import json
import os
import socket
import sys
import time
import uuid

SOCKET = os.path.expanduser("~/Library/Application Support/com.notchly.Notchly/agents.sock")
PAUSA = 2.4


def mandar(mensaje):
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conexion:
            conexion.connect(SOCKET)
            conexion.sendall(json.dumps(mensaje).encode())
    except (FileNotFoundError, ConnectionRefusedError):
        sys.exit("Notchly no está abierto.")


def mostrar(agente, estado):
    print(f"  {agente:<8} {estado}")
    time.sleep(PAUSA)


def claude():
    sesion = f"demo-claude-{uuid.uuid4().hex[:8]}"
    archivo = "NotchViewModel.swift"

    def evento(nombre, **campos):
        mandar({"session_id": sesion, "hook_event_name": nombre, "cwd": os.getcwd(),
                "notchly_agent": "claude", **campos})

    print("Claude Code")
    evento("SessionStart", source="startup")
    evento("UserPromptSubmit", prompt="Show the animations")
    mostrar("Claude Code", "pensando")
    evento("PreToolUse", tool_name="Read", tool_input={"file_path": "README.md"})
    mostrar("Claude Code", "leyendo")
    evento("PostToolUse", tool_name="Read", tool_input={"file_path": "README.md"})
    evento("PreToolUse", tool_name="Edit", tool_input={"file_path": archivo, "old_string": "a", "new_string": "b"})
    mostrar("Claude Code", "editando")
    evento("PostToolUse", tool_name="Edit", tool_input={"file_path": archivo})
    evento("PreToolUse", tool_name="Bash", tool_input={"command": "xcodebuild build", "description": "Build"})
    mostrar("Claude Code", "ejecutando")
    evento("Notification", message="Claude needs your permission to use Bash", notification_type="permission_prompt")
    mostrar("Claude Code", "te necesita")
    evento("PostToolUse", tool_name="Bash", tool_input={"command": "xcodebuild build"})
    evento("Stop", last_assistant_message="Done. That was Claude.")
    mostrar("Claude Code", "terminado")
    evento("UserPromptSubmit", prompt="Fail on purpose")
    evento("StopFailure", error="server_error", error_details="Demo error")
    mostrar("Claude Code", "error")
    evento("SessionEnd", reason="other")


def cursor():
    sesion = f"demo-cursor-{uuid.uuid4().hex[:8]}"
    archivo = "NotchViewModel.swift"
    comunes = {"conversation_id": sesion, "session_id": sesion, "workspace_roots": [os.getcwd()],
               "cursor_version": "3.32.10", "model": "auto", "notchly_agent": "cursor"}

    def evento(nombre, **campos):
        mandar({"hook_event_name": nombre, **comunes, **campos})

    print("Cursor")
    evento("sessionStart", is_background_agent=False, composer_mode="agent")
    evento("beforeSubmitPrompt", prompt="Show the animations", attachments=[])
    mostrar("Cursor", "pensando")
    evento("postToolUse", tool_name="Read", tool_input={"target_file": "README.md"}, cwd=os.getcwd(), duration=80)
    mostrar("Cursor", "leyendo")
    evento("afterFileEdit", file_path=archivo, edits=[{"old_string": "a", "new_string": "b"}])
    mostrar("Cursor", "editando")
    evento("postToolUse", tool_name="Shell", tool_input={"command": "xcodebuild build"}, cwd=os.getcwd(), duration=400)
    mostrar("Cursor", "ejecutando")
    evento("Notification", message="Cursor needs your permission to use Shell", notification_type="permission_prompt")
    mostrar("Cursor", "te necesita")
    evento("afterAgentResponse", text="Done. That was Cursor.")
    evento("stop", status="completed", loop_count=0)
    mostrar("Cursor", "terminado")
    evento("beforeSubmitPrompt", prompt="Fail on purpose", attachments=[])
    evento("stop", status="error", loop_count=0)
    mostrar("Cursor", "error")
    evento("sessionEnd", reason="other")


if __name__ == "__main__":
    print("Mira el notch: primero Claude Code, enseguida Cursor.\n")
    claude()
    cursor()
    print("\nListo.")
