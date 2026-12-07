# frozen_string_literal: true

# SPEC-0001 §3.5/§4.7: audit trail for identity-federation events (sso_login, jit_provision,
# membership_sync, role_change, config_change). Deliberately a separate table from `audit_logs`:
# that table's push_id is NOT NULL (every row there is a push-view/access event), so it has no
# room for events with no push at all, like a login attempt or a config change.
class CreateAuthenticationEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :authentication_events do |t|
      t.string :event, null: false # login_success | login_failure | jit_provision | membership_sync | config_change
      t.string :provider # ldap | saml | nil for config_change
      t.belongs_to :user, foreign_key: true # nullable: a login_failure may have no matching User yet
      t.string :uid # external uid/DN attempted, independent of whether a User was found
      t.string :ip
      t.text :detail # admin-only diagnostic detail (e.g. raw LDAP bind error) -- never shown to the end user

      t.timestamps
    end

    add_index :authentication_events, :event
    add_index :authentication_events, :created_at
  end
end
