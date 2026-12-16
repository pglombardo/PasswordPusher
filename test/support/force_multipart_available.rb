# frozen_string_literal: true

# Process-wide flag so Capybara's in-process Puma thread sees the same value
# as the test thread. Used to exercise the multipart submit handler on disk.
module ForceMultipartAvailable
  class << self
    attr_accessor :enabled
  end

  def available?
    ForceMultipartAvailable.enabled || super
  end
end

Pwpush::Multipart.singleton_class.prepend(ForceMultipartAvailable)
