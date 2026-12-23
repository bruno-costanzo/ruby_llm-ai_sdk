# Changelog

## 0.3.0

Requires RubyLLM 2.2 and Ruby 3.2.

- Approvals work with RubyLLM 2.2, which replaced `pending_approvals` and `deny`. The reason a person gives for a denial reaches the model.
- Tools can ask the person: `Tool#ask` and MCP questions reach the client as `data-question`, and the `answers` in the request body answer them.
- Tool inputs stream as the model writes them, and tools report progress as `data-tool-progress`.
- A failed tool ends as `tool-output-error` instead of a normal output.
- Tools the provider runs, sources and files of an answer, and files a tool returns reach the client.
- `finish` carries the finish reason, and the metadata you build with `metadata:`.
- A cancelled chat ends the stream with `abort` and returns `nil` instead of raising.
- Tasks a turn waits on arrive as `data-task`, and queued messages that join it as `data-queued-message`.
- A request whose last message is not from the user continues the turn, where it used to ask an empty message.
- Security: `Request#files` raises `ArgumentError` for anything but http, https and base64 data URLs. RubyLLM reads other strings as paths, so a client could attach files from the server.

## 0.2.0

- Files attached to a `useChat` message reach the chat: hosted files by URL, data URLs decoded into attachments.
- `examples/` holds the Rails and Next.js pair the gem was verified with end to end.

## 0.1.0

- `RubyLLM::AiSdk::Stream` writes a chat turn as AI SDK UI message stream events: text, reasoning, tool calls, tool results, and approval requests.
- `RubyLLM::AiSdk::Request` reads the last user message and approval decisions from the body `useChat` posts.
- `RubyLLM::AiSdk::Controller` streams a turn from a Rails action with `stream_chat`.
