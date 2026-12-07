# frozen_string_literal: true

# SPEC-0001 §3.4: tracks whether a Membership was granted manually (by an admin) or by JIT group
# sync, so Pwpush::Identity::GroupMappingResolver can resync/remove only the memberships *it*
# granted on a later login, without ever touching one an admin added by hand -- an admin-granted
# membership to a team with no corresponding group_mapping must survive the user's next login.
class AddSourceToMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :source, :string, default: "manual", null: false # manual | jit
  end
end
