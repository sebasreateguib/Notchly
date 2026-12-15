import { createConnection } from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@oh-my-pi/pi-coding-agent";

const socketPath = join(homedir(), "Library/Application Support/com.notchly.Notchly/agents.sock");
const toolNames = new Map(Object.entries({
    read: "Read", write: "Write", edit: "Edit", bash: "Bash", grep: "Grep",
    find: "Glob", glob: "Glob", ls: "LS", web_search: "WebSearch", task: "Task", ask: "AskUserQuestion",
}));

function preview(value: unknown, limit = 512) {
    return typeof value === "string" ? value.slice(0, limit) : undefined;
}

// Un JSON por conexión. El cierre del servidor confirma que Notchly ya procesó el evento.
function deliver(payload: string): Promise<void> {
    return new Promise(resolve => {
        const socket = createConnection(socketPath);
        socket.once("connect", () => socket.end(payload));
        socket.once("error", () => socket.destroy());
        socket.setTimeout(250, () => socket.destroy());
        socket.once("close", () => resolve());
    });
}

export default function notchly(omp: ExtensionAPI) {
    let pending = Promise.resolve();
    let prompt: string | undefined;

    function report(ctx: ExtensionContext, event: string, fields: Record<string, unknown> = {}) {
        if (ctx.agent.kind !== "main") return;
        const payload = JSON.stringify({
            notchly_agent: "omp", session_id: "omp:" + ctx.sessionManager.getSessionId(),
            cwd: ctx.cwd, hook_event_name: event, ...fields,
        });
        // OMP puede ejecutar herramientas en paralelo. Mantén el orden sin detener al agente.
        pending = pending.then(() => deliver(payload));
    }

    omp.on("before_agent_start", (event, ctx) => {
        if (ctx.agent.kind === "main") prompt = preview(event.prompt);
    });
    omp.on("agent_start", (_event, ctx) => {
        report(ctx, "UserPromptSubmit", { prompt });
        prompt = undefined;
    });
    omp.on("tool_execution_start", (event, ctx) => {
        const args = (event.args ?? {}) as Record<string, unknown>;
        report(ctx, "PreToolUse", {
            tool_call_id: event.toolCallId,
            tool_name: toolNames.get(event.toolName) ?? event.toolName,
            tool_input: {
                file_path: preview(args.path), command: preview(args.command),
                pattern: preview(args.pattern), query: preview(args.query), description: preview(event.intent),
            },
        });
    });
    omp.on("tool_execution_end", (event, ctx) => {
        report(ctx, event.isError ? "PostToolUseFailure" : "PostToolUse", {
            tool_call_id: event.toolCallId,
            tool_name: toolNames.get(event.toolName) ?? event.toolName,
        });
    });
    omp.on("agent_end", (event, ctx) => {
        if (event.willContinue) return;
        const last = event.messages.at(-1);
        const assistant = last?.role === "assistant" ? last : undefined;
        if (assistant?.stopReason === "aborted") {
            report(ctx, "Interrupted");
        } else if (assistant?.stopReason === "error") {
            report(ctx, "StopFailure", { error_details: preview(assistant.errorMessage) });
        } else {
            const text = assistant?.content.filter(block => block.type === "text").map(block => block.text);
            report(ctx, "Stop", { last_assistant_message: preview(text?.join("\n"), 1200) });
        }
    });
    omp.on("session_shutdown", async (_event, ctx) => {
        report(ctx, "SessionEnd");
        await pending;
    });
}
