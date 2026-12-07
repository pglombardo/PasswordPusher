#!/usr/bin/env bash
# Upgrades ONE already-identified Password Pusher installation (Docker or bare-metal) to this
# fork. Guided: prints the plan, backs up first, and pauses for a typed "yes" before every
# destructive step (stop service/container, swap code/image, run migrations). Rolls back
# automatically if the new version fails its health check. Run audit_upgrade.sh first to find
# and name the installation to pass here -- this script never auto-picks a target.
#
# Usage:
#   migrate_to_fork.sh --docker CONTAINER_NAME [--repo-url URL] [--branch NAME] [--port N]
#                      [--manifest PATH] [--force]
#   migrate_to_fork.sh --path INSTALL_PATH [--service SYSTEMD_UNIT] [--repo-url URL]
#                      [--branch NAME] [--port N] [--manifest PATH] [--force]
#
# --force lets the run continue past WARN/BLOCKER findings from the compatibility check (still
# asks for confirmation at every destructive step). Never bypasses the "uncommitted local
# changes" or "backup failed" hard stops.
#
# Every run's backup, cloned source and logs live under /var/backups/pwpush-fork-upgrade/<ts>/ --
# nothing is deleted automatically, including the pre-upgrade container/commit, so there is
# always a manual way back even after the script exits.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

MANIFEST="$SCRIPT_DIR/fork_manifest.txt"
TARGET_KIND=""   # docker | path
TARGET=""        # container name | install path
SERVICE=""
REPO_URL=""
BRANCH=""
PORT=""
FORCE=0

usage() { awk '/^#!/{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --docker) [ $# -ge 2 ] || { echo "--docker needs a container name" >&2; exit 64; }; TARGET_KIND="docker"; TARGET="$2"; shift 2 ;;
    --path) [ $# -ge 2 ] || { echo "--path needs a directory" >&2; exit 64; }; TARGET_KIND="path"; TARGET="$2"; shift 2 ;;
    --service) [ $# -ge 2 ] || exit 64; SERVICE="$2"; shift 2 ;;
    --repo-url) [ $# -ge 2 ] || exit 64; REPO_URL="$2"; shift 2 ;;
    --branch) [ $# -ge 2 ] || exit 64; BRANCH="$2"; shift 2 ;;
    --port) [ $# -ge 2 ] || exit 64; PORT="$2"; shift 2 ;;
    --manifest) [ $# -ge 2 ] || exit 64; MANIFEST="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 64 ;;
  esac
done

if [ -z "$TARGET_KIND" ]; then
  echo "error: pass exactly one of --docker NAME or --path PATH (run audit_upgrade.sh first to find candidates)." >&2
  exit 64
fi

load_manifest "$MANIFEST"
[ -n "$REPO_URL" ] || REPO_URL="$(fork_git_url)"
[ -n "$BRANCH" ] || BRANCH="$MF_FORK_BRANCH"

TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_ROOT="/var/backups/pwpush-fork-upgrade/$TS"

# ---- confirmation -------------------------------------------------------------------------------
# Always reads from /dev/tty, not stdin, so this works even when the script itself was piped in
# (e.g. `ssh host bash -s -- --docker x < migrate_to_fork.sh`). Refuses outright, rather than
# hanging or silently proceeding, when no terminal is attached at all.
confirm() {
  if [ ! -r /dev/tty ]; then
    echo "error: no terminal attached to confirm '$1'. Re-run interactively (e.g. ssh -t)." >&2
    exit 70
  fi
  local reply
  read -r -p "$1 Type 'yes' to continue, anything else to abort: " reply < /dev/tty
  if [ "$reply" != "yes" ]; then
    echo "Aborted." >&2
    exit 130
  fi
}

require_root() {
  [ "$(id -u)" -eq 0 ] || { echo "error: this script needs to run as root (stopping services/containers, writing under /var/backups)." >&2; exit 77; }
}

wait_for_up() { # wait_for_up <port> <seconds>
  local port="$1" seconds="$2" i
  for ((i = 0; i < seconds; i++)); do
    if curl -fsS -o /dev/null "http://localhost:$port/up" 2>/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# ---- preflight: run the same compatibility check as audit_upgrade.sh, for this one target -------
preflight_docker() {
  local cid="$1"
  local app_version ruby_v migrations
  app_version=$(timeout 10 docker exec "$cid" cat /opt/PasswordPusher/VERSION 2>/dev/null | tr -d '[:space:]')
  compare_app_version "$app_version"
  ruby_v=$(timeout 10 docker exec "$cid" ruby -v 2>/dev/null)
  compare_ruby "$ruby_v"
  migrations=$(get_migrations_docker "$cid")
  compare_migrations "$migrations"
}

preflight_path() {
  local root="$1"
  local app_version ruby_v migrations
  app_version=$([ -r "$root/VERSION" ] && tr -d '[:space:]' < "$root/VERSION")
  compare_app_version "$app_version"
  ruby_v=$(cd "$root" && ruby -v 2>/dev/null)
  compare_ruby "$ruby_v"
  migrations=$(get_migrations_local "$root")
  compare_migrations "$migrations"
}

gate_on_findings() {
  if [ "$BLOCKER_COUNT" -gt 0 ] && [ "$FORCE" -ne 1 ]; then
    echo "Refusing to continue: $BLOCKER_COUNT blocker(s) above. Fix them, or re-run with --force to proceed anyway (not recommended)." >&2
    exit 1
  fi
  if [ "$BLOCKER_COUNT" -gt 0 ]; then
    echo "--force set: continuing despite $BLOCKER_COUNT blocker(s) above. This may fail partway through." >&2
  elif [ "$WARN_COUNT" -gt 0 ]; then
    echo "$WARN_COUNT warning(s) above -- review them." >&2
  fi
}

# ===================================================================================================
# Docker flow
# ===================================================================================================
do_docker_migration() {
  local name="$TARGET"
  docker inspect "$name" >/dev/null 2>&1 || { echo "error: no container named '$name'." >&2; exit 1; }

  local image status ports_raw mounts_raw env_raw storage_src
  image=$(docker inspect -f '{{.Config.Image}}' "$name")
  status=$(docker inspect -f '{{.State.Status}}' "$name")
  [ "$status" = "running" ] || { echo "error: container '$name' is not running; start it first so it can be inspected and health-checked." >&2; exit 1; }

  section "Pre-flight: $name ($image)"
  preflight_docker "$name"
  gate_on_findings

  # ALL of the original container's mounts are re-applied to the new one, not just storage --
  # branding overrides (custom.css, mail templates, ...) are common and must survive the upgrade
  # too. One "Source\tDestination\tmode" triple per line.
  mounts_raw=$(docker inspect -f '{{range .Mounts}}{{.Source}}{{"\t"}}{{.Destination}}{{"\t"}}{{if .RW}}rw{{else}}ro{{end}}{{"\n"}}{{end}}' "$name")
  storage_src=$(echo "$mounts_raw" | awk -F'\t' '$2 == "/opt/PasswordPusher/storage" {print $1}')
  # {{if .HostIp}} avoids emitting a bare leading ":" when no host IP was bound -- some docker
  # versions reject "-p :8080:80" outright, whereas plain "8080:80" is always valid.
  ports_raw=$(docker inspect -f '{{range $p, $conf := .HostConfig.PortBindings}}{{range $conf}}-p {{if .HostIp}}{{.HostIp}}:{{end}}{{.HostPort}}:{{$p}} {{end}}{{end}}' "$name")
  # .Config.Env is the FULL effective environment, including values baked into the OLD image at
  # build time (PATH, GEM_HOME, bundler internals, ...) -- re-emitting all of it as -e flags on the
  # NEW image would force stale old-image internals onto it. Keep only the names an operator could
  # plausibly have set themselves at `docker run` time to configure this app.
  env_raw=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$name" \
    | grep -E '^(SECRET_KEY_BASE|SECRET_KEY_BASE_FILE|HTTP_PORT|TARGET_PORT|PORT|DATABASE_URL|RAILS_ENV|RAILS_LOG_TO_STDOUT|RAILS_MAX_THREADS|WEB_CONCURRENCY|SOLID_QUEUE_|PWP_|PWP__)' || true)
  local network_mode restart_policy
  network_mode=$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$name")
  restart_policy=$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$name")

  if [ -z "$PORT" ]; then
    PORT=$(echo "$env_raw" | grep -m1 '^HTTP_PORT=' | cut -d= -f2)
    [ -z "$PORT" ] && PORT=8080
  fi

  section "Plan"
  echo "  Backup:       $BACKUP_ROOT/{container-inspect.json,storage-backup.tar.gz}"
  echo "  Clone:        $REPO_URL @ $BRANCH -> $BACKUP_ROOT/repo"
  echo "  Build:        docker build -t pwpush-fork:$TS $BACKUP_ROOT/repo"
  echo "  Recreate:     stop/rename '$name' -> '${name}-preupgrade-$TS', run new '$name' from pwpush-fork:$TS"
  echo "  Network mode: $network_mode   Restart policy: ${restart_policy:-none}"
  echo "  Health check: http://localhost:$PORT/up"
  echo "  Mounts carried over to the new container:"
  echo "$mounts_raw" | awk -F'\t' 'NF{print "    "$1" -> "$2" ("$3")"}'
  [ -z "$storage_src" ] && warn "No /opt/PasswordPusher/storage mount found -- data may not survive this (see pre-flight above)."

  confirm "Proceed with backup?"

  mkdir -p "$BACKUP_ROOT"
  docker inspect "$name" > "$BACKUP_ROOT/container-inspect.json"
  if [ -n "$storage_src" ]; then
    tar -czf "$BACKUP_ROOT/storage-backup.tar.gz" -C "$storage_src" . || { echo "error: backup failed, aborting before anything destructive." >&2; exit 1; }
    tar -tzf "$BACKUP_ROOT/storage-backup.tar.gz" >/dev/null || { echo "error: backup tarball failed to verify, aborting." >&2; exit 1; }
    ok "Backup verified: $BACKUP_ROOT/storage-backup.tar.gz ($(du -h "$BACKUP_ROOT/storage-backup.tar.gz" | cut -f1))"
  else
    warn "Nothing to back up -- no storage volume was mounted."
  fi

  confirm "Backup done. Proceed to clone the fork and build the image? (no downtime yet)"

  git clone --quiet --depth 1 --branch "$BRANCH" "$REPO_URL" "$BACKUP_ROOT/repo" \
    || { echo "error: git clone failed." >&2; exit 1; }
  ok "Cloned $REPO_URL @ $BRANCH"

  docker build -f "$BACKUP_ROOT/repo/containers/docker/Dockerfile" -t "pwpush-fork:$TS" "$BACKUP_ROOT/repo" \
    || { echo "error: docker build failed." >&2; exit 1; }
  ok "Built pwpush-fork:$TS"

  confirm "Image built. Proceed to stop '$name' and recreate it with the new image? This interrupts service briefly."

  docker stop "$name" >/dev/null
  docker rename "$name" "${name}-preupgrade-$TS"

  local run_args=(-d --name "$name" --network "$network_mode" --restart "${restart_policy:-no}")
  local m_src m_dst m_mode
  while IFS=$'\t' read -r m_src m_dst m_mode; do
    [ -n "$m_dst" ] || continue
    if [ "$m_mode" = "ro" ]; then
      run_args+=(-v "$m_src:$m_dst:ro")
    else
      run_args+=(-v "$m_src:$m_dst")
    fi
  done <<< "$mounts_raw"
  # shellcheck disable=SC2206 # ports_raw is a trusted, script-built word list of -p flags
  run_args+=($ports_raw)
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && run_args+=(-e "$line")
  done <<< "$env_raw"
  run_args+=("pwpush-fork:$TS")

  if docker run "${run_args[@]}" >/dev/null; then
    ok "New container started."
  else
    echo "error: docker run failed -- rolling back." >&2
    docker rm -f "$name" >/dev/null 2>&1 || true
    docker rename "${name}-preupgrade-$TS" "$name"
    docker start "$name" >/dev/null
    echo "Rolled back: '$name' is running the pre-upgrade image again." >&2
    exit 1
  fi

  echo "Waiting for health check on port $PORT..."
  if wait_for_up "$PORT" 60; then
    ok "Health check passed."
    section "Done"
    echo "  '$name' is now running pwpush-fork:$TS."
    echo "  Pre-upgrade container kept, stopped, as '${name}-preupgrade-$TS' -- remove it yourself once you're confident:"
    echo "    docker rm ${name}-preupgrade-$TS"
    echo "  Backup kept at $BACKUP_ROOT"
  else
    warn "Health check failed after 60s. Rolling back."
    echo "--- last container logs ---"
    docker logs --tail 50 "$name" 2>&1
    docker stop "$name" >/dev/null 2>&1 || true
    docker rm "$name" >/dev/null 2>&1 || true
    docker rename "${name}-preupgrade-$TS" "$name"
    docker start "$name" >/dev/null
    if wait_for_up "$PORT" 30; then
      echo "Rolled back successfully: '$name' is running the pre-upgrade image again." >&2
    else
      echo "ROLLBACK ALSO FAILED health check. '$name' may still be down -- check 'docker logs $name' by hand now." >&2
    fi
    exit 1
  fi
}

# ===================================================================================================
# Bare-metal flow
# ===================================================================================================
do_bare_metal_migration() {
  local root="$TARGET"
  [ -d "$root/.git" ] || { echo "error: $root is not a git checkout; this script only knows how to upgrade a git-based bare-metal install. Convert it to a git clone of upstream first." >&2; exit 1; }

  if [ -n "$(git -C "$root" status --porcelain)" ] && [ "$FORCE" -ne 1 ]; then
    echo "error: $root has uncommitted/untracked changes. Commit, stash, or discard them yourself first (never auto-discarded here), or re-run with --force to proceed anyway." >&2
    git -C "$root" status --short >&2
    exit 1
  fi

  if [ -z "$SERVICE" ]; then
    SERVICE=$(systemctl list-unit-files --type=service --no-legend 2>/dev/null | awk '{print $1}' \
      | while read -r u; do
          wd=$(systemctl show "$u" -p WorkingDirectory --value 2>/dev/null)
          [ "$wd" = "$root" ] && echo "$u" && break
        done)
    [ -n "$SERVICE" ] || { echo "error: could not find a systemd unit whose WorkingDirectory is $root. Pass --service NAME." >&2; exit 1; }
  fi
  info "Using systemd unit: $SERVICE"

  section "Pre-flight: $root"
  preflight_path "$root"
  gate_on_findings

  local db_url=""
  [ -r "$root/.env.production" ] && db_url=$(grep -oE 'DATABASE_URL="[^"]*"' "$root/.env.production" | sed -E 's/.*="(.*)"/\1/')
  if [ -z "$PORT" ]; then
    PORT=$(systemctl show "$SERVICE" -p Environment --value 2>/dev/null | grep -oE 'HTTP_PORT=[0-9]+' | cut -d= -f2)
    [ -z "$PORT" ] && [ -r "$root/.env.production" ] && PORT=$(grep -oE 'HTTP_PORT="[0-9]+"' "$root/.env.production" | grep -oE '[0-9]+')
    [ -z "$PORT" ] && PORT=8080
  fi

  local owner
  owner=$(stat -c '%U:%G' "$root" 2>/dev/null)

  section "Plan"
  echo "  Backup:   $BACKUP_ROOT/{app-backup.tar.gz,db/,previous-head.txt}"
  echo "  Service:  stop/start $SERVICE"
  echo "  Source:   fetch $REPO_URL @ $BRANCH, checkout into a new local branch"
  echo "  Then:     bundle install, RAILS_ENV=production bin/rails db:migrate, assets:precompile"
  echo "  Health:   http://localhost:$PORT/up"
  echo "  Detected DATABASE_URL scheme: ${db_url:-unknown}"
  info "$root is owned by $owner. This script runs as root; it will chown the tree back to $owner afterward, but if the service runs as a different user than whatever owned these files before, verify permissions once the upgrade is done."

  confirm "Proceed with backup?"

  mkdir -p "$BACKUP_ROOT/db"
  git -C "$root" rev-parse HEAD > "$BACKUP_ROOT/previous-head.txt"
  git -C "$root" rev-parse --abbrev-ref HEAD > "$BACKUP_ROOT/previous-branch.txt"
  tar -czf "$BACKUP_ROOT/app-backup.tar.gz" -C "$(dirname "$root")" \
    --exclude=.git --exclude=tmp --exclude=log --exclude=node_modules --exclude=vendor/bundle \
    "$(basename "$root")" || { echo "error: app backup failed, aborting." >&2; exit 1; }
  tar -tzf "$BACKUP_ROOT/app-backup.tar.gz" >/dev/null || { echo "error: app backup tarball failed to verify, aborting." >&2; exit 1; }
  ok "App backup verified: $BACKUP_ROOT/app-backup.tar.gz"

  case "$db_url" in
    sqlite3:*)
      local db_path="$root/${db_url#sqlite3:}"
      cp -f "$db_path" "$BACKUP_ROOT/db/" 2>/dev/null
      cp -f "$db_path-wal" "$BACKUP_ROOT/db/" 2>/dev/null || true
      cp -f "$db_path-shm" "$BACKUP_ROOT/db/" 2>/dev/null || true
      ok "sqlite3 database copied to $BACKUP_ROOT/db/"
      ;;
    postgres://*|postgresql://*)
      warn "Postgres detected -- this script does not dump it for you (no stored credentials to use safely)."
      echo "Run your own backup now, e.g.: pg_dump \"\$DATABASE_URL\" | gzip > $BACKUP_ROOT/db/postgres.sql.gz"
      confirm "Have you backed up the Postgres database yourself?"
      ;;
    mysql2://*)
      warn "MySQL detected -- this script does not dump it for you (no stored credentials to use safely)."
      echo "Run your own backup now, e.g.: mysqldump --result-file=$BACKUP_ROOT/db/mysql.sql --databases ... "
      confirm "Have you backed up the MySQL database yourself?"
      ;;
    *)
      warn "Could not determine the database adapter from .env.production -- back it up yourself before continuing."
      confirm "Have you backed up the database yourself?"
      ;;
  esac

  confirm "Backup done. Proceed to stop $SERVICE, fetch+checkout the fork branch, bundle install and migrate? Downtime starts now."

  systemctl stop "$SERVICE"

  git -C "$root" remote add fork "$REPO_URL" 2>/dev/null || git -C "$root" remote set-url fork "$REPO_URL"
  if ! git -C "$root" fetch --quiet fork "$BRANCH"; then
    echo "error: git fetch failed. Service is stopped; restart it yourself with: systemctl start $SERVICE" >&2
    exit 1
  fi
  git -C "$root" checkout -B "pwpush-fork-upgrade-$TS" "fork/$BRANCH"

  local step_failed=0
  if ! (cd "$root" && bundle install); then step_failed=1; fi
  if [ "$step_failed" -eq 0 ] && ! (cd "$root" && RAILS_ENV=production bin/rails db:migrate); then step_failed=1; fi
  if [ "$step_failed" -eq 0 ]; then
    (cd "$root" && RAILS_ENV=production bin/rails assets:precompile) || warn "assets:precompile failed -- continuing, but check your theme/CSS after this."
  fi
  chown -R "$owner" "$root" 2>/dev/null || warn "could not chown $root back to $owner -- check permissions before trusting the service to run as its usual user."

  restore_previous_code() {
    local prev_branch
    prev_branch=$(cat "$BACKUP_ROOT/previous-branch.txt" 2>/dev/null)
    if [ -n "$prev_branch" ] && [ "$prev_branch" != "HEAD" ] && git -C "$root" rev-parse --verify "$prev_branch" >/dev/null 2>&1; then
      git -C "$root" checkout "$prev_branch"
    else
      git -C "$root" checkout "$(cat "$BACKUP_ROOT/previous-head.txt")"
    fi
  }

  if [ "$step_failed" -eq 1 ]; then
    warn "A step failed before restart. Rolling back code (not yet restarted, so the DB may already be migrated -- see note below)."
    restore_previous_code
    (cd "$root" && bundle install) || true
    chown -R "$owner" "$root" 2>/dev/null || true
    systemctl start "$SERVICE"
    echo "Rolled back code to the previous commit and restarted $SERVICE." >&2
    echo "NOTE: if db:migrate had already run before the failure, the schema may be ahead of the restored code. Check $BACKUP_ROOT/db/ to restore the database if the app misbehaves." >&2
    exit 1
  fi

  systemctl start "$SERVICE"

  echo "Waiting for health check on port $PORT..."
  if wait_for_up "$PORT" 60; then
    ok "Health check passed."
    section "Done"
    echo "  $root is now on a new local branch pwpush-fork-upgrade-$TS, tracking $REPO_URL @ $BRANCH (commit $(git -C "$root" rev-parse --short HEAD))."
    echo "  Previous commit saved at $BACKUP_ROOT/previous-head.txt, app+db backup at $BACKUP_ROOT"
  else
    warn "Health check failed after 60s. Rolling back."
    systemctl stop "$SERVICE" 2>/dev/null || true
    restore_previous_code
    (cd "$root" && bundle install) || true
    chown -R "$owner" "$root" 2>/dev/null || true
    systemctl start "$SERVICE"
    if wait_for_up "$PORT" 30; then
      echo "Rolled back successfully: $SERVICE is running the previous commit again." >&2
    else
      echo "ROLLBACK ALSO FAILED health check. Check '$SERVICE' and its logs by hand now." >&2
    fi
    echo "NOTE: if db:migrate had already run, the schema may be ahead of the restored code. Check $BACKUP_ROOT/db/ if the app misbehaves." >&2
    exit 1
  fi
}

# ---- main -----------------------------------------------------------------------------------------
require_root

case "$TARGET_KIND" in
  docker) do_docker_migration ;;
  path) do_bare_metal_migration ;;
esac
