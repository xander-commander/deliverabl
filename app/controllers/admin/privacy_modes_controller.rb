module Admin
  class PrivacyModesController < BaseController
    def update
      enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled])
      SiteSetting.current.update!(privacy_mode: enabled)

      redirect_to admin_root_path, notice: "Privacy Mode turned #{enabled ? "on" : "off"}."
    end
  end
end
