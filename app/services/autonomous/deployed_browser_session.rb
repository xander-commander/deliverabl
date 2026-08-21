module Autonomous
  # Shared headless-Chrome Capybara session factory for Phase-9 deployed QA. This is
  # independent of ApplicationSystemTestCase (test-only Rails infrastructure that
  # boots the app in-process) — these sessions visit a real, PUBLIC, already-deployed
  # customer URL over the network, from Deliverabl's own job process. That's the same
  # risk category as Coding::ClaudeClient's outbound call to Anthropic: an outbound
  # network request, not customer code execution, so it doesn't need the isolated
  # build environment. Requires a real headless Chrome/Chromium binary on whatever
  # host runs Solid Queue workers — an infrastructure dependency, not something this
  # class can fake if missing (callers must treat a raised error as "QA unavailable,"
  # never as a passing check).
  module DeployedBrowserSession
    DRIVER_NAME = :deliverabl_headless_chrome

    def self.open
      register_driver_once
      Capybara::Session.new(DRIVER_NAME, nil)
    end

    def self.register_driver_once
      return if Capybara.drivers.key?(DRIVER_NAME)

      Capybara.register_driver(DRIVER_NAME) do |app|
        options = ::Selenium::WebDriver::Chrome::Options.new
        %w[--headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage --window-size=1400,1400].each do |arg|
          options.add_argument(arg)
        end
        Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
      end
    end
  end
end
