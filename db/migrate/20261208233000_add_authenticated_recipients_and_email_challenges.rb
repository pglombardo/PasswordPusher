# frozen_string_literal: true

class AddAuthenticatedRecipientsAndEmailChallenges < ActiveRecord::Migration[8.1]
  def change
    add_column :pushes, :authenticated_recipients, :boolean, default: false, null: false

    create_table :email_challenges do |t|
      t.string :challengable_type, null: false
      t.bigint :challengable_id, null: false
      t.text :email_ciphertext, null: false
      t.string :email_digest, null: false
      t.string :code_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :consumed_at
      t.string :request_ip
      t.string :user_agent
      t.integer :failed_attempts, default: 0, null: false

      t.timestamps
    end

    add_index :email_challenges, [:challengable_type, :challengable_id], name: "index_email_challenges_on_challengable"
    add_index :email_challenges, :expires_at
    add_index :email_challenges, [:challengable_type, :challengable_id, :email_digest], name: "index_email_challenges_on_challengable_and_email_digest"
  end
end
