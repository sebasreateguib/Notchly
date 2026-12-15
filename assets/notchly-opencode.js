import { createConnection } from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";

const socketPath = join(homedir(), "Library/Application Support/com.notchly.Notchly/agents.sock");
const toolNames = new Map(Object.entries({
    read: "Read", write: "Write", edit: "Edit", multiedit: "MultiEdit", apply_patch: "Edit",
    bash: "Bash", shell: "Bash", execute: "Bash", grep: "Grep", glob: "Glob", list: "LS",
    webfetch: "WebFetch", websearch: "WebSearch", task: "Task", subagent: "Task",
    todowrite: "TodoWrite", question: "AskUserQuestion",
}));

function preview(value, limit = 512) {
    return typeof value === "string" ? value.slice(0, limit) : undefined;
}

// Una conexión por evento, como en OMP. Si Notchly está cerrado, OpenCode sigue sin esperar.
function deliver(payload) {
    return new Promise(resolve => {
        const socket = createConnection(socketPath);
        socket.once("connect", () => socket.end(payload));
        socket.once("error", () => socket.destroy());
        socket.setTimeout(250, () => socket.destroy());
        socket.once("close", resolve);
    });
}

function activity() {
    let pending = Promise.resolve();
    const runs = new Map();
    const prompts = new Map();
    const children = new Set();

    function report(id, event, fields) {
        const payload = JSON.stringify({
            notchly_agent: "opencode", session_id: `opencode:${id}`,
            hook_event_name: event, cwd: runs.get(id)?.cwd, ...fields,
        });
        // Un paso no debe llegar antes del inicio, ni después del fin de su tarea.
        pending = pending.then(() => deliver(payload));
    }

    function start(id, cwd) {
        if (children.has(id) || runs.has(id)) return;
        runs.set(id, { cwd, tools: new Map() });
        report(id, "UserPromptSubmit", { prompt: prompts.get(id) });
        prompts.delete(id);
    }

    function finish(id, event, error) {
        const run = runs.get(id);
        if (!run) return;
        report(id, event, { last_assistant_message: event === "Stop" ? run.response : undefined, error_details: preview(error) });
        runs.delete(id);
    }

    function remove(id) {
        prompts.delete(id);
        if (children.delete(id)) return;
        runs.delete(id);
        report(id, "SessionEnd");
    }

    function tool(id, call, name, input) {
        const run = runs.get(id);
        if (!run || !name) return;
        run.tools.set(call, name);
        // No se envían el contenido de los archivos ni las salidas de las herramientas.
        const question = preview(input.questions?.[0]?.question);
        report(id, "PreToolUse", {
            tool_call_id: call, tool_name: toolNames.get(name) ?? name,
            tool_input: {
                file_path: preview(input.filePath ?? input.path), command: preview(input.command),
                description: preview(input.description), pattern: preview(input.pattern),
                url: preview(input.url), query: preview(input.query), questions: question ? [{ question }] : undefined,
            },
        });
    }

    function result(id, call, failed) {
        const tools = runs.get(id)?.tools;
        const name = tools?.get(call);
        if (!name) return;
        tools.delete(call);
        report(id, failed ? "PostToolUseFailure" : "PostToolUse", {
            tool_call_id: call, tool_name: toolNames.get(name) ?? name,
        });
    }

    function permission(id, message) {
        if (runs.has(id)) report(id, "Notification", { notification_type: "permission_prompt", message: preview(message) });
    }

    function dispose() {
        for (const id of runs.keys()) finish(id, "Interrupted");
        return pending;
    }

    return { runs, prompts, children, start, finish, remove, tool, result, permission, dispose };
}

// OpenCode 2: el servicio comparte el flujo de eventos entre varias sesiones y proyectos.
function setup(ctx) {
    const a = activity();
    const controller = new AbortController();
    const handlers = {
        "session.created": d => { if (d.parentID) a.children.add(d.sessionID); },
        "session.inbox.enqueued": d => {
            if (d.item.type !== "user" || a.children.has(d.sessionID)) return;
            if (!a.runs.has(d.sessionID) || d.item.delivery === "queue") {
                a.prompts.set(d.sessionID, preview(d.item.payload.text));
            }
        },
        "session.inbox.cancelled": d => a.prompts.delete(d.sessionID),
        "session.execution.started": (d, location) => a.start(d.sessionID, location?.directory ?? ctx.location.directory),
        "session.tool.input.started": d => a.runs.get(d.sessionID)?.tools.set(d.id, d.name),
        "session.tool.called": d => a.tool(d.sessionID, d.id, a.runs.get(d.sessionID)?.tools.get(d.id), d.input),
        "session.tool.success": d => a.result(d.sessionID, d.id, false),
        "session.tool.failed": d => a.result(d.sessionID, d.id, true),
        "permission.asked": d => a.permission(d.sessionID, d.message ?? d.action),
        "session.text.ended": d => {
            const run = a.runs.get(d.sessionID);
            if (run && d.text.trim()) run.response = preview(d.text, 1200);
        },
        "session.execution.succeeded": d => a.finish(d.sessionID, "Stop"),
        "session.execution.failed": d => a.finish(d.sessionID, "StopFailure", d.error.message),
        "session.execution.interrupted": d => a.finish(d.sessionID, "Interrupted"),
        "session.deleted": d => a.remove(d.sessionID),
        "session.archived": d => a.remove(d.sessionID),
    };
    async function listen() {
        const events = ctx.event.subscribe({ types: Object.keys(handlers), signal: controller.signal });
        for await (const event of events) {
            if (controller.signal.aborted) break;
            handlers[event.type]?.(event.data, event.location);
        }
    }
    listen().catch(error => {
        if (!controller.signal.aborted) {
            console.error("Notchly: OpenCode event stream stopped", error);
            return a.dispose();
        }
    });
    return () => {
        controller.abort();
        return a.dispose();
    };
}

// OpenCode 1: los estados y los pasos llegan como actualizaciones de sesión y de mensaje.
async function server({ directory }) {
    const a = activity();
    return {
        "chat.message": async ({ sessionID }, { parts }) => {
            if (a.children.has(sessionID) || a.runs.has(sessionID)) return;
            const text = parts.find(p => p.type === "text" && !p.synthetic);
            a.prompts.set(sessionID, preview(text?.text));
        },
        event: async ({ event }) => {
            const p = event.properties ?? {};
            const id = p.sessionID ?? p.part?.sessionID ?? p.info?.sessionID;
            const run = a.runs.get(id);
            switch (event.type) {
            case "session.created": if (p.info.parentID) a.children.add(p.info.id); break;
            case "session.deleted": a.remove(p.info.id); break;
            case "session.status":
                if (p.status.type === "busy") a.start(id, directory);
                if (p.status.type === "idle") a.finish(id, "Stop");
                break;
            case "session.idle": a.finish(id, "Stop"); break;
            case "session.error":
                a.finish(id, p.error?.name === "MessageAbortedError" ? "Interrupted" : "StopFailure", p.error?.data?.message);
                break;
            case "permission.asked": a.permission(id, p.permission); break;
            case "message.updated":
                if (run && p.info.role === "assistant") run.assistant = p.info.id;
                break;
            case "message.part.updated": {
                if (!run) break;
                const part = p.part;
                if (part.type === "text" && !part.synthetic && part.messageID === run.assistant && part.text.trim()) {
                    run.response = preview(part.text, 1200);
                }
                if (part.type !== "tool" || part.state.status === "pending") break;
                if (!run.tools.has(part.callID)) a.tool(id, part.callID, part.tool, part.state.input);
                if (part.state.status !== "running") a.result(id, part.callID, part.state.status === "error");
                break;
            }
            }
        },
        dispose: a.dispose,
    };
}

export default { id: "notchly", setup, server };
