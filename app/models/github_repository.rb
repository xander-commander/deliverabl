class GithubRepository < ApplicationRecord
  belongs_to :project
  belongs_to :github_installation

  enum :source, { created: 0, selected: 1 }, default: :created
  enum :readme_status, {
    awaiting_requirements: 0,
    initialized: 1,
    readme_already_present: 2,
    initialization_failed: 3,
    not_applicable: 4
  }, default: :awaiting_requirements, prefix: true

  validates :repository_id, :owner, :name, :html_url, presence: true
  validates :repository_id, uniqueness: true
  validates :project_id, uniqueness: true
  validates :owner, :name, length: { maximum: 100 }
  validates :html_url, length: { maximum: 2_048 }
  validates :private, inclusion: { in: [ true ] }
  validate :installation_belongs_to_project_creator
  validate :repository_belongs_to_installation_account
  validate :html_url_is_github

  before_validation :skip_readme_initialization_for_selected_repository, on: :create

  def readme_ready?
    readme_status_initialized? || readme_status_readme_already_present?
  end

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

  def skip_readme_initialization_for_selected_repository
    self.readme_status = :not_applicable if selected?
  end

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
