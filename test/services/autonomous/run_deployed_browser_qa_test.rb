require "test_helper"

class Autonomous::RunDeployedBrowserQaTest < ActiveSupport::TestCase
  FakeSession = Struct.new(:text, :title, :visited, :driver) do
    def visit(url)
      self.visited = url
    end
  end

  FakeDriver = Struct.new(:quit_called) do
    def quit
      self.quit_called = true
    end
  end

  test "passes when the homepage renders real content with no error markers" do
    session = FakeSession.new("Welcome to the app", "My App", nil, FakeDriver.new)

    result = Autonomous::RunDeployedBrowserQa.new(url: "https://app.onrender.com", session: session).call

    assert result[:passed]
    assert_empty result[:findings]
    assert_equal "https://app.onrender.com", session.visited
  end

  test "fails when the homepage is blank" do
    session = FakeSession.new("   ", "My App", nil, FakeDriver.new)

    result = Autonomous::RunDeployedBrowserQa.new(url: "https://app.onrender.com", session: session).call

    assert_not result[:passed]
    assert_equal "blank_page", result[:findings].sole["type"]
  end

  test "fails when the homepage shows a generic framework error page" do
    session = FakeSession.new("We're sorry, but something went wrong.", "", nil, FakeDriver.new)

    result = Autonomous::RunDeployedBrowserQa.new(url: "https://app.onrender.com", session: session).call

    assert_not result[:passed]
    assert_equal "error_page_detected", result[:findings].sole["type"]
  end

  test "does not fake a pass when the browser session itself is unavailable" do
    session = Object.new
    def session.visit(_url) = raise Selenium::WebDriver::Error::WebDriverError, "chrome not found"

    result = Autonomous::RunDeployedBrowserQa.new(url: "https://app.onrender.com", session: session).call

    assert_not result[:passed]
    assert_equal "browser_qa_unavailable", result[:findings].sole["type"]
  end

  test "does not quit a session it was not given ownership of" do
    driver = FakeDriver.new
    session = FakeSession.new("content", "title", nil, driver)

    Autonomous::RunDeployedBrowserQa.new(url: "https://app.onrender.com", session: session).call

    assert_not driver.quit_called
  end
end
