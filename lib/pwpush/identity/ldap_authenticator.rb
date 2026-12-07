# frozen_string_literal: true

module Pwpush
  module Identity
    # Binds a user's own credentials against LDAP (never the service account -- SPEC-0001 §4.4
    # point 2, the only safe way to validate a password without storing it), then reads their
    # email/groups with the service account.
    #
    # Written against the real `net-ldap` gem's documented API (Net::LDAP, #bind, #search,
    # Net::LDAP::Filter.eq), but `net-ldap` is NOT in this Gemfile yet (see
    # docs/specs/0001-ldap-saml-sso-rbac.md, Fase 2 environment note) -- every `Net::LDAP`
    # reference here is inside a method body, and `net/ldap` is `require`d lazily inside
    # #authenticate/.test_connection, specifically so this file loads fine (Zeitwerk, eager_load
    # included) without the gem installed. It will only raise, cleanly (see rescue LoadError
    # below), if someone actually tries to log in via LDAP or test a bind before `bundle add
    # net-ldap` has been run for real.
    class LdapAuthenticator
      Result = Struct.new(:success?, :uid, :email, :groups, :raw_info, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(uid:, email:, groups:, raw_info:)
          new(success?: true, uid: uid, email: email, groups: groups, raw_info: raw_info)
        end
      end

      def self.test_connection(setting)
        new(setting).test_connection
      end

      def initialize(setting)
        @setting = setting
      end

      def authenticate(username:, password:)
        return Result.failure("blank credentials") if username.blank? || password.blank?

        require "net/ldap"

        user_dn = resolve_user_dn(username)
        return Result.failure("no such user: #{username}") unless user_dn

        user_connection = ldap_connection(auth: {method: :simple, username: user_dn, password: password})
        return Result.failure("bind failed") unless user_connection.bind

        attrs = fetch_attributes(user_dn)
        return Result.failure("could not read attributes for #{user_dn}") unless attrs

        email = Array(attrs[setting.ldap_email_attribute.downcase.to_sym]).first
        return Result.failure("user has no #{setting.ldap_email_attribute} attribute") if email.blank?

        groups = resolve_groups(username: username, user_dn: user_dn, user_attrs: attrs)

        Result.success(uid: user_dn, email: email, groups: groups, raw_info: attrs.transform_values { |v| Array(v) })
      rescue LoadError
        Result.failure("the net-ldap gem is not installed (run `bundle add net-ldap`)")
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      # Tests the *service account* bind (host/port/bind_dn/bind_password) -- the diagnostic used
      # by the "Test LDAP bind" button in /admin/authentication (SPEC-0001 §3.5), independent of
      # any end user's credentials.
      def test_connection
        require "net/ldap"

        connection = service_connection
        if connection.bind
          Result.success(uid: setting.ldap_bind_dn, email: nil, groups: [], raw_info: {})
        else
          Result.failure(connection.get_operation_result.message)
        end
      rescue LoadError
        Result.failure("the net-ldap gem is not installed (run `bundle add net-ldap`)")
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :setting

      def ldap_connection(auth:)
        Net::LDAP.new(host: setting.ldap_host, port: setting.ldap_port, encryption: encryption_options, auth: auth)
      end

      def service_connection
        ldap_connection(auth: {method: :simple, username: setting.ldap_bind_dn, password: setting.ldap_bind_password})
      end

      def encryption_options
        case setting.ldap_encryption
        when "starttls" then {method: :start_tls}
        when "simple_tls" then {method: :simple_tls}
        end
      end

      def resolve_user_dn(username)
        # .equals, not .eq -- .eq does no escaping at all (net-ldap's own doc comment on it says
        # so), so with .eq a crafted username breaks out of the filter's value position entirely
        # (e.g. injecting unescaped parens/`*`) and can widen which entry gets matched. username
        # here is attacker-controlled (the login form), so this is a real LDAP injection risk,
        # not a theoretical one -- found by actually re-reading this against net-ldap's source
        # during the Fase 4 pentest pass, not assumed safe from memory.
        filter = Net::LDAP::Filter.equals(setting.ldap_uid_attribute, username)
        entry = service_connection.search(base: setting.ldap_base_dn, filter: filter, size: 1)&.first
        entry&.dn
      end

      def fetch_attributes(user_dn)
        entry = service_connection.search(base: user_dn, scope: Net::LDAP::SearchScope_BaseObject)&.first
        entry&.to_h
      end

      # Two directory conventions, tried based on config (not auto-detected -- untested either
      # way, see the class comment and docs/specs/0001-ldap-saml-sso-rbac.md Fase 2 note):
      #
      # - AD-style: the group attribute (ldap_group_attribute, e.g. "memberOf") lives directly on
      #   the user's own entry, each value a group DN. Used when ldap_group_base_dn is blank.
      # - POSIX-style (groupOfNames/posixGroup, the project's own dev OpenLDAP from Fase 0): group
      #   membership is on the GROUP entry instead (`member` holding the user's DN, or
      #   `memberUid` holding their uid), under ldap_group_base_dn. Used when that's set.
      def resolve_groups(username:, user_dn:, user_attrs:)
        if setting.ldap_group_base_dn.present?
          search_groups_containing(username: username, user_dn: user_dn)
        else
          Array(user_attrs[setting.ldap_group_attribute.downcase.to_sym]).map { |dn| extract_group_name(dn) }
        end
      end

      def search_groups_containing(username:, user_dn:)
        # .equals (escaping), same reasoning as #resolve_user_dn: an unescaped, attacker-chosen
        # username here could otherwise inject extra filter clauses and make this match groups
        # the user isn't really in -- including, worst case, the group mapped to the owner role.
        filter = Net::LDAP::Filter.equals("member", user_dn) | Net::LDAP::Filter.equals("memberUid", username)
        entries = service_connection.search(base: setting.ldap_group_base_dn, filter: filter)
        Array(entries).map { |entry| extract_group_name(entry.dn) }
      end

      # "CN=pwpush-xpto,OU=groups,DC=empresa,DC=local" -> "pwpush-xpto"
      def extract_group_name(dn)
        dn.to_s.split(",").first.to_s.sub(/\Acn=/i, "")
      end
    end
  end
end
