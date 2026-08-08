module Admin
  class UsersController < BaseController
    def index
      @users = User.where(demo_account: false).includes(:projects, :project_memberships).order(created_at: :desc)
    end
  end
end
