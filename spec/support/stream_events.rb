# frozen_string_literal: true

module StreamEvents
  def events(io)
    io.string.split("\n\n").map do |line|
      payload = line.delete_prefix('data: ')
      payload == '[DONE]' ? payload : JSON.parse(payload)
    end
  end

  def types(io)
    events(io).map { |event| event.is_a?(Hash) ? event['type'] : event }
  end

  def event(io, type)
    events(io).find { |event| event.is_a?(Hash) && event['type'] == type }
  end
end
