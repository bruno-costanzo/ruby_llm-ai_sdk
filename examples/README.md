# Example: Rails API + Next.js `useChat`

The pair used to verify the gem end to end: a Rails API app that streams a `SupportAgent` with a weather tool, an approval-gated refund tool and a delivery tool that asks the customer for a time slot, and a Next.js page that renders the conversation with `useChat`, including the buttons to approve, reject and answer.

## Rails

```bash
rails new hitl_rails --api --skip-test --skip-solid --skip-action-mailer --skip-action-mailbox --skip-action-text --skip-action-cable
cd hitl_rails
```

Add to the Gemfile, then `bundle install`:

```ruby
gem "ruby_llm-ai_sdk"
gem "rack-cors"
```

Install RubyLLM's persistence, copy the files under `rails/` over the app, and start on a port of your own:

```bash
bin/rails generate ruby_llm:install
bin/rails db:migrate
OPENAI_API_KEY=sk-... bin/rails server -p 3001
```

## Next.js

```bash
npx create-next-app@latest hitl_next --ts --app --tailwind
cd hitl_next
npm install ai @ai-sdk/react
```

Copy `next/app/page.tsx` over the generated one and run `npm run dev -- -p 3100`. The page creates a chat on load and points `useChat` at `http://localhost:3001/chats/:id/messages`.

Ask for the weather in Paris and a refund of order 42: the weather runs on its own, the refund waits for the button. Ask to book the delivery of order 42 and the tool asks you for the slot.
