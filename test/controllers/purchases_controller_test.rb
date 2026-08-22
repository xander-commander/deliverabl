require "test_helper"

class PurchasesControllerTest < ActionDispatch::IntegrationTest
  FakeHttp = Struct.new(:responses) do
    def request(_req) = responses.shift
  end

  def json_response(body)
    response = Net::HTTPOK.new("1.1", "200", "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    response
  end

  def stub_checkout_session(url: "https://checkout.stripe.com/cs_test_1")
    http = FakeHttp.new([ json_response({ "id" => "cs_test_1", "url" => url }) ])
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
  end

  test "rejects checkout without consent, without contacting Stripe" do
    assert_no_difference "Purchase.count" do
      post project_purchase_path(@project), params: { consent: "0" }
    end

    assert_response :unprocessable_content
    assert_match(/Check the box/, response.body)
  end

  test "starts a Stripe Checkout Session and redirects once consent is given" do
    stub_checkout_session(url: "https://checkout.stripe.com/cs_test_1") do
      assert_difference "Purchase.count", 1 do
        post project_purchase_path(@project), params: { consent: "1" }
      end
    end

    assert_redirected_to "https://checkout.stripe.com/cs_test_1"
    assert_equal @project.creator, Purchase.last.user
    assert @project.purchases.last.pending?
  end

  test "the checkout form submits a full page load, not a Turbo fetch, so the redirect to Stripe's hosted page actually works" do
    get new_project_purchase_path(@project)

    assert_select "form[action='#{project_purchase_path(@project)}'][data-turbo='false']"
  end

  test "confirmation redirects back to the project" do
    get confirmation_project_purchase_path(@project)

    assert_redirected_to project_path(@project)
  end
end
