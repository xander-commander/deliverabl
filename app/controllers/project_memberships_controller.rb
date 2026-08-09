class ProjectMembershipsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :set_membership, only: [ :update, :destroy ]

  def create
    if current_user.demo_account?
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Invitations are disabled in the demo."
      return
    end

    membership = @project.project_memberships.new(email: membership_email, role: membership_role)
    if membership.save
      @project.record_activity(current_user, "invited", membership.role, membership.email)
      ProjectMailer.with(project: @project, email: membership.email).client_invitation.deliver_later
      redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Invitation added for #{membership.email}."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: membership.errors.full_messages.to_sentence
    end
  end

  def update
    if @membership.update(role: membership_role)
      @project.record_activity(current_user, "changed access for", @membership.role, @membership.email)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Access updated."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: @membership.errors.full_messages.to_sentence
    end
  end

  def destroy
    email = @membership.email
    @membership.destroy!
    @project.record_activity(current_user, "removed", "member", email)
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "#{email} no longer has access."
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def set_membership
    @membership = @project.project_memberships.find(params[:id])
  end

  def membership_email
    params.require(:project_membership).require(:email).to_s
  end

  def membership_role
    role = params.require(:project_membership).require(:role).to_s
    raise ActionController::BadRequest, "Invalid project access level" unless ProjectMembership.roles.key?(role)

    role
  end
end
