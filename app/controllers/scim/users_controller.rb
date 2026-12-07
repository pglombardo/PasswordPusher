# frozen_string_literal: true

# Fase 5: SCIM User provisioning/deprovisioning. Maps straight onto the existing User model by
# email (SCIM userName here) -- no separate "SCIM identity" row, unlike ExternalIdentity for
# LDAP/SAML/OIDC, because SCIM isn't a login method a user authenticates through: it's the IdP
# pushing lifecycle (create/update/deactivate) for an account that signs in some other way (local
# password, or one of the three federated providers). A User this controller creates gets the
# exact same no-usable-password/pre-confirmed shape as Pwpush::Identity::JitProvisioner#create_local_user! --
# the directory already vouched for them.
module Scim
  class UsersController < Scim::BaseController
    def index
      scope = User.order(:id)
      if (filter = parse_filter)
        scope = scope.where(email: filter) if filter
      end

      total = scope.count
      page = scope.offset(start_index - 1).limit(requested_count)
      render_scim_list(page.map { |user| user_representation(user) }, total: total)
    end

    def show
      user = User.find(params[:id])
      render_scim(user_representation(user))
    end

    def create
      email = scim_email_from(user_params)
      return render_scim_error(status: 400, detail: "userName is required") if email.blank?

      if User.exists?(email: email)
        return render_scim_error(status: 409, detail: "A user with this userName already exists")
      end

      user = User.create!(email: email, password: SecureRandom.hex(32), confirmed_at: Time.current)
      apply_active!(user, user_params)
      log_scim_event("scim_provision", detail: "created via SCIM", user: user)
      render_scim(user_representation(user), status: :created)
    end

    # PUT: full replace. PATCH: RFC 7644 PatchOp Operations. Fase 5 only needs the one attribute
    # IdPs actually drive through either verb in practice -- active -- not a general-purpose
    # patch engine for arbitrary SCIM paths.
    def update
      user = User.find(params[:id])
      was_active = !user.deactivated?

      if request.patch?
        apply_patch_operations!(user, params[:Operations] || [])
      else
        apply_active!(user, user_params)
      end

      if was_active != !user.deactivated?
        log_scim_event("scim_deprovision", detail: (user.deactivated? ? "deactivated" : "reactivated") + " via SCIM", user: user)
      end

      render_scim(user_representation(user))
    end

    # RFC 7644 allows DELETE to remove the resource outright, but a hard User#destroy here would
    # cascade-destroy every push that user ever created (User has_many :pushes, dependent:
    # :destroy) -- a single IdP-side offboarding action silently deleting someone's push history
    # is a far more destructive blast radius than what "deprovision this account" should mean.
    # Deactivating is the safe, reversible interpretation, and it's what most real IdP SCIM
    # connectors are actually configured to do for "deprovision" in the first place.
    def destroy
      user = User.find(params[:id])
      user.update!(deactivated_at: Time.current) unless user.deactivated?
      log_scim_event("scim_deprovision", detail: "deactivated via SCIM DELETE", user: user)
      head :no_content
    end

    private

    def user_params
      params.permit(:userName, :active, emails: [:value, :primary])
    end

    def scim_email_from(permitted)
      email = permitted[:userName].presence
      email ||= permitted[:emails]&.find { |e| e[:primary].to_s == "true" }&.dig(:value)
      email ||= permitted[:emails]&.first&.dig(:value)
      email.to_s.downcase.presence
    end

    def apply_active!(user, permitted)
      return unless permitted.key?(:active)

      set_active!(user, ActiveModel::Type::Boolean.new.cast(permitted[:active]))
    end

    def apply_patch_operations!(user, operations)
      Array(operations).each do |operation|
        op = operation[:op] || operation["op"]
        path = operation[:path] || operation["path"]
        value = operation.key?(:value) ? operation[:value] : operation["value"]
        next unless %w[replace add].include?(op.to_s.downcase)

        if path.to_s == "active"
          set_active!(user, ActiveModel::Type::Boolean.new.cast(value))
        elsif path.blank? && value.respond_to?(:key?) && value.key?(:active)
          set_active!(user, ActiveModel::Type::Boolean.new.cast(value[:active]))
        end
      end
    end

    def set_active!(user, active)
      user.update!(deactivated_at: active ? nil : Time.current)
    end

    def parse_filter
      filter = params[:filter].to_s
      match = filter.match(/userName\s+eq\s+"([^"]*)"/i)
      match && match[1].downcase
    end

    def user_representation(user)
      {
        schemas: ["urn:ietf:params:scim:schemas:core:2.0:User"],
        id: user.id.to_s,
        userName: user.email,
        emails: [{value: user.email, primary: true}],
        active: !user.deactivated?,
        meta: {
          resourceType: "User",
          created: user.created_at.iso8601,
          lastModified: user.updated_at.iso8601,
          location: scim_user_url(user)
        }
      }
    end
  end
end
