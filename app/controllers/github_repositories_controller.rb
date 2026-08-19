class GithubRepositoriesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :ensure_builder_eligible!

  def show
    load_setup
  end

  def create
    installation = selected_installation
    name = normalized_repository_name(params[:repository_name])
    unless name
      load_setup
      flash.now[:alert] = "Enter a repository name using letters, numbers, periods, hyphens, or underscores."
      render :show, status: :unprocessable_content
      return
    end

    association = nil
    @project.with_lock do
      if @project.github_repository.present?
        redirect_to project_github_repository_path(@project), notice: "This project already has a code repository."
        return
      end
      repository = github_client.create_repository(installation, name)
      raise Github::Client::PermissionDenied, "GitHub did not create a private repository." unless repository["private"] == true

      association = @project.create_github_repository!(GithubRepository.attributes_from_api(repository, source: :created).merge(github_installation: installation))
      @project.record_activity(current_user, "connected", "GitHub repository", "#{association.owner}/#{association.name}")
    end
    initialize_readme_for(association)
    redirect_to project_github_repository_path(@project), notice: "Private repository created. Your code stays in your GitHub account."
  rescue Github::Client::RepositoryNameTaken => error
    load_setup
    @suggested_repository_name = alternative_name(name)
    flash.now[:alert] = error.message
    render :show, status: :unprocessable_content
  rescue Github::Client::Error, ActiveRecord::RecordInvalid => error
    Rails.logger.info("GitHub repository creation failed project_id=#{@project.id} error=#{error.class.name}")
    redirect_to project_github_repository_path(@project), alert: recoverable_message(error)
  end

  def select
    installation = selected_installation
    repository = github_client.repositories(installation).find { |item| item.fetch("id").to_s == params[:repository_id].to_s }
    raise ActiveRecord::RecordNotFound unless repository
    raise Github::Client::PermissionDenied, "Only private repositories can be connected." unless repository["private"] == true

    @project.with_lock do
      if @project.github_repository.present?
        redirect_to project_github_repository_path(@project), notice: "This project already has a code repository."
        return
      end
      association = @project.create_github_repository!(GithubRepository.attributes_from_api(repository, source: :selected).merge(github_installation: installation))
      @project.record_activity(current_user, "connected", "GitHub repository", "#{association.owner}/#{association.name}")
    end
    redirect_to project_github_repository_path(@project), notice: "Private repository connected."
  rescue Github::Client::Error, ActiveRecord::RecordInvalid => error
    redirect_to project_github_repository_path(@project), alert: recoverable_message(error)
  end

  def destroy
    association = @project.github_repository
    association&.destroy!
    @project.record_activity(current_user, "disconnected", "GitHub repository", association && "#{association.owner}/#{association.name}")
    redirect_to project_github_repository_path(@project), notice: "Repository disconnected from this project. The repository and its code remain in your GitHub account."
  end

  def initialize_readme
    repository = @project.github_repository
    raise ActiveRecord::RecordNotFound unless repository&.created?

    result = Github::InitializeReadme.new(repository: repository, client: github_client).call
    message = result == :awaiting_requirements ? "README setup is waiting for finalized project requirements." : "Project README is ready on GitHub."
    redirect_to project_github_repository_path(@project), notice: message
  rescue Github::Client::Error => error
    redirect_to project_github_repository_path(@project), alert: readme_failure_message(error)
  end

  private

  def set_project
    @project = current_user.projects.includes(:github_repository).find(params[:project_id])
  end

  def ensure_builder_eligible!
    raise ActiveRecord::RecordNotFound unless @project.builder_eligible?
  end

  def load_setup
    @github_repository = @project.github_repository
    @github_installations = current_user.github_installations.where(revoked_at: nil).order(:account_login)
    requested_installation = GithubInstallation.find_signed(params[:github_installation_id], purpose: :github_setup) if params[:github_installation_id].present?
    requested_installation = nil unless requested_installation&.user_id == current_user.id
    @selected_installation = requested_installation || @github_repository&.github_installation || @github_installations.first
    @suggested_repository_name ||= @project.suggested_repository_name
    @available_repositories = github_client.repositories(@selected_installation).select { |repository| repository["private"] } if @selected_installation && @github_repository.blank?
  rescue Github::Client::Unauthorized => error
    @selected_installation&.mark_revoked! if @selected_installation&.active?
    @github_installations = current_user.github_installations.where(revoked_at: nil).order(:account_login)
    @selected_installation = nil
    @available_repositories = []
    flash.now[:alert] = error.message
  rescue Github::Client::Error => error
    @available_repositories = []
    flash.now[:alert] = error.message
  end

  def selected_installation
    installation = GithubInstallation.find_signed!(params[:github_installation_id], purpose: :github_setup)
    raise ActiveRecord::RecordNotFound unless installation.user_id == current_user.id && installation.active?

    installation
  end

  def normalized_repository_name(value)
    name = value.to_s.strip.downcase.gsub(/[^a-z0-9._-]+/, "-").gsub(/\A[._-]+|[._-]+\z/, "").squeeze("-")
    name if name.present? && name.length <= 100
  end

  def alternative_name(name)
    base = name.to_s.sub(/-\d+\z/, "")
    "#{base.first(96)}-app"
  end

  def github_client
    @github_client ||= Github::Client.new
  end

  def recoverable_message(error)
    error.is_a?(Github::Client::Error) ? error.message : "The repository could not be connected. Please try again."
  end

  def initialize_readme_for(repository)
    Github::InitializeReadme.new(repository: repository, client: github_client).call
  rescue Github::Client::Error => error
    flash[:alert] = readme_failure_message(error)
  end

  def readme_failure_message(_error)
    "The repository is connected, but Deliverabl could not initialize its README. Your repository is safe, and you can retry."
  end
end
