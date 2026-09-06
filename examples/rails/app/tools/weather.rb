class Weather < RubyLLM::Tool
  description "Current weather for a city"
  parameter :city, description: "City name"

  def execute(city:)
    { city: city, celsius: 21, sky: "clear" }
  end
end
