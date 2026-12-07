# frozen_string_literal: true

require "test_helper"

class Pwpush::Identity::JitProvisionerTest < ActiveSupport::TestCase
  test "creates a new local User and ExternalIdentity on first login" do
    assert_difference -> { User.count }, 1 do
      assert_difference -> { ExternalIdentity.count }, 1 do
        result = Pwpush::Identity::JitProvisioner.call(
          provider: "ldap",
          uid: "uid=alice,ou=people,dc=pwpush,dc=test",
          email: "Alice@Example.ORG",
          groups: []
        )

        assert result.new_identity
        assert_equal "alice@example.org", result.user.email
      end
    end
  end

  # Fase 4 pentest finding: auto-linking a brand new external identity to a pre-existing local
  # account, just because the directory/IdP asserts a matching email, is a real account-takeover
  # path (a compromised or misconfigured directory/IdP, or a self-editable LDAP mail attribute,
  # could claim someone else's email). Off by default now -- see
  # AuthenticationSetting#jit_link_existing_accounts_by_email's migration.
  test "refuses to link a new external identity to an existing local User by email match, by default" do
    existing = users(:luca)

    assert_no_difference -> { User.count } do
      assert_no_difference -> { ExternalIdentity.count } do
        assert_raises(Pwpush::Identity::JitProvisioner::ExistingAccountEmailCollision) do
          Pwpush::Identity::JitProvisioner.call(
            provider: "ldap",
            uid: "uid=luca,ou=people,dc=pwpush,dc=test",
            email: existing.email,
            groups: []
          )
        end
      end
    end
  end

  test "attaches a new ExternalIdentity to an existing local User with the same email, once an admin opts in" do
    AuthenticationSetting.current.update!(jit_link_existing_accounts_by_email: true)
    existing = users(:luca)

    assert_no_difference -> { User.count } do
      result = Pwpush::Identity::JitProvisioner.call(
        provider: "ldap",
        uid: "uid=luca,ou=people,dc=pwpush,dc=test",
        email: existing.email,
        groups: []
      )

      assert_equal existing, result.user
    end
  end

  test "a second login for the same uid finds the same user without creating a new one" do
    first = Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [])

    assert_no_difference -> { User.count } do
      assert_no_difference -> { ExternalIdentity.count } do
        second = Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [])

        assert_equal first.user, second.user
        assert_not second.new_identity
      end
    end
  end

  test "created users get an unusable random password and are pre-confirmed" do
    result = Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [])

    assert_not result.user.valid_password?("")
    assert result.user.confirmed_at.present?
  end

  test "syncs team memberships based on groups and logs jit_provision + membership_sync events" do
    team = Team.create!(name: "XPTO", slug: "xpto")
    GroupMapping.create!(external_group: "pwpush-xpto", team: team, role: "member")

    assert_difference -> { AuthenticationEvent.where(event: "jit_provision").count }, 1 do
      assert_difference -> { AuthenticationEvent.where(event: "membership_sync").count }, 1 do
        result = Pwpush::Identity::JitProvisioner.call(
          provider: "ldap",
          uid: "uid=alice,dc=test",
          email: "alice@example.org",
          groups: ["pwpush-xpto"]
        )

        assert result.user.memberships.exists?(team: team)
      end
    end
  end

  test "does not log membership_sync when nothing changed" do
    Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [])

    assert_no_difference -> { AuthenticationEvent.where(event: "membership_sync").count } do
      Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [])
    end
  end

  test "raw_info is refreshed on every login for an existing identity" do
    Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [], raw_info: {"mail" => ["alice@example.org"]})

    Pwpush::Identity::JitProvisioner.call(provider: "ldap", uid: "uid=alice,dc=test", email: "alice@example.org", groups: [], raw_info: {"mail" => ["alice@example.org"], "title" => ["Engineer"]})

    identity = ExternalIdentity.find_by(provider: "ldap", uid: "uid=alice,dc=test")
    assert_equal ["Engineer"], identity.raw_info["title"]
  end

  # Fase 5 Multi-IdP: a SAML NameID is only unique within its own IdP, so the exact same NameID
  # string from two different SamlIdentityProviders must never resolve to the same local account.
  test "provider_key disambiguates identical uids coming from two different SAML providers" do
    first = Pwpush::Identity::JitProvisioner.call(
      provider: "saml", provider_key: "acme", uid: "same-nameid@example.org", email: "person-a@acme.example.org"
    )
    second = Pwpush::Identity::JitProvisioner.call(
      provider: "saml", provider_key: "initech", uid: "same-nameid@example.org", email: "person-b@initech.example.org"
    )

    assert_not_equal first.user, second.user
    assert_equal 2, ExternalIdentity.where(provider: "saml", uid: "same-nameid@example.org").count

    # Logging in again through the same provider with the same uid resolves back to the same
    # user -- provider_key alone wasn't accidentally made part of a *new* identity every time.
    again = Pwpush::Identity::JitProvisioner.call(
      provider: "saml", provider_key: "acme", uid: "same-nameid@example.org", email: "person-a@acme.example.org"
    )
    assert_equal first.user, again.user
    assert_not again.new_identity
  end

  test "provider_key defaults to the empty string, matching every pre-Multi-IdP identity" do
    Pwpush::Identity::JitProvisioner.call(provider: "saml", uid: "legacy-nameid", email: "legacy@example.org")

    identity = ExternalIdentity.find_by(provider: "saml", uid: "legacy-nameid")
    assert_equal "", identity.provider_key
  end
end
