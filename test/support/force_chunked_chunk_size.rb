# frozen_string_literal: true

# Process-wide chunk size so Capybara's in-process Puma thread sees the same
# value as the test thread. Used to exercise the chunked path with fixture files.
module ForceChunkedChunkSize
  class << self
    attr_accessor :bytes
  end

  def chunk_size_bytes
    ForceChunkedChunkSize.bytes || super
  end
end

Pwpush::Chunked.singleton_class.prepend(ForceChunkedChunkSize)
