class Refund < RubyLLM::Tool
  description "Refund an order by its number"
  requires_approval
  parameter :order_id, description: "Order number"

  def execute(order_id:)
    { order_id: order_id, status: "refunded" }
  end
end
