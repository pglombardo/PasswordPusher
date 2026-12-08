# frozen_string_literal: true

class EmailChallenge < ApplicationRecord
  TTL = 15.minutes
  MAX_FAILED_ATTEMPTS = 5
  CODE_LENGTH = 6

  belongs_to :challengable, polymorphic: true

  has_encrypted :email

  validates :email, :email_digest, :code_digest, :expires_at, presence: true

  before_validation :normalize_and_digest_email

  scope :active, -> { where(consumed_at: nil).where("expires_at > ?", Time.current) }

  class << self
    # Creates a challenge and invalidates unused codes for the same push and email.
    # Returns the record and the plaintext code so the caller can email it.
    def issue!(challengable:, email:, request_ip: nil, user_agent: nil)
      normalized = normalize_email(email)
      digest = email_digest_for(normalized)

      where(challengable: challengable, email_digest: digest, consumed_at: nil).find_each(&:invalidate!)

      code = generate_code
      challenge = create!(
        challengable: challengable,
        email: normalized,
        email_digest: digest,
        code_digest: digest_code(code),
        expires_at: TTL.from_now,
        request_ip: request_ip.to_s[0, 255].presence,
        user_agent: user_agent.to_s[0, 255].presence
      )

      [challenge, code]
    end

    def normalize_email(email)
      email.to_s.gsub(/[\r\n]+/, "").strip.downcase
    end

    def email_digest_for(normalized_email)
      Digest::SHA256.hexdigest("#{normalized_email}#{pepper}")
    end

    def digest_code(code)
      Digest::SHA256.hexdigest("#{code}#{pepper}")
    end

    def generate_code
      format("%0#{CODE_LENGTH}d", SecureRandom.random_number(10**CODE_LENGTH))
    end

    def pepper
      Rails.application.secret_key_base
    end
  end

  def active?
    consumed_at.nil? && expires_at > Time.current && failed_attempts < MAX_FAILED_ATTEMPTS
  end

  def invalidate!
    update!(consumed_at: Time.current) if consumed_at.nil?
  end

  # Constant-time check. Success consumes the code. Five failures lock it out.
  def verify!(code)
    return false unless active?

    submitted = code.to_s.gsub(/\D/, "")
    expected = code_digest.to_s
    actual = self.class.digest_code(submitted)

    if submitted.length == CODE_LENGTH && ActiveSupport::SecurityUtils.secure_compare(expected, actual)
      update!(consumed_at: Time.current)
      true
    else
      increment!(:failed_attempts)
      invalidate! if failed_attempts >= MAX_FAILED_ATTEMPTS
      false
    end
  end

  private

  def normalize_and_digest_email
    return if email.blank?

    normalized = self.class.normalize_email(email)
    self.email = normalized
    self.email_digest = self.class.email_digest_for(normalized)
  end
end
