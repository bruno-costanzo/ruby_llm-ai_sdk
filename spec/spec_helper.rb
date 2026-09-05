# frozen_string_literal: true

require 'ruby_llm/ai_sdk'
require 'stringio'

Dir[File.join(__dir__, 'support', '*.rb')].each { |file| require file }

RubyLLM.configure do |config|
  config.openai_api_key = 'test'
end

RSpec.configure do |config|
  config.include StubbedChats
  config.include StreamEvents
  config.disable_monkey_patching!
  config.order = :random
end
