class SupportAgent < RubyLLM::Agent
  chat_model Chat
  model "gpt-4.1-mini"
  instructions "You are a concise support assistant for a shop. Use the tools when they apply."
  tools Weather, Refund
end
