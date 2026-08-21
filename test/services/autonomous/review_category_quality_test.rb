require "test_helper"

class Autonomous::ReviewCategoryQualityTest < ActiveSupport::TestCase
  FakeDriver = Struct.new(:quit_called) do
    def quit
      self.quit_called = true
    end
  end

  FakeSession = Struct.new(:visited, :title, :text, :has_icon, :driver) do
    def visit(url)
      self.visited = url
    end

    def has_selector?(selector, **)
      selector.include?("icon") ? has_icon : false
    end
  end

  FakeAiClient = Struct.new(:payload) do
    def generate(**) = Ai::Client::Result.new(data: payload, response_id: "resp_1")
  end

  test "passes when the AI grader confirms the deployed homepage feels designed" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    session = FakeSession.new(nil, "My App", "Welcome", true, FakeDriver.new)
    ai_client = FakeAiClient.new({ "feels_designed" => true, "reasoning" => "clean, on-brand layout" })

    result = Autonomous::ReviewCategoryQuality.new(build: build, url: "https://app.onrender.com", session: session, ai_client: ai_client).call

    assert result[:passed]
    assert_empty result[:findings]
  end

  test "fails and reports the grader's reasoning when the homepage looks generic" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    session = FakeSession.new(nil, "", "Rails scaffold", false, FakeDriver.new)
    ai_client = FakeAiClient.new({ "feels_designed" => false, "reasoning" => "no favicon, default Rails look" })

    result = Autonomous::ReviewCategoryQuality.new(build: build, url: "https://app.onrender.com", session: session, ai_client: ai_client).call

    assert_not result[:passed]
    assert_equal "design_quality_below_bar", result[:findings].sole["type"]
    assert_includes result[:findings].sole["detail"], "no favicon"
  end

  test "does not fake a pass when the browser session is unavailable" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    session = Object.new
    def session.visit(_url) = raise Selenium::WebDriver::Error::WebDriverError, "chrome not found"

    result = Autonomous::ReviewCategoryQuality.new(build: build, url: "https://app.onrender.com", session: session, ai_client: FakeAiClient.new({})).call

    assert_not result[:passed]
    assert_equal "category_quality_unavailable", result[:findings].sole["type"]
  end
end
