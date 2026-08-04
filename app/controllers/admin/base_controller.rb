module Admin
  class BaseController < ApplicationController
    before_action :authenticate_user!
    before_action :require_admin!

    private

    def require_admin!
      redirect_to dashboard_path, alert: "You do not have access to the admin area." unless current_user.admin?
    end
  end
end
