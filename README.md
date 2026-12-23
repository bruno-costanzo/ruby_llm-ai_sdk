# ruby_llm-ai_sdk

[![Gem Version](https://badge.fury.io/rb/ruby_llm-ai_sdk.svg)](https://rubygems.org/gems/ruby_llm-ai_sdk) [![CI](https://github.com/bruno-costanzo/ruby_llm-ai_sdk/actions/workflows/ci.yml/badge.svg)](https://github.com/bruno-costanzo/ruby_llm-ai_sdk/actions/workflows/ci.yml)

Stream [RubyLLM](https://rubyllm.com) chats to the [AI SDK](https://ai-sdk.dev) `useChat` hook.

The AI SDK's React hooks speak the [UI message stream protocol](https://ai-sdk.dev/docs/ai-sdk-ui/stream-protocol): Server-Sent Events that carry text deltas, reasoning, tool calls, tool results, sources, files and approval requests. This gem emits that protocol from a RubyLLM chat, so a React or Next.js front end talks to a Ruby backend the same way it talks to a Node one, tool calls and human approvals included.

```ruby
RubyLLM::AiSdk::Stream.new(chat, response.stream).ask "Refund order 42"
```

## Installation

```ruby
gem "ruby_llm-ai_sdk"
```

Requires RubyLLM 2.2 and Ruby 3.2 or later. Works with version 6 and 7 of the AI SDK. For RubyLLM 1.16, use version 0.2.

## Usage in Rails

Include the controller module and hand `stream_chat` a chat. It sets the headers the AI SDK expects, streams the turn over `ActionController::Live`, and closes the stream when the turn ends.

```ruby
class MessagesController < ApplicationController
  include RubyLLM::AiSdk::Controller

  def create
    stream_chat SupportAgent.find(params[:chat_id])
  end
end
```

On the front end, point `useChat` at that action. Nothing else changes.

```tsx
const { messages, sendMessage, addToolApprovalResponse } = useChat({
  transport: new DefaultChatTransport({ api: `/chats/${chatId}/messages` }),
  sendAutomaticallyWhen: lastAssistantMessageIsCompleteWithApprovalResponses,
});
```

`stream_chat` reads the body `useChat` posts. When the last message is from the user, it asks it, with any attached files passed to `chat.ask` as attachments. When the last assistant message carries approval decisions, it records them and continues the parked turn. It does the same with the [answers](#questions) to what tools ask.

Pass `metadata:` to send your own data with the finished message. It gets the final `RubyLLM::Message`, and what it returns is `message.metadata` on the client:

```ruby
stream_chat chat, metadata: ->(message) { { model: message.model, tokens: message.tokens.output } }
```

[`examples/`](examples/) holds a complete pair, a Rails API app and a Next.js page, that exercises text, tools, approvals and questions through a browser.

## Usage anywhere else

`Stream` writes to anything that responds to `write`, so it works with Rack hijacking, Sinatra streaming, or a file.

```ruby
stream = RubyLLM::AiSdk::Stream.new(chat, io)
stream.ask "What is the weather in Paris?"   # one turn, streamed
stream.serve request_body                     # a full useChat body, as JSON or a Hash
```

`RubyLLM::AiSdk::HEADERS` holds the response headers to set.

## What the stream contains

| RubyLLM event | AI SDK chunks |
| --- | --- |
| Turn begins | `start` |
| First content of a model response | `start-step` |
| Text chunks | `text-start`, `text-delta`, `text-end` |
| Reasoning chunks | `reasoning-start`, `reasoning-delta`, `reasoning-end` |
| Tool call chunks | `tool-input-start`, `tool-input-delta` |
| Assistant message | `tool-input-available` per tool call, tools the provider ran, `file` and `source-*` parts, then `finish-step` |
| Tool progress | `data-tool-progress` |
| Tool result message | `tool-output-available`, `tool-output-error`, or `tool-output-denied` after a denial, then a `file` per attachment |
| Queued message joins the turn | `data-queued-message` |
| Turn waits on an approval | `tool-approval-request` per pending call |
| Turn waits on a question | `data-question` per question |
| Turn waits on a task | `data-task` per task |
| Turn ends | `finish` with the finish reason and your metadata, then `[DONE]` |
| Chat cancelled | `abort`, then `[DONE]` |
| Exception | `error`, then `[DONE]`, and the exception is re-raised |

Tool outputs that are valid JSON arrive parsed, so `part.output` on the client is the object your tool returned. A tool that returns `{ error: "..." }`, RubyLLM's way to report a failure, arrives as `tool-output-error`.

Tools the provider runs, such as a web search, arrive whole at the end of their step, marked `providerExecuted`.

## Human in the loop

Declare a tool with `requires_approval` and the turn stops before it runs. The client receives `tool-approval-request`, renders it with the tool's input, and the person decides:

```tsx
{part.state === "approval-requested" && (
  <button onClick={() => addToolApprovalResponse({ id: part.approval.id, approved: true })}>
    Approve
  </button>
)}
```

`useChat` posts the decision back, the gem records it, and the same stream format carries the tool's output and the model's reply. With `acts_as_chat`, the decision persists on the tool call record, so the parked turn can be resumed from another process.

Pass a `reason` with a rejection and the model reads it as the tool's result.

### Questions

A tool can stop and ask the person something with RubyLLM's `ask`, and MCP servers can too:

```ruby
def execute(order_id:)
  slot = ask("When should we deliver?", choices: { am: "Morning", pm: "Afternoon" })
  # ...
end
```

The turn ends with a `data-question` part. Its data has the question's `id`, `toolCallId`, `message`, a `url` when the person must visit a page, and the `fields` to fill in, each with its `name`, `type` and `choices`. Send the answer in the request body, with no new message:

```tsx
sendMessage(undefined, { body: { answers: [{ id: question.id, value: "am" }] } });
```

A question with several fields takes an object as `value`. To decline, send `{ id, declined: true, note: "..." }`. The part stays in the message once answered: while the question waits, its tool call is in the state `input-available`.

### Tasks

A tool that returns a `RubyLLM::Task` ends the turn with a `data-task` part, with its `status`, `message` and `pollInterval` in seconds. Its `id` is the tool call's, as in `data-tool-progress`. Call `sendMessage()` with no arguments to check on it: the turn goes on when the task has a result.

## Design notes

- **A Stream is one turn.** It registers a callback on the chat it wraps and only writes while its own turn runs, so a chat can be streamed turn after turn, with one Stream per request.
- **Tool results come from the transcript, not the callback.** RubyLLM's `after_tool_result` does not carry the tool call id, so results are read from the tool messages appended to the chat. That also keeps concurrent tool execution correct.
- **Steps follow model responses.** Each assistant message closes a step; a text or reasoning chunk that arrives with no step open opens one.

## Files

`useChat` sends file parts as data URLs by default, or as hosted URLs when you upload them yourself. Both reach `chat.ask` through `with:`: hosted files as their URL, data URLs decoded into a `RubyLLM::Attachment` that keeps the filename and type. Any other URL raises `ArgumentError`, because RubyLLM would read it as a path on your server.

The server may download hosted files. If your users are not trusted, check the hosts in `RubyLLM::AiSdk::Request#files` before you call `serve`.

## Development

```bash
bundle install
bundle exec rake   # specs and RuboCop
```

The specs stub the provider and drive real `RubyLLM::Chat` objects through every path, including approvals. No API keys are needed.

## License

MIT.
