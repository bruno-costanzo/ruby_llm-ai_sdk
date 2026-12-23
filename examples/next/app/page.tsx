"use client";

import { useChat } from "@ai-sdk/react";
import { DefaultChatTransport, lastAssistantMessageIsCompleteWithApprovalResponses, type UIMessage } from "ai";
import { useEffect, useState } from "react";

const RAILS = "http://localhost:3001";

type Question = {
  id: string;
  toolCallId: string;
  message: string;
  fields: { name: string; choices?: { value: string; title: string }[] }[];
};

// A question stays in the message after it is answered; its tool call tells whether it still waits.
const isWaiting = (message: UIMessage, toolCallId: string) =>
  message.parts.some((p) => "toolCallId" in p && p.toolCallId === toolCallId && p.state === "input-available");

export default function Home() {
  const [chatId, setChatId] = useState<number | null>(null);
  useEffect(() => {
    fetch(`${RAILS}/chats`, { method: "POST" }).then((r) => r.json()).then((d) => setChatId(d.id));
  }, []);
  if (!chatId) return <p className="p-8">Creating chat…</p>;
  return <Chat chatId={chatId} />;
}

function Chat({ chatId }: { chatId: number }) {
  const [input, setInput] = useState("");
  const { messages, sendMessage, status, addToolApprovalResponse, error } = useChat({
    id: `chat-${chatId}`,
    transport: new DefaultChatTransport({ api: `${RAILS}/chats/${chatId}/messages` }),
    sendAutomaticallyWhen: lastAssistantMessageIsCompleteWithApprovalResponses,
  });

  const answer = (reply: { id: string; value?: string; declined?: boolean }) =>
    sendMessage(undefined, { body: { answers: [reply] } });

  return (
    <main className="mx-auto max-w-2xl p-8 space-y-4 font-sans">
      <h1 className="text-xl font-semibold">Rails chat #{chatId} · status: {status}</h1>
      {error && <p className="text-red-600">{error.message}</p>}
      {messages.map((m) => (
        <div key={m.id} className="rounded border p-3 space-y-2" data-role={m.role}>
          <div className="text-xs uppercase text-zinc-500">{m.role}</div>
          {m.parts.map((part, i) => {
            if (part.type === "text") return <p key={i}>{part.text}</p>;
            if (part.type.startsWith("tool-")) {
              const p = part as any;
              return (
                <div key={i} className="rounded bg-zinc-100 p-2 font-mono text-xs" data-tool={p.toolCallId} data-state={p.state}>
                  <div>{part.type} · {p.state}</div>
                  <div>input: {JSON.stringify(p.input)}</div>
                  {p.output !== undefined && <div>output: {JSON.stringify(p.output)}</div>}
                  {p.state === "approval-requested" && (
                    <div className="mt-2 flex gap-2">
                      <button className="rounded bg-emerald-600 px-3 py-1 text-white" onClick={() => addToolApprovalResponse({ id: p.approval.id, approved: true })}>Approve</button>
                      <button className="rounded bg-rose-600 px-3 py-1 text-white" onClick={() => addToolApprovalResponse({ id: p.approval.id, approved: false })}>Reject</button>
                    </div>
                  )}
                </div>
              );
            }
            if (part.type === "source-url") return <a key={i} className="block text-sm underline" href={part.url}>{part.title ?? part.url}</a>;
            if (part.type === "data-question") {
              const q = part.data as Question;
              if (!isWaiting(m, q.toolCallId)) return null;
              return (
                <div key={i} className="rounded bg-amber-50 p-2 text-sm" data-question={q.id}>
                  <div>{q.message}</div>
                  <div className="mt-2 flex gap-2">
                    {q.fields[0]?.choices?.map((c) => (
                      <button key={c.value} className="rounded bg-black px-3 py-1 text-white" onClick={() => answer({ id: q.id, value: c.value })}>{c.title}</button>
                    ))}
                    <button className="rounded border px-3 py-1" onClick={() => answer({ id: q.id, declined: true })}>Skip</button>
                  </div>
                </div>
              );
            }
            return null;
          })}
        </div>
      ))}
      <form onSubmit={(e) => { e.preventDefault(); sendMessage({ text: input }); setInput(""); }} className="flex gap-2">
        <input value={input} onChange={(e) => setInput(e.target.value)} className="flex-1 rounded border px-3 py-2" placeholder="Message" aria-label="Message" />
        <button className="rounded bg-black px-4 py-2 text-white" disabled={status !== "ready"}>Send</button>
      </form>
    </main>
  );
}
