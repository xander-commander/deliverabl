module Secrets
  # Generates and retrieves the unique Rails master key/credentials secret for a
  # customer's project. This is provisioned independently of deployment: every
  # Deliverabl-created Rails project gets its own master key from the start, so a
  # deployment provider can be configured later without retrofitting secret handling.
  #
  # The key is generated locally with SecureRandom (never invented by an AI model),
  # stored encrypted at rest via ActiveRecord::Encryption (never as plaintext), and
  # handed out in-memory only to the one caller that needs to inject it into that
  # project's isolated build environment. It is never written into the customer's
  # repository, logged, or included in any AI prompt/transcript.
  class ProjectMasterKey
    class AlreadyProvisioned < StandardError; end

    def self.fetch_or_create!(project)
      secret = project.project_secrets.find_by(kind: ProjectSecret::RAILS_MASTER_KEY)
      return secret.value if secret

      create!(project)
    end

    def self.create!(project)
      project.project_secrets.create!(kind: ProjectSecret::RAILS_MASTER_KEY, value: generate_key).value
    rescue ActiveRecord::RecordNotUnique
      raise AlreadyProvisioned, "Project #{project.id} already has a master key."
    end

    def self.rotate!(project)
      ApplicationRecord.transaction do
        project.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY).destroy_all
        create!(project)
      end
    end

    def self.destroy!(project)
      project.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY).destroy_all
    end

    def self.generate_key
      SecureRandom.hex(32)
    end
    private_class_method :generate_key
  end
end
