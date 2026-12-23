class BookDelivery < RubyLLM::Tool
  description "Book the delivery of an order. Asks the customer for the time slot."
  parameter :order_id, description: "Order number"

  def execute(order_id:)
    slot = ask("When should we deliver order #{order_id}?", choices: { am: "Morning", pm: "Afternoon" })
    return { order_id: order_id, status: "not booked" } unless slot

    { order_id: order_id, slot: slot, status: "booked" }
  end
end
