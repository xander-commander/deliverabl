class GithubRepository < ApplicationRecord
  belongs_to :project
  belongs_to :github_installation

  enum :source, { created: 0, selected: 1 }, default: :created

  validates :repository_id, :owner, :name, :html_url, presence: true
  validates :repository_id, uniqueness: true
  validates :project_id, uniqueness: true
  validates :owner, :name, length: { maximum: 100 }
  validates :html_url, length: { maximum: 2_048 }
  validates :private, inclusion: { in: [ true ] }
  validate :installation_belongs_to_project_creator
  validate :repository_belongs_to_installation_account
  validate :html_url_is_github

  def self.attributes_from_api(repository, source:)
    {
      repository_id: repository.fetch("id"),
      owner: repository.dig("owner", "login"),
      name: repository.fetch("name"),
      html_url: repository.fetch("html_url"),
      default_branch: repository["default_branch"],
      private: repository.fetch("private"),
      source: source
    }
  end

  private

  def installation_belongs_to_project_creator
    return if project.blank? || github_installation.blank? || github_installation.user_id == project.creator_id

    errors.add(:github_installation, "must belong to the project owner")
  end

  def repository_belongs_to_installation_account
    return if owner.blank? || github_installation.blank? || owner.casecmp?(github_installation.account_login)

    errors.add(:owner, "must match the connected GitHub account")
  end

  def html_url_is_github
    uri = URI.parse(html_url.to_s)
    return if uri.is_a?(URI::HTTPS) && uri.host == "github.com" && uri.userinfo.blank?

    errors.add(:html_url, "must be a secure GitHub URL")
  rescue URI::InvalidURIError
    errors.add(:html_url, "must be a secure GitHub URL")
  end
end
