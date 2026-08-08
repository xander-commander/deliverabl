class ProjectsController < ApplicationController
  LAUNCH_PROJECT_KINDS = %w[personal_project client_project coop_project].freeze
  before_action :authenticate_user!, except: [ :client_view, :client_signup ]
  before_action :set_project, only: [ :show, :edit, :update, :destroy, :send_to_client ]
  before_action :set_shared_project, only: [ :client_view, :client_signup ]

  def show
  end

  def new
    requested_kind = params[:project_kind].presence
    @project = current_user.projects.new(project_kind: requested_kind) if LAUNCH_PROJECT_KINDS.include?(requested_kind)
    @project ||= current_user.projects.new
    @project_kind_selected = LAUNCH_PROJECT_KINDS.include?(requested_kind)
  end

  def create
    @project = current_user.projects.new(project_params)
    if @project.save
      @project.record_activity(current_user, "created", "project", @project.name)
      redirect_to @project, notice: "Project created successfully."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    attributes = project_params
    resources = attributes.delete(:resources)
    updated = @project.update(attributes)
    updated &&= @project.resources.attach(resources).present? if resources.present?

    if updated
      @project.record_activity(current_user, "updated", "project", @project.name)
      @project.notify_subscribers
      redirect_to @project, notice: "Project updated successfully."
    else
      render resources.present? ? :show : :edit, status: :unprocessable_content
    end
  end

  def destroy
    unless params[:delete_confirmation] == "DELETE"
      redirect_to @project, alert: "Type DELETE to confirm project deletion."
      return
    end

    @project.destroy!
    redirect_to dashboard_path, notice: "Project deleted."
  end

  def send_to_client
    unless @project.client_project? || @project.coop_project?
      redirect_to @project, alert: "Change this personal project to client or co-op before inviting someone."
      return
    end

    email = params[:client_email].to_s.strip.downcase
    unless email.match?(URI::MailTo::EMAIL_REGEXP)
      redirect_to @project, alert: "Enter a valid client email address."
      return
    end

    email_changed = @project.client_email.blank? || !@project.client_email.casecmp?(email)
    @project.update!(
      client_email: email,
      last_shared_at: Time.current,
      client_last_viewed_at: email_changed ? nil : @project.client_last_viewed_at
    )
    @project.project_memberships.find_or_create_by!(email: email) { |membership| membership.role = @project.view_and_comment? ? :commenter : :viewer }
    @project.record_activity(current_user, "invited", @project.view_and_comment? ? "commenter" : "viewer", email)
    ProjectMailer.with(project: @project).client_invitation.deliver_later
    redirect_to @project, notice: "Private project invitation sent to #{email}."
  end

  def client_view
    if @project.personal_project? && current_user != @project.creator
      session[:user_return_to] = request.fullpath unless user_signed_in?
      redirect_to(user_signed_in? ? dashboard_path : new_user_session_path, alert: "This personal project is private to its creator.")
    elsif !@project.client_authorized?(current_user)
      session[:user_return_to] = request.fullpath
      render :private_access, status: :unauthorized
    else
      @project.update_column(:client_last_viewed_at, Time.current) if current_user != @project.creator
      render :client_view
    end
  end

  def client_signup
    unless (@project.client_project? || @project.coop_project?) && (@project.client_email.present? || @project.project_memberships.exists?)
      redirect_to client_project_path(@project.share_token), alert: "This project is not available for client access."
      return
    end

    requested_email = params.dig(:user, :email).to_s.strip.downcase
    unless @project.client_email&.casecmp?(requested_email) || @project.project_memberships.where(email: requested_email).exists?
      flash.now[:alert] = "Use the email address that received the invitation."
      render :private_access, status: :unprocessable_content
      return
    end

    existing_user = User.find_by("lower(email) = ?", requested_email)
    if existing_user
      redirect_to new_user_session_path, notice: "You already have an account. Sign in to view this project."
      return
    end

    @client = User.new(
      full_name: params.dig(:user, :full_name),
      email: requested_email,
      password: params.dig(:user, :password),
      password_confirmation: params.dig(:user, :password_confirmation),
      terms_accepted: "1"
    )

    if @client.save
      @project.project_memberships.where(email: requested_email).update_all(user_id: @client.id)
      sign_in(@client)
      redirect_to client_project_path(@project.share_token), notice: "Account created successfully."
    else
      render :private_access, status: :unprocessable_content
    end
  end

  private

  def set_project
    @project = current_user.projects.with_attached_resources.includes(:project_memberships, project_activities: :user, milestones: [ :milestone_items, :screenshots_attachments, { milestone_comments: :user } ]).find(params[:id])
  end

  def set_shared_project
    @project = Project.with_attached_resources.includes(:project_memberships, project_activities: :user, milestones: [ :milestone_items, :screenshots_attachments, { milestone_comments: :user } ]).find_by!(share_token: params[:share_token])
  end

  def project_params
    params.require(:project).permit(
      :name, :client_name, :source_type, :gig_platform, :role_type, :other_role,
      :deadline, :project_kind, :client_access, :project_note, resources: []
    )
  end
end
