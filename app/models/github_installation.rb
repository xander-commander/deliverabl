class GithubInstallation < ApplicationRecord
  belongs_to :user
  has_many :github_repositories, dependent: :restrict_with_error

  validates :installation_id, :account_id, :account_login, :account_type, :repository_selection, presence: true
  validates :installation_id, uniqueness: { scope: :user_id }
  validates :account_id, uniqueness: { scope: :user_id }
  validates :account_login, length: { maximum: 100 }
  validates :account_type, inclusion: { in: %w[User Organization] }

  def active?
    revoked_at.nil?
  end

  def mark_revoked!
    update!(revoked_at: Time.current, user_access_token: nil, refresh_token: nil)
  end

  def user_access_token
    decrypt(user_access_token_ciphertext)
  end

  def user_access_token=(value)
    self.user_access_token_ciphertext = encrypt(value)
  end

  def refresh_token
    decrypt(refresh_token_ciphertext)
  end

  def refresh_token=(value)
    self.refresh_token_ciphertext = encrypt(value)
  end

  def self.encryptor
    key = ActiveSupport::KeyGenerator.new(Rails.application.secret_key_base).generate_key("github-installation-credentials", 32)
    ActiveSupport::MessageEncryptor.new(key)
  end

  private

  def encrypt(value)
    return if value.blank?

    self.class.encryptor.encrypt_and_sign(value)
  end

  def decrypt(value)
    return if value.blank?

    self.class.encryptor.decrypt_and_verify(value)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end
end
