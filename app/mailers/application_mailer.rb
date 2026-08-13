class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAIL_FROM", "deliverabl <support@deliverabl.io>")
  layout "mailer"
end
