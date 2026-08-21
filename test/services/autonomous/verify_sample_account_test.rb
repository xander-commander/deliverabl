require "test_helper"

class Autonomous::VerifySampleAccountTest < ActiveSupport::TestCase
  FakeDriver = Struct.new(:quit_called) do
    def quit
      self.quit_called = true
    end
  end

  FakeSession = Struct.new(:visited, :forms_by_path, :driver) do
    def visit(url)
      self.visited ||= []
      self.visited << url
    end

    def has_selector?(selector, **)
      path = visited.last
      Array(forms_by_path[path]).include?(selector)
    end
  end

  test "passes as soon as a conventional login path exposes a real login form" do
    session = FakeSession.new(nil, {
      "https://app.onrender.com/users/sign_in" => [ "input[type='email']", "input[type='password']" ]
    }, FakeDriver.new)

    result = Autonomous::VerifySampleAccount.new(base_url: "https://app.onrender.com", session: session).call

    assert result[:passed]
    assert_equal "/users/sign_in", result[:login_path]
  end

  test "tries every conventional path before giving up" do
    session = FakeSession.new(nil, {
      "https://app.onrender.com/login" => [ "input[type='email']", "input[type='password']" ]
    }, FakeDriver.new)

    result = Autonomous::VerifySampleAccount.new(base_url: "https://app.onrender.com", session: session).call

    assert result[:passed]
    assert_equal 3, session.visited.size
  end

  test "does not fake a pass when no recognizable login form exists anywhere" do
    session = FakeSession.new(nil, {}, FakeDriver.new)

    result = Autonomous::VerifySampleAccount.new(base_url: "https://app.onrender.com", session: session).call

    assert_not result[:passed]
    assert_equal "no_login_form_found", result[:findings].sole["type"]
  end
end
