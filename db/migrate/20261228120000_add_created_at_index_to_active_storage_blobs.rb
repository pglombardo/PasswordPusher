# frozen_string_literal: true

class AddCreatedAtIndexToActiveStorageBlobs < ActiveRecord::Migration[8.1]
  def change
    add_index :active_storage_blobs, :created_at, if_not_exists: true
  end
end
