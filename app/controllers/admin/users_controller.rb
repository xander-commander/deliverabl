module Admin
  class UsersController < BaseController
    USERS_PER_PAGE = 25

    def index
      scope = User.where(demo_account: false).includes(:projects, :project_memberships).order(created_at: :desc)
      @total_users = scope.count
      @total_pages = [ (@total_users.to_f / USERS_PER_PAGE).ceil, 1 ].max
      @page = params.fetch(:page, 1).to_i.clamp(1, @total_pages)
      @users = scope.offset((@page - 1) * USERS_PER_PAGE).limit(USERS_PER_PAGE)
    end

    def destroy
      user = User.where(demo_account: false).find(params[:id])
      if user.admin?
        redirect_to admin_users_path(page: params[:page]), alert: "Administrator accounts cannot be deleted here."
        return
      end

      unless params[:delete_confirmation] == "DELETE"
        redirect_to admin_users_path(page: params[:page]), alert: "User deletion was not confirmed."
        return
      end

      name = user.display_name
      user.destroy!
      redirect_to admin_users_path(page: params[:page]), notice: "#{name} and their account data were deleted."
    end
  end
end
