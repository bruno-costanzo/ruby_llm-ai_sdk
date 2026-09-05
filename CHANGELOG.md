# Changelog

## 0.1.0

- `RubyLLM::AiSdk::Stream` writes a chat turn as AI SDK UI message stream events: text, reasoning, tool calls, tool results, and approval requests.
- `RubyLLM::AiSdk::Request` reads the last user message and approval decisions from the body `useChat` posts.
- `RubyLLM::AiSdk::Controller` streams a turn from a Rails action with `stream_chat`.
