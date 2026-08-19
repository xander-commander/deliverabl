require "test_helper"

class GithubRepositoryTest < ActiveSupport::TestCase
  test "repository must remain private and belong to the connected account" do
    installation = users(:one).github_installations.create!(installation_id: 123, account_id: 77, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {})
    repository = GithubRepository.new(project: projects(:public_website), github_installation: installation, repository_id: 44, owner: "someone-else", name: "app", html_url: "http://evil.example/app", private: false)

    assert_not repository.valid?
    assert_includes repository.errors[:owner], "must match the connected GitHub account"
    assert_includes repository.errors[:html_url], "must be a secure GitHub URL"
    assert_predicate repository.errors[:private], :present?
  end
end
