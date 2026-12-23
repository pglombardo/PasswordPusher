# frozen_string_literal: true

class AddNotifyEmailsCiphertextToPushes < ActiveRecord::Migration[8.1]
  def change
    add_column :pushes, :notify_emails_to_ciphertext, :text
    add_column :pushes, :notify_emails_to_locale_ciphertext, :text
  end
end
