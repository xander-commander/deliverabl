require "test_helper"

class RailwayConnectionTest < ActiveSupport::TestCase
  test "encrypts the access and refresh tokens at rest" do
    connection = users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "secret-access", refresh_token: "secret-refresh")

    raw_access = ActiveRecord::Base.connection.select_value("SELECT access_token FROM railway_connections WHERE id = #{connection.id}")
    raw_refresh = ActiveRecord::Base.connection.select_value("SELECT refresh_token FROM railway_connections WHERE id = #{connection.id}")

    assert_not_equal "secret-access", raw_access
    assert_not_equal "secret-refresh", raw_refresh
    assert_equal "secret-access", connection.reload.access_token
    assert_equal "secret-refresh", connection.reload.refresh_token
  end

  test "hides tokens from inspect" do
    connection = users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "secret-access", refresh_token: "secret-refresh")

    assert_not_includes connection.inspect, "secret-access"
    assert_not_includes connection.inspect, "secret-refresh"
  end

  test "only one connection per external account per user" do
    users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "a")
    duplicate = users(:one).railway_connections.build(external_account_id: "acct_1", access_token: "b")

    assert_not duplicate.valid?
  end

  test "active? is false once revoked" do
    connection = users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "a")

    assert connection.active?

    connection.mark_revoked!

    assert_not connection.active?
    assert_nil connection.access_token
    assert_nil connection.refresh_token
  end

  test "expired? reflects the stored expiry" do
    connection = users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "a", access_token_expires_at: 1.hour.ago)
    assert connection.expired?

    connection.update!(access_token_expires_at: 1.hour.from_now)
    assert_not connection.expired?
  end
end
