#!/usr/bin/env bash
# Shared by audit_upgrade.sh and migrate_to_fork.sh: manifest loading, OS/version comparison,
# and the "ask the app itself which migrations are applied" lookup. Not meant to be run directly.

# ---- manifest -----------------------------------------------------------------------------------
load_manifest() { # load_manifest <path>
  local manifest="$1"
  if [ ! -f "$manifest" ]; then
    echo "error: manifest not found at $manifest" >&2
    echo "       copy script/upgrade_audit/fork_manifest.txt from the fork alongside this script," >&2
    echo "       or pass --manifest PATH." >&2
    exit 1
  fi

  # Defaulted to empty first so a manifest from an older script version (missing a newer key)
  # can't trip `set -u` later -- every MF_* reference stays a defined, just possibly empty, string.
  local k
  for k in FORK_REPO FORK_BRANCH FORK_COMMIT FORK_GENERATED_AT UPSTREAM_REPO UPSTREAM_REF \
    UPSTREAM_COMMIT APP_VERSION RUBY_VERSION_REQUIRED RAILS_VERSION SCHEMA_VERSION ALL_MIGRATIONS \
    FORK_ONLY_MIGRATIONS UPSTREAM_ONLY_MIGRATIONS SETTINGS_DIVERGES_FROM_UPSTREAM KEY_GEMS FORK_ONLY_GEMS; do
    printf -v "MF_$k" '%s' ""
  done

  # Parsed by hand (not `source`d) so a manifest file is never executed as code.
  while IFS='=' read -r key value; do
    case "$key" in
      ''|'#'*) continue ;;
    esac
    printf -v "MF_$key" '%s' "$value"
  done < "$manifest"
}

fork_git_url() { # https URL to clone, derived from FORK_REPO (owner/repo); override with --repo-url
  echo "https://github.com/$MF_FORK_REPO.git"
}

# ---- reporting ----------------------------------------------------------------------------------
WARN_COUNT=0
BLOCKER_COUNT=0

hr() { printf '%s\n' "--------------------------------------------------------------------------------"; }
section() { echo; hr; echo "## $*"; hr; }
info()    { echo "  [INFO]    $*"; }
ok()      { echo "  [OK]      $*"; }
warn()    { echo "  [WARN]    $*"; WARN_COUNT=$((WARN_COUNT + 1)); }
blocker() { echo "  [BLOCKER] $*"; BLOCKER_COUNT=$((BLOCKER_COUNT + 1)); }

version_lt() { # version_lt A B -- true if A < B
  [ "$1" = "$2" ] && return 1
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]
}

# ---- OS detection ---------------------------------------------------------------------------------
OS_FAMILY="unknown"
OS_PRETTY="unknown"
detect_os() {
  if [ -r /etc/os-release ]; then
    . /etc/os-release
    OS_PRETTY="${PRETTY_NAME:-$NAME}"
    case "${ID_LIKE:-$ID}" in
      *rhel*|*fedora*|*centos*) OS_FAMILY="rhel" ;;
      *debian*|*ubuntu*) OS_FAMILY="debian" ;;
      *) OS_FAMILY="unknown" ;;
    esac
  fi
}

# ---- migration lookup -----------------------------------------------------------------------------
# Prefers asking the app itself (via `rails runner`) over reading the DB directly: it works for
# any configured adapter (sqlite3/postgres/mysql2) without this script knowing the DB's
# credentials, and it is a read-only query (ActiveRecord::SchemaMigration), safe on a live app.
rails_runner_migrations_snippet='puts ActiveRecord::Base.connection.migration_context.get_all_versions.sort.join(",")'

# Looks like what the Rails snippet above actually prints: nothing, or digits joined by commas.
# Some docker/podman versions put an "OCI runtime exec failed" message on STDOUT (not stderr)
# when the binary doesn't exist in the target container, and some old app builds print a banner
# instead of failing outright -- either way, that text must never be mistaken for real migration
# data, so it's validated by shape before being trusted, not just by "is it non-empty".
looks_like_migration_list() { [ -z "$1" ] || [[ "$1" =~ ^[0-9]+(,[0-9]+)*$ ]]; }

get_migrations_docker() { # get_migrations_docker <container_id>
  local cid="$1" out
  out=$(timeout 45 docker exec "$cid" bin/rails runner "$rails_runner_migrations_snippet" 2>/dev/null)
  if [ -n "$out" ] && looks_like_migration_list "$out"; then echo "$out"; return 0; fi

  # Fallback: sqlite3 only, since that is the one adapter we can query without credentials.
  local db_url
  db_url=$(docker exec "$cid" sh -c 'echo "$DATABASE_URL"' 2>/dev/null)
  case "$db_url" in
    sqlite3:*)
      local db_path="${db_url#sqlite3:}"
      out=$(timeout 15 docker exec "$cid" sqlite3 "$db_path" \
        "select group_concat(version) from schema_migrations;" 2>/dev/null)
      looks_like_migration_list "$out" && echo "$out"
      ;;
  esac
}

get_migrations_local() { # get_migrations_local <install_path>
  local root="$1" out
  out=$(cd "$root" && timeout 45 env RAILS_ENV=production bin/rails runner "$rails_runner_migrations_snippet" 2>/dev/null)
  if [ -n "$out" ] && looks_like_migration_list "$out"; then echo "$out"; return 0; fi

  local db_url=""
  [ -r "$root/.env.production" ] && db_url=$(grep -oE 'DATABASE_URL="[^"]*"' "$root/.env.production" | sed -E 's/.*="(.*)"/\1/')
  case "$db_url" in
    sqlite3:*)
      local db_path="$root/${db_url#sqlite3:}"
      if [ -r "$db_path" ] && command -v sqlite3 >/dev/null; then
        out=$(sqlite3 "$db_path" "select group_concat(version) from schema_migrations;" 2>/dev/null)
        looks_like_migration_list "$out" && echo "$out"
      fi
      ;;
  esac
}

# ---- comparison against the manifest -----------------------------------------------------------
compare_migrations() { # compare_migrations "<comma-separated versions found on target>"
  local target="$1"
  if [ -z "$target" ]; then
    warn "Could not determine applied migrations automatically."
    info "Check by hand: bin/rails runner 'puts ActiveRecord::Base.connection.migration_context.get_all_versions.sort'"
    return
  fi

  local unknown="" pending_fork="" pending_upstream=""
  local v
  for v in ${target//,/ }; do
    echo "$MF_ALL_MIGRATIONS" | tr ',' '\n' | grep -q "^$v:" || unknown="${unknown:+$unknown,}$v"
  done

  local entry version
  for entry in ${MF_ALL_MIGRATIONS//,/ }; do
    version="${entry%%:*}"
    echo ",$target," | grep -q ",$version," && continue
    if echo ",$MF_FORK_ONLY_MIGRATIONS," | grep -q ",$entry,"; then
      pending_fork="${pending_fork:+$pending_fork,}$entry"
    else
      pending_upstream="${pending_upstream:+$pending_upstream,}$entry"
    fi
  done

  if [ -n "$unknown" ]; then
    warn "Target has migration version(s) this fork does not recognize: $unknown"
    info "This usually means the target runs a different/newer codebase than this fork is built on. Review before upgrading -- do not just run db:migrate blindly."
  else
    ok "Every migration already applied on the target is known to this fork."
  fi

  if [ -n "$pending_upstream" ]; then
    warn "Target is missing $(echo "$pending_upstream" | tr ',' '\n' | wc -l) migration(s) that are plain upstream PasswordPusher, not fork-specific: ${pending_upstream:0:300}$([ ${#pending_upstream} -gt 300 ] && echo ...)"
    info "The target predates even the upstream baseline this fork is built on -- expect a larger-than-usual migration run on upgrade."
  fi

  if [ -n "$pending_fork" ]; then
    local n
    n=$(echo "$pending_fork" | tr ',' '\n' | wc -l)
    info "$n fork-specific migration(s) will run on upgrade (Teams/RBAC, SSO/SAML/OIDC/SCIM, canaries, approvals, etc.) -- expected, this is the point of upgrading to the fork."
  fi

  if [ -z "$pending_upstream" ] && [ -z "$pending_fork" ]; then
    ok "Target is already fully up to date with this fork's migrations."
  fi
}

compare_ruby() { # compare_ruby "<ruby -v output or version string>"
  local detected="$1"
  [ -z "$detected" ] && { warn "Could not determine the Ruby version in effect for this install."; return; }

  local floor
  floor=$(echo "$MF_RUBY_VERSION_REQUIRED" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
  local have
  have=$(echo "$detected" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)

  if [ -z "$have" ]; then
    warn "Could not parse a Ruby version out of: $detected"
  elif version_lt "$have" "$floor"; then
    blocker "Ruby $have is older than the fork's floor ($MF_RUBY_VERSION_REQUIRED) -- bundle install will fail until Ruby is upgraded."
  else
    ok "Ruby $have satisfies the fork's requirement ($MF_RUBY_VERSION_REQUIRED)."
  fi
}

compare_app_version() { # compare_app_version "<detected VERSION string>"
  local detected="$1"
  [ -z "$detected" ] && { info "Could not read the target's VERSION file."; return; }
  if [ "$detected" = "$MF_APP_VERSION" ]; then
    ok "Target reports the same Password Pusher version as this fork ($detected)."
  else
    info "Target reports version $detected; this fork is based on $MF_APP_VERSION."
  fi
}
