module PrivacyMode
  module_function

  def enabled?
    SiteSetting.current.privacy_mode?
  end

  def surface_for(controller_path, action_name)
    case [ controller_path, action_name ]
    when [ "pages", "home" ]
      :landing
    when [ "devise/sessions", "new" ]
      :login
    when [ "pages", "hire" ], [ "pages", "showcase" ], [ "pages", "privacy" ], [ "pages", "terms" ],
         [ "users/registrations", "new" ], [ "users/registrations", "create" ]
      :blank
    end
  end
end
