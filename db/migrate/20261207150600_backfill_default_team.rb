# frozen_string_literal: true

# SPEC-0001 Fase 1 §5: zero-downtime migration of existing data into the new Teams model.
#
# Creates the "Default" team and, in the same deploy that introduces the teams/memberships/
# pushes.team_id columns, migrates every existing User (via a Membership, role "member") and
# every existing Push (via pushes.team_id) into it automatically. No manual operator step.
#
# Team-scoped role is "member" for everyone here regardless of instance_role: an owner/admin's
# instance-wide privilege already grants them admin rights over every team (see TeamPolicy /
# PushPolicy), so a redundant admin-role Membership row isn't needed for that to hold.
#
# Instances that never configure LDAP/SAML/Teams stay visually unchanged: with only the Default
# team in existence, team-scoped UI (team switcher, etc.) has nothing to show.
class BackfillDefaultTeam < ActiveRecord::Migration[8.1]
  class MigrationTeam < ActiveRecord::Base
    self.table_name = "teams"
  end

  class MigrationMembership < ActiveRecord::Base
    self.table_name = "memberships"
  end

  class MigrationUser < ActiveRecord::Base
    self.table_name = "users"
  end

  class MigrationPush < ActiveRecord::Base
    self.table_name = "pushes"
  end

  def up
    default_team = MigrationTeam.find_or_create_by!(slug: "default") do |t|
      t.name = "Default"
      t.default_team = true
    end

    say_with_time "creating memberships for existing users in the Default team" do
      existing_user_ids = MigrationUser.unscoped.pluck(:id)
      already_member_ids = MigrationMembership.where(team_id: default_team.id, user_id: existing_user_ids).pluck(:user_id)
      (existing_user_ids - already_member_ids).each do |user_id|
        MigrationMembership.create!(user_id: user_id, team_id: default_team.id, role: "member")
      end
    end

    say_with_time "assigning existing pushes to the Default team" do
      MigrationPush.unscoped.where(team_id: nil).update_all(team_id: default_team.id)
    end
  end

  def down
    default_team = MigrationTeam.find_by(slug: "default")
    return unless default_team

    MigrationPush.unscoped.where(team_id: default_team.id).update_all(team_id: nil)
    MigrationMembership.where(team_id: default_team.id).delete_all
    default_team.destroy
  end
end
