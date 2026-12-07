# frozen_string_literal: true

# Fase 5: SCIM provisioning's actual point (SPEC-0001's own wording: "de-provisioning automático
# sem esperar o próximo login"). Independent of Devise's :lockable (only mixed into User when
# Settings.enable_user_account_emails is on, see app/models/user.rb) so SCIM deprovisioning works
# the same way regardless of whether that setting is on -- see User#active_for_authentication?
# and ApplicationController's sign-out-if-deactivated check for the two places this is enforced:
# blocking a *new* sign-in, and ending a session that's already live.
class AddDeactivatedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :deactivated_at, :datetime
  end
end
