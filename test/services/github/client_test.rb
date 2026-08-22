require "test_helper"

class Github::ClientTest < ActiveSupport::TestCase
  Response = Data.define(:code, :body)

  test "classifies only actual provider name collisions as duplicates" do
    client = Github::Client.new
    duplicate = Response.new(code: "422", body: JSON.generate(errors: [ { code: "already_exists" } ]))
    policy_error = Response.new(code: "422", body: JSON.generate(message: "Repository creation is restricted"))

    assert_raises(Github::Client::RepositoryNameTaken) { client.send(:parse_response, duplicate) }
    error = assert_raises(Github::Client::Error) { client.send(:parse_response, policy_error) }
    assert_match(/account policy/, error.message)
  end

  test "a 409 merging a branch raises a distinct MergeConflict, not a generic Error" do
    conflict = Response.new(code: "409", body: JSON.generate(message: "Merge conflict"))

    assert_raises(Github::Client::MergeConflict) { Github::Client.new.send(:parse_response, conflict) }
  end

  test "OAuth provider errors become recoverable authorization failures" do
    response = Response.new(code: "200", body: JSON.generate(error: "bad_verification_code", error_description: "secret provider detail"))

    error = assert_raises(Github::Client::PermissionDenied) { Github::Client.new.send(:parse_response, response) }
    assert_equal "GitHub authorization was canceled or could not be completed. Please try again.", error.message
    assert_no_match(/secret provider detail/, error.message)
  end

  test "installation tokens have no persistence column" do
    assert_not_includes GithubInstallation.column_names, "installation_access_token"
  end

  test "local configuration can load a private key from a protected path" do
    assert Rails.application.config.x.github.private_key.present? if ENV["GITHUB_PRIVATE_KEY_PATH"].present?
  end
end
