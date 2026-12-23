# frozen_string_literal: true

class AddNotifyRecipientsToPushes < ActiveRecord::Migration[8.1]
  def change
    add_column :pushes, :notify_recipients, :boolean, default: false, null: false
  end
end
