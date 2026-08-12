class ApplicationController < ActionController::Base
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :expire_demo_session
  around_action :use_user_time_zone

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  protected

  def expire_demo_session
    return unless current_user&.demo_account? && current_user.demo_expires_at&.past?

    sign_out(current_user)
    redirect_to root_path, alert: "The one-hour demo session has ended."
  end

  def render_not_found
    render file: Rails.public_path.join("404.html"), layout: false, status: :not_found
  end

  def use_user_time_zone(&block)
    Time.use_zone(current_user&.time_zone.presence || Time.zone.name, &block)
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [ :full_name, :username, :time_zone, :terms_accepted ])
    devise_parameter_sanitizer.permit(:account_update, keys: [ :full_name, :username, :time_zone, :business_name, :website_url, :profile_private, :avatar ])
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) || (resource.admin? ? admin_root_path : dashboard_path)
  end

  def after_sign_up_path_for(_resource)
    session.delete(:after_sign_up_path) || dashboard_path
  end

  def after_sign_out_path_for(_resource_or_scope)
    root_path
  end
end
