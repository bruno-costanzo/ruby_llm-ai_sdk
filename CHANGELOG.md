# Changelog

## 0.2.1

- Security: `Request#files` raises `ArgumentError` for anything but http, https and base64 data URLs. RubyLLM reads other strings as paths, so a client could attach files from the server.

## 0.2.0

- Files attached to a `useChat` message reach the chat: hosted files by URL, data URLs decoded into attachments.
- `examples/` holds the Rails and Next.js pair the gem was verified with end to end.

## 0.1.0

- `RubyLLM::AiSdk::Stream` writes a chat turn as AI SDK UI message stream events: text, reasoning, tool calls, tool results, and approval requests.
- `RubyLLM::AiSdk::Request` reads the last user message and approval decisions from the body `useChat` posts.
- `RubyLLM::AiSdk::Controller` streams a turn from a Rails action with `stream_chat`.
