class AutonomousProjectsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_github_connection!

  # The fully hands-off path: name the project, and Deliverabl creates its
  # private GitHub repository automatically (no separate "connect a repo"
  # click), then sends the customer straight into the existing requirements
  # questionnaire. Saving those requirements (see ProjectRequirementsController)
  # is what actually starts the autonomous build.
  def new
    @project = current_user.projects.new
  end

  def create
    @project = current_user.projects.new(name: params.dig(:project, :name), autonomous_build_enabled: true)
    unless @project.save
      render :new, status: :unprocessable_content
      return
    end

    create_repository!
    @project.record_activity(current_user, "created", "project", @project.name)
    redirect_to new_project_project_requirements_path(@project), notice: "Answer a few questions and Deliverabl will start building automatically."
  rescue Github::Client::Error => error
    @project.destroy
    redirect_to new_autonomous_project_path, alert: "We couldn't set up your project's repository: #{error.message}"
  end

  private

  def create_repository!
    installation = current_user.github_installations.where(revoked_at: nil).first
    name = @project.suggested_repository_name
    repository = begin
      github_client.create_repository(installation, name)
    rescue Github::Client::RepositoryNameTaken
      github_client.create_repository(installation, "#{name}-#{SecureRandom.hex(2)}")
    end
    raise Github::Client::PermissionDenied, "GitHub did not create a private repository." unless repository["private"] == true

    association = @project.create_github_repository!(GithubRepository.attributes_from_api(repository, source: :created).merge(github_installation: installation))
    @project.record_activity(current_user, "connected", "GitHub repository", "#{association.owner}/#{association.name}")
  end

  def github_client
    @github_client ||= Github::Client.new
  end
end
