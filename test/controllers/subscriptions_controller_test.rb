require "test_helper"

class SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  FakeHttp = Struct.new(:responses) do
    def request(_req) = responses.shift
  end

  def json_response(body)
    response = Net::HTTPOK.new("1.1", "200", "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    response
  end

  def stub_cancel(period_end:)
    http = FakeHttp.new([ json_response({ "id" => "sub_test_1", "cancel_at_period_end" => true, "current_period_end" => period_end.to_i }) ])
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  setup do
    @project = projects(:public_website)
    sign_in @project.creator
    Rails.application.config.x.stripe.secret_key = "sk_test_123"
    @subscription = @project.create_subscription!(stripe_subscription_id: "sub_test_1", status: :active)
  end

  test "cancels at period end, records the effective date, and emails a confirmation" do
    period_end = 30.days.from_now

    assert_emails 1 do
      stub_cancel(period_end: period_end) do
        delete project_subscription_path(@project)
      end
    end

    assert_redirected_to project_path(@project)
    @subscription.reload
    assert @subscription.canceled?
    assert @subscription.cancel_at_period_end?
    assert_in_delta period_end, @subscription.current_period_end, 2.seconds
    assert @subscription.usable?
  end

  test "redirects with an alert when there is no subscription to cancel" do
    @subscription.destroy!

    delete project_subscription_path(@project)

    assert_redirected_to project_path(@project)
    assert_equal "There's no active subscription on this project.", flash[:alert]
  end
end
