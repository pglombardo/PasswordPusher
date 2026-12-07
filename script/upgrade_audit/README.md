# Upgrade compatibility audit and migration

Two scripts for taking an already-deployed Password Pusher installation to this fork:
`audit_upgrade.sh` finds and checks it (read-only), `migrate_to_fork.sh` upgrades it (guided,
with backup and rollback). Both work on Docker or bare-metal, RHEL-based or Debian-based hosts.

Copy the whole `script/upgrade_audit/` directory to the target server -- `migrate_to_fork.sh`
and `audit_upgrade.sh` both source `lib.sh`, and both read `fork_manifest.txt`:

```sh
scp -r script/upgrade_audit root@target:/tmp/
```

## 1. Audit (read-only)

```sh
ssh root@target '/tmp/upgrade_audit/audit_upgrade.sh'
```

Finds every install, plus whatever HTTP gateway sits in front of it (Thruster, nginx, Apache,
Caddy, Traefik), and compares each one against this fork to flag what an upgrade would change or
might break. Runs no migration and touches no service or container.

Run as root (or a user in the `docker` group) for a complete picture -- without that, container
inspection and some systemd/process checks are skipped with a note rather than silently.

Exit status: `0` nothing to flag, `1` at least one WARN, `2` at least one BLOCKER.

Flags: `--skip-docker`, `--skip-bare-metal`, `--manifest PATH` (defaults to
`fork_manifest.txt` next to the script).

## 2. Migrate (guided, makes changes)

Once the audit has told you *which* installation to upgrade, hand that same target to:

```sh
# Docker:
ssh -t root@target '/tmp/upgrade_audit/migrate_to_fork.sh --docker pwpush-prod'
# Bare-metal:
ssh -t root@target '/tmp/upgrade_audit/migrate_to_fork.sh --path /opt/PasswordPusher'
```

`-t` matters: the script needs a real terminal to ask for confirmation and refuses to run
without one, rather than hanging or silently proceeding.

It never auto-picks a target -- you always name one container or path. For each, it: re-runs
the same compatibility check as the audit (refuses on a BLOCKER unless you pass `--force`),
prints the exact plan, backs up (container+volume, or app dir+database) and verifies the backup
before touching anything, then pauses for a typed `yes` before every destructive step (stopping
the service/container, building/swapping the code, running migrations). If the new version
fails its `/up` health check, it automatically rolls back to the pre-upgrade container (kept,
stopped, never deleted) or the previous git commit.

Flags: `--repo-url URL` (default: this fork's own `origin`, as `https://github.com/<repo>.git`),
`--branch NAME` (default: this fork's current branch), `--port N` (default: auto-detected),
`--service NAME` (bare-metal only, if the systemd unit can't be found automatically), `--force`
(continue past WARN/BLOCKER findings; never bypasses the "uncommitted local changes" or "backup
failed" hard stops), `--manifest PATH`.

Everything it writes lives under `/var/backups/pwpush-fork-upgrade/<timestamp>/` on the target
and nothing in there is ever deleted automatically -- including the renamed pre-upgrade
container and the previous git commit -- so there's always a manual way back even after the
script exits. Known limitation: a Postgres/MySQL bare-metal install isn't dumped by the script
itself (no stored credentials to do that safely); it prints the dump command and asks you to
confirm you've run it yourself before continuing.

## Regenerating the manifest

`fork_manifest.txt` is generated, not hand-edited. Regenerate it whenever `db/migrate/`,
`Gemfile`, `VERSION` or `config/settings.yml` change, from a checkout with the `upstream`
remote (`pglombardo/PasswordPusher`) configured:

```sh
script/upgrade_audit/generate_manifest.sh
```

It diffs the current branch against `upstream/master` to tell fork-specific migrations/gems
apart from ones every Password Pusher install already has -- that split is what lets the audit
distinguish "this target is just behind upstream" from "this target is about to gain Teams/RBAC,
SSO/SAML/OIDC/SCIM, canaries and approvals."

## What it checks per installation found

- **Version**: the target's `VERSION` file vs this fork's.
- **Ruby**: the Ruby in effect vs the fork's `Gemfile` floor.
- **Migrations**: asks the app itself (`bin/rails runner`, read-only) which migrations are
  applied, falling back to a direct `sqlite3` read if that fails. Three outcomes per migration:
  - applied on the target but unknown to this fork -- **WARN**, the target may run a different
    or newer codebase than this fork is based on; don't just run `db:migrate` blindly.
  - missing on the target and plain upstream (not fork-specific) -- **WARN**, the target is
    behind even the baseline this fork is built on.
  - missing on the target and fork-specific -- **INFO**, expected: this is what the upgrade adds.
- **Docker**: whether `/opt/PasswordPusher/storage` is a mounted volume (otherwise data is
  ephemeral), ports, and whether the container runs Thruster as its own gateway.
- **Bare-metal**: `bundle check`, a running Thruster process, and the git remote/HEAD if the
  install is a git checkout.
- **Gateway**: nginx/Apache/Caddy/Traefik running on the host or as a sibling container, with a
  best-effort grep for `proxy_pass`/`ProxyPass` config -- reported for review, not asserted as
  definitely fronting a given installation.
