class ProjectsController < ApplicationController
  before_action :authenticate_user!, except: [ :client_view, :client_signup ]
  before_action :require_creator!, except: [ :client_view, :client_signup ]
  before_action :set_project, only: [ :show, :edit, :update, :destroy, :send_to_client, :mark_shared ]
  before_action :set_shared_project, only: [ :client_view, :client_signup ]

  def show
  end

  def new
    @project = current_user.projects.new
  end

  def create
    @project = current_user.projects.new(project_params)
    if @project.save
      redirect_to @project, notice: "Project created successfully."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @project.update(project_params)
      @project.notify_subscribers
      redirect_to @project, notice: "Project updated successfully."
    else
      render :edit, status: :unprocessable_content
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
    email = params[:client_email].to_s.strip.downcase
    unless email.match?(URI::MailTo::EMAIL_REGEXP)
      redirect_to @project, alert: "Enter a valid client email address."
      return
    end

    @project.update!(client_email: email, visibility: :private_project, last_shared_at: Time.current)
    ProjectMailer.with(project: @project).client_invitation.deliver_later
    redirect_to @project, notice: "Private project invitation sent to #{email}."
  end

  def mark_shared
    @project.touch(:last_shared_at)
    head :no_content
  end

  def client_view
    if @project.private_project? && !@project.client_authorized?(current_user)
      session[:user_return_to] = request.fullpath
      render :private_access, status: :unauthorized
    else
      render :client_view
    end
  end

  def client_signup
    unless @project.private_project? && @project.client_email.present?
      redirect_to client_project_path(@project.share_token), alert: "This project does not require an account."
      return
    end

    requested_email = params.dig(:user, :email).to_s.strip.downcase
    unless @project.client_email.casecmp?(requested_email)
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
      email: requested_email,
      password: params.dig(:user, :password),
      password_confirmation: params.dig(:user, :password_confirmation),
      role: :client,
      full_name: "",
      terms_accepted: "1"
    )

    if @client.save
      sign_in(@client)
      redirect_to client_project_path(@project.share_token), notice: "Account created successfully."
    else
      render :private_access, status: :unprocessable_content
    end
  end

  private

  def set_project
    @project = current_user.projects.includes(milestones: [ :milestone_items, :screenshots_attachments ]).find(params[:id])
  end

  def set_shared_project
    @project = Project.includes(milestones: [ :milestone_items, :screenshots_attachments ]).find_by!(share_token: params[:share_token])
  end

  def require_creator!
    return if current_user.creator?

    redirect_to dashboard_path, alert: "Client accounts have read-only project access."
  end

  def project_params
    params.require(:project).permit(
      :name, :client_name, :source_type, :gig_platform, :role_type, :other_role,
      :deadline, :visibility
    )
  end
end
