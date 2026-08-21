module Secrets
  # Reserves the sample-login credentials a customer/final-QA can use to see the
  # built app working without creating a real account, mirroring ProjectMasterKey's
  # pattern exactly: SecureRandom-generated (never AI-invented), stored encrypted,
  # handed out in-memory only. The email half isn't secret (every project gets the
  # same conventional address, since each project's data is already isolated), so
  # only the password is a ProjectSecret; the email is a plain constant here.
  #
  # This only reserves what the credentials WILL be — actually creating that user
  # inside the built application, and verifying login works, happens later against
  # the real deployed app (Autonomous::VerifySampleAccount, not yet built).
  class ProjectSampleAccount
    EMAIL = "demo@example.com"

    Credentials = Struct.new(:email, :password)

    def self.fetch_or_create!(project)
      secret = project.project_secrets.find_by(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD)
      password = secret&.value || create!(project)
      Credentials.new(EMAIL, password)
    end

    def self.create!(project)
      project.project_secrets.create!(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD, value: generate_password).value
    rescue ActiveRecord::RecordNotUnique
      project.project_secrets.find_by!(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD).value
    end

    def self.generate_password
      SecureRandom.alphanumeric(20)
    end
    private_class_method :generate_password
  end
end
