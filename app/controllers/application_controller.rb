class ApplicationController < ActionController::Base
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  before_action :apply_privacy_mode
  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :require_terms_review!, unless: :skip_terms_review?
  around_action :use_user_time_zone
  helper_method :privacy_mode_enabled?

  # Controllers a signed-in user must always be able to reach, even with an
  # outstanding terms review — signing out, the review page itself, and the
  # generic acceptance-recording endpoint it posts to.
  TERMS_REVIEW_EXEMPT_CONTROLLERS = %w[terms_reviews terms_acceptances].freeze

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  protected

  def apply_privacy_mode
    surface = PrivacyMode.surface_for(controller_path, action_name)
    return unless surface && privacy_mode_enabled?

    case surface
    when :landing
      render "privacy_mode/home", layout: "privacy_mode"
    when :login
      render "privacy_mode/login", layout: "privacy_mode"
    when :blank
      head :ok
    end
  end

  def privacy_mode_enabled?
    return @privacy_mode_enabled if defined?(@privacy_mode_enabled)

    @privacy_mode_enabled = PrivacyMode.enabled?
  end

  # One mandatory checkpoint right after signup, before a customer can do
  # anything else in Deliverabl — reuses the same TermsAcceptance mechanism a
  # future purchase flow will also gate on, rather than a separate acceptance
  # path per flow.
  def require_terms_review!
    return unless user_signed_in?
    return if TermsAcceptance.kinds.keys.all? { |kind| current_user.terms_acceptances.exists?(kind: kind) }

    session[:post_terms_review_path] = request.fullpath if request.get?
    redirect_to terms_review_path
  end

  def skip_terms_review?
    devise_controller? || TERMS_REVIEW_EXEMPT_CONTROLLERS.include?(controller_path) || controller_path == "pages"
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

  def require_github_connection!
    return if current_user.github_installations.where(revoked_at: nil).exists?

    redirect_to edit_user_registration_path(anchor: "github-connection"), alert: "Connect GitHub before starting a new project. You only need to do this once."
  end

  private

  def project_onboarding_state(project)
    states = session[:project_onboarding].is_a?(Hash) ? session[:project_onboarding] : {}
    states[project.id.to_s] ||= {}
  end

  def update_project_onboarding_state(project, attributes)
    states = session[:project_onboarding].is_a?(Hash) ? session[:project_onboarding].deep_dup : {}
    states[project.id.to_s] = (states[project.id.to_s] || {}).merge(attributes.stringify_keys)
    session[:project_onboarding] = states
    states[project.id.to_s]
  end

  def clear_project_onboarding_state(project)
    states = session[:project_onboarding].is_a?(Hash) ? session[:project_onboarding].deep_dup : {}
    states.delete(project.id.to_s)
    session[:project_onboarding] = states
  end
end
