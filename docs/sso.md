# LDAP, SAML (SSO), OIDC and Teams/RBAC

This covers the identity features added on top of upstream Password Pusher by this fork:
LDAP login, SAML (SSO) login, generic OIDC login, Teams, and role-based access control (RBAC).
Full product and technical rationale lives in [SPEC-0001](specs/0001-ldap-saml-sso-rbac.md); this
page is the admin-facing how-to.

> **Status:** unreleased, but implemented and validated for real -- against a real OpenLDAP
> server, a real Authentik instance (SAML) and real signed fixtures (SAML/OIDC), not just unit
> tests against stubs. `net-ldap`, `ruby-saml` and `jwt` are real `Gemfile`/`Gemfile.lock`
> dependencies. See `docs/specs/0001-ldap-saml-sso-rbac.md`'s Fase 1-5 sections for what's been
> validated how. All four Fase 5 items (SLO, generic OIDC, SCIM, Multi-IdP) are now implemented.

## Teams and roles

Every user belongs to one or more **Teams** via a `Membership` (user, team, role). On upgrade,
a `Default` team is created automatically and every existing user/push is migrated into it --
no manual action needed.

Roles:

| Role | Scope | Can |
|---|---|---|
| `owner` | Instance | Everything. The only role that can sign in locally when `enforce_sso` is on. Configures LDAP/SAML/OIDC/Teams. |
| `admin` | Instance or Team | Manages users/pushes within their scope. |
| `member` | Team | Creates, views and expires their own pushes. |
| `auditor` | Instance or Team | Read-only: sees push metadata and audit logs, never the decrypted payload. |

Manage teams at `/admin/teams`.

## LDAP login

Configure at `/admin/authentication` (instance owner only):

1. Enable LDAP, fill in the host, port, encryption (`starttls` recommended; avoid `plain` in
   production), service account DN/password, base DN, and the UID/email/group attribute names.
2. Click **Test LDAP bind** to verify the service account can bind before relying on it.
3. Save. The login page now shows a directory-login form below the local one.

Group membership is resolved two ways, depending on your directory:

- **AD-style**: the user entry itself has a `memberOf` attribute.
- **POSIX/OpenLDAP-style**: group entries list members separately -- set **Group base DN** so
  the authenticator searches there instead.

## SAML (SSO) login

1. At `/admin/authentication`, enable SAML and set the **SP entity ID** (your pwpush URL) and
   the **IdP metadata URL**. The page shows the ACS/callback URL and entity ID to give your IdP.
2. Create the application/provider on your IdP side using those two values. NameID format must
   be `emailAddress` or `persistent` -- pwpush rejects any other format, so the IdP must send a
   real, stable email-backed identity.
3. Save, then click **Fetch IdP metadata**. This parses the IdP's metadata XML (no extra gem
   needed -- it's done with Ruby's own `Net::HTTP`/`REXML`) to pull the SSO redirect URL and
   signing certificate. Re-run this whenever the IdP rotates its certificate.
4. Once metadata has been fetched, the login page shows a "Sign in with SSO" button.

There is currently no scheduled refresh of IdP metadata (it's admin-triggered, not a background
job) and no SP metadata endpoint for the IdP to auto-discover -- configure the IdP side manually,
as in the Fase 0 reference setup against Authentik.

### Single Logout (SLO)

If the IdP's metadata advertises a `SingleLogoutService` (fetched automatically along with the
SSO URL/certificate -- see "Fetch IdP metadata" above), signing out a SAML-authenticated user
redirects them to the IdP to end its session too, instead of only clearing the local one. This
also works the other way: if the IdP (or another SP sharing it) starts a logout, pwpush ends that
browser's local session when the IdP calls back.

If the IdP's metadata has no SLO endpoint, signing out still works -- it just only clears the
local session, same as before SLO existed.

### Multi-IdP: more than one SAML provider

The SAML settings above are for a single provider. If you need a second one -- SPEC-0001's own
example is two affiliated companies, each with their own IdP, both signing into the same
instance -- configure it separately at **SAML Identity Providers** (linked from this page). Each
one gets its own slug, its own ACS/callback URL (`/users/auth/saml/providers/<slug>/callback`),
and its own "Fetch metadata" action; the login page shows a "Sign in with <name>" button for
every one that's enabled and has fetched its metadata.

This is additive, not a replacement: the single SAML provider configured above keeps working
exactly as before, through its own original routes, independently of anything in this list.
Internally, both reuse the exact same `Pwpush::Identity::SamlAuthenticator` with zero changes --
it already took its settings as a plain object, so an entry from this list is a drop-in
replacement for the single provider's settings. A SAML NameID is only unique within its own IdP,
not globally, so an account provisioned through one of these providers is kept distinct (by that
provider's slug) from an account with the same NameID provisioned through a different one, or
through the original single provider.

Group mapping (`GroupMapping`, below) is shared across every provider, same as it already was
shared between LDAP and the single SAML provider -- a group name named "Engineering" maps to the
same Team regardless of which IdP sent it. Scoping group mappings per-provider is not
implemented; if two companies happen to use the same group name for different things, map that
name to the team that makes sense for your instance as a whole, or use distinctly-named groups
upstream.

## Generic OIDC login

1. At `/admin/authentication`, enable OIDC and fill in the **issuer** (your provider's base URL
   -- its `/.well-known/openid-configuration` must serve a discovery document), **client ID**
   and **client secret**. The page shows the redirect URI to register with the provider.
2. Save, then click **Fetch OIDC discovery document**. This parses the issuer's discovery JSON
   (Ruby/Rails stdlib only, no extra gem) to pull the authorization/token endpoints and the JWKS
   URI -- and refuses to proceed if the document's own `issuer` claim doesn't match the one
   configured (required by the OIDC spec itself, to rule out a mix-up pointing this client at a
   different authorization server). Re-run this if the provider rotates its endpoints.
3. Once fetched, the login page shows a "Sign in with OIDC" button.

This is a hand-rolled Authorization Code flow against the real `jwt` gem (ID token signature
verification via the provider's JWKS, cached for an hour) and Ruby's `Net::HTTP` -- not
`omniauth`/`omniauth_openid_connect`, same reasoning as SAML (see
`lib/pwpush/identity/saml_authenticator.rb`'s header comment): a gem that must already be loaded
when Devise sets up its modules would crash every page, not just OIDC login, if it's ever
missing from a deploy. Every login round-trip checks `state` (CSRF, no exceptions -- unlike
SAML's AuthnRequest-ID check, OIDC's `state` is always required here, since there is no
IdP-initiated flow to accommodate), the ID token's signature, issuer, audience, expiry, and
`nonce` (replay protection, asserted inside the signed token so it can't be stripped in transit).

There is no Single Logout/RP-initiated-logout equivalent for OIDC yet (unlike SAML's SLO,
above) -- signing out an OIDC user only clears the local session.

## SCIM provisioning

LDAP/SAML/OIDC login only create or update an account at sign-in time -- a user your directory
already removed can still have a live local session until it expires on its own. SCIM
provisioning closes that gap: your IdP pushes account lifecycle (create, update, deactivate) and
group membership to this instance directly, over `/scim/v2/*` (RFC 7643/7644), independent of
anyone actually signing in.

1. At `/admin/authentication`, enable SCIM provisioning, save, then click **Regenerate SCIM
   bearer token**. The new token is shown exactly once -- copy it immediately, it's stored only
   as a hash from then on (same digest+hint shape as your own API token).
2. Give your IdP's SCIM connector the base URL shown on that page (`/scim/v2`) and the bearer
   token. `GET /scim/v2/ServiceProviderConfig` is the discovery endpoint most connectors check
   before saving the connection.
3. Configure the IdP to push **Users** (create/update/deactivate) and, if you want group
   membership managed the same way, **Groups**.

What each SCIM verb actually does:

- **Create a User**: finds or creates a local account, matched by `userName` (email) -- the same
  no-usable-password, pre-confirmed shape as a JIT-provisioned LDAP/SAML/OIDC account, since the
  directory already vouched for them. A duplicate `userName` is a `409 Conflict`, not a silent
  link to an existing account -- SCIM's own spec semantics here, independent of the
  `jit_link_existing_accounts_by_email` setting above.
- **Deactivate a User** (`active: false`, via `PATCH`/`PUT`, or `DELETE`): blocks sign-in
  immediately *and* ends any session that's already live, the next time that session makes a
  request -- this is the actual point of SCIM for this project (de-provisioning that doesn't wait
  for the next login). `DELETE` deactivates rather than destroying the account: a hard delete
  would cascade-destroy every push that user ever created, a bigger blast radius than "this
  person shouldn't have access anymore."
- **Groups**: map onto Teams. Membership added/removed through SCIM is tracked with its own
  source (`"scim"`, alongside `"jit"` and `"manual"` -- see `Membership::SOURCES`), so it never
  touches a membership an admin granted by hand or one the JIT group-mapping resolver manages
  from an LDAP/SAML/OIDC login -- the same one-source-one-owner separation those two already
  keep from each other.

Only the `active` attribute on Users and `members` on Groups are handled -- this is scoped to the
actual stated goal (fast de-provisioning and group sync), not a general-purpose SCIM PATCH
engine for arbitrary attributes.

## Just-in-time (JIT) provisioning and group mapping

The first time someone signs in via LDAP, SAML or OIDC, pwpush creates a local account automatically
(no password usable for local login). On every login, group membership is re-synced:

- An external group mapped to a Team (`GroupMapping`) puts the user in that team with that role.
  There is no admin-UI screen for creating a `GroupMapping` yet -- `/admin/teams` only manages
  Team name/slug. Create one via `bin/rails runner` inside the container, e.g.
  `GroupMapping.create!(external_group: "pwpush-xpto", team: Team.find_by!(slug: "xpto"), role: "member")`
  -- see `docs/homelab-test-runbook.md` section 6 for worked examples. This is a product gap, not
  intentional design.
- An unmapped group puts the user in the `Default` team as a `member`.
- A group the user lost puts them out of the corresponding team -- **except** a membership an
  admin granted by hand (`source: manual`), which JIT sync never touches or removes.

**Linking into a pre-existing local account by email is off by default.** If an LDAP/SAML/OIDC login
asserts an email with no `uid`/`provider` match yet, but that email already belongs to an
existing local account, pwpush refuses the login (logged as a `login_failure` audit event) rather
than silently signing in as that account. A directory that lets a user edit their own email
attribute, or a compromised or misconfigured IdP, could otherwise use this to take over any
pre-existing local account just by asserting its email.

If you're migrating existing local accounts onto LDAP/SAML/OIDC and want their first SSO login to
pick up their existing account, turn on **"Link a new LDAP/SAML identity to an existing local account by
matching email"** in `/admin/authentication` for that migration window, then turn it back off.

## Enforcing SSO (and the break-glass path)

Turn on **Enforce SSO** at `/admin/authentication` to require LDAP/SAML/OIDC for everyone except the
instance owner. This is deliberately **not** an absolute lock: the owner can always reach a
local-password sign-in, behind a "Instance owner emergency sign-in" disclosure on the login page,
so a misconfigured or unreachable IdP can never lock every admin out. The check happens before
any password is verified, so a non-owner account's password is never even compared once SSO is
enforced for them.

The `/api/*` Bearer-token flow is unaffected by `enforce_sso` -- it was never part of the
session-based login flow it enforces.

## Rate limiting

LDAP bind attempts (`/users/auth/ldap`) and SAML callbacks (`/users/auth/saml/callback`) share
the same `rack-attack` throttle budgets as local login (5 attempts / 20s by IP, and by username
for LDAP). See `config/initializers/rack_attack.rb`.

## Audit log

Every login attempt -- local, LDAP, SAML or OIDC, success or failure -- and every configuration change
is recorded in `AuthenticationEvent`, independent of the existing push-scoped `AuditLog`.

## Hardening notes (from an internal pentest pass)

A few things worth knowing if you're reviewing this yourself:

- LDAP search filters are built with `Net::LDAP::Filter.equals` (which escapes the value), not
  `.eq` (which net-ldap's own docs say does no escaping at all) -- the username from the login
  form is untrusted input into an LDAP filter, same category of risk as SQL injection.
- A captured, still-valid SAMLResponse cannot be replayed to open a second session: each
  assertion's own ID is claimed once, in a cache keyed to its own validity window
  (`SamlAuthenticator#claim_assertion_once!`). SP-initiated logins are additionally bound to the
  specific AuthnRequest that started them, via the session.
- See "Linking into a pre-existing local account by email is off by default" above --
  the account-takeover risk that setting guards against was the one critical finding from this
  pass.
