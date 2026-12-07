module Admin
  class UsersController < ::AdminController
    def index
      @admin_users = User.where(admin: true).includes(memberships: :team).order(:email)
      @regular_users = User.where(admin: [false, nil]).includes(memberships: :team).order(:email).page(params[:page]).per(25)
    end

    def promote
      @user = User.find(params[:id])

      # "admin" is a real instance_role in its own right (User::INSTANCE_ROLES) distinct from
      # "owner" -- useful for a team that should administer Teams/GroupMappings/users org-wide
      # (e.g. an access-management team) without the extra things "owner" implies (local-login
      # break-glass under enforce_sso, SCIM token rotation). Defaults to "owner" so every existing
      # caller/test of this action keeps its prior behavior unless it opts into "admin".
      role = params[:role] == "admin" ? "admin" : "owner"

      if role == "owner" && !current_user.owner?
        redirect_to admin_users_path, alert: "Only the instance owner can promote another user to owner."
        return
      end

      begin
        # Dual-write: `admin` is a deprecated alias (SPEC-0001 §5) kept in sync for this release
        # so `User.where(admin: true)`-style queries stay accurate; `instance_role` is now the
        # source of truth read by User#admin?/#owner?. Raw SQL bypasses `attr_readonly :admin`,
        # same as before this change.
        ActiveRecord::Base.connection.execute(
          ActiveRecord::Base.sanitize_sql_array(["UPDATE users SET admin=true, instance_role=? WHERE users.id=?", role, @user.id])
        )
        @user.reload

        # Exact wording of the "owner" branch kept unchanged (existing tests match on it).
        notice = (role == "admin") ? "#{@user.email} has been promoted to administrator (without owner privileges)." : "#{@user.email} has been promoted to administrator."
        redirect_to admin_users_path, notice: notice
      rescue => e
        redirect_to admin_users_path, alert: "Failed to promote #{@user.email}: #{e.message}"
      end
    end

    def revoke
      @user = User.find(params[:id])

      # Prevent admin from revoking their own admin privileges
      if @user == current_user
        redirect_to admin_users_path, alert: "You cannot revoke your own administrator privileges."
        return
      end

      begin
        # Dual-write: see the comment in #promote above.
        ActiveRecord::Base.connection.execute(
          ActiveRecord::Base.sanitize_sql_array(["UPDATE users SET admin=false, instance_role=? WHERE users.id=?", "member", @user.id])
        )
        @user.reload

        redirect_to admin_users_path, notice: "Administrator privileges have been revoked from #{@user.email}."
      rescue => e
        redirect_to admin_users_path, alert: "Failed to revoke administrator privileges from #{@user.email}: #{e.message}"
      end
    end

    def destroy
      @user = User.find(params[:id])

      # Prevent admin from deleting their own account
      if @user == current_user
        redirect_to admin_users_path, alert: _("You cannot delete your own account.")
        return
      end

      user_email = @user.email

      if @user.destroy
        redirect_to admin_users_path, notice: "User #{user_email} has been deleted."
      else
        error_message = @user.errors.full_messages.to_sentence.presence || "Unknown error"
        redirect_to admin_users_path, alert: "Failed to delete user #{user_email}: #{error_message}"
      end
    end

    private
  end
end
