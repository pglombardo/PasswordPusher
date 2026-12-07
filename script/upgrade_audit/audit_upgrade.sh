#!/usr/bin/env bash
# Finds every Password Pusher installation on this host -- Docker or bare-metal, on RHEL-based or
# Debian-based Linux -- plus whatever sits in front of it as an HTTP gateway (Thruster, nginx,
# Apache, Caddy, Traefik), and compares each one against this fork's manifest to flag what an
# upgrade to the fork would change or might break. Read-only: runs no migration, writes no file
# outside /tmp, changes no service or container. Safe to run on a live production host.
#
# Usage: audit_upgrade.sh [--manifest PATH] [--skip-docker] [--skip-bare-metal]
#
# Exit status: 0 if nothing above INFO/OK was found, 1 if at least one WARN, 2 if at least one
# BLOCKER. Run as root (or with the "docker" group) for a complete picture -- without that,
# container and some systemd/process inspection steps are skipped with a note, not silently.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

MANIFEST="$SCRIPT_DIR/fork_manifest.txt"
DO_DOCKER=1
DO_BARE_METAL=1

while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) [ $# -ge 2 ] || { echo "--manifest needs a path" >&2; exit 64; }; MANIFEST="$2"; shift 2 ;;
    --skip-docker) DO_DOCKER=0; shift ;;
    --skip-bare-metal) DO_BARE_METAL=0; shift ;;
    -h|--help) awk '/^#!/{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 64 ;;
  esac
done

load_manifest "$MANIFEST"

# ---- gateway detection (host-level, applies to both docker and bare-metal installs) -------------
scan_gateway() {
  section "Gateway / reverse proxy"
  local found=0

  if command -v systemctl >/dev/null 2>&1; then
    local svc
    for svc in nginx httpd apache2 caddy traefik; do
      if systemctl is-active --quiet "$svc" 2>/dev/null; then
        found=1
        ok "$svc is running on the host."
        local d
        for d in /etc/nginx /etc/httpd /etc/apache2 /etc/caddy; do
          [ -d "$d" ] || continue
          local hits
          hits=$(grep -rlE 'proxy_pass|ProxyPass' "$d" 2>/dev/null)
          [ -n "$hits" ] && info "$svc config proxying somewhere (review target ports against each install below): $(echo "$hits" | tr '\n' ' ')"
        done
      fi
    done
  fi

  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    local proxy_containers
    proxy_containers=$(docker ps --format '{{.Image}}\t{{.Names}}\t{{.Ports}}' 2>/dev/null | grep -iE 'nginx|httpd|apache|caddy|traefik|haproxy' || true)
    if [ -n "$proxy_containers" ]; then
      found=1
      ok "Reverse-proxy container(s) found:"
      echo "$proxy_containers" | while IFS=$'\t' read -r image name ports; do
        info "  $name ($image) -- ports: $ports"
      done
    fi
  fi

  if [ "$found" -eq 0 ]; then
    info "No host-level reverse proxy detected. Each installation below may be its own gateway (Password Pusher's official image fronts itself with Thruster)."
  fi
}

# ---- docker installs -----------------------------------------------------------------------------
audit_docker_container() { # audit_docker_container <container_id>
  local cid="$1"
  local image name status
  image=$(docker inspect -f '{{.Config.Image}}' "$cid" 2>/dev/null)
  name=$(docker inspect -f '{{.Name}}' "$cid" 2>/dev/null | sed 's#^/##')
  status=$(docker inspect -f '{{.State.Status}}' "$cid" 2>/dev/null)

  section "Docker install: $name ($image) [$status]"

  if [ "$status" != "running" ]; then
    warn "Container is not running -- cannot query it live. Start it to get a full comparison, or review manually."
    return
  fi

  if ! timeout 10 docker exec "$cid" test -d /opt/PasswordPusher >/dev/null 2>&1; then
    info "No /opt/PasswordPusher directory inside -- this matched the passwordpusher/pwpush name filter but isn't a Password Pusher app itself (likely a sidecar: db, cache, etc). Skipping app-level checks."
    return
  fi

  local ports volumes
  ports=$(docker inspect -f '{{range $p, $b := .NetworkSettings.Ports}}{{$p}} {{end}}' "$cid" 2>/dev/null)
  volumes=$(docker inspect -f '{{range .Mounts}}{{.Destination}}<-{{.Source}} {{end}}' "$cid" 2>/dev/null)
  info "Ports: ${ports:-none published}"
  info "Volumes: ${volumes:-none}"

  if ! echo "$volumes" | grep -q '/opt/PasswordPusher/storage'; then
    warn "No volume mounted at /opt/PasswordPusher/storage -- the database/uploaded files may be ephemeral (lost on container recreation). Confirm before upgrading."
  else
    ok "Storage volume is mounted (data should survive recreating the container)."
  fi

  local app_version
  app_version=$(timeout 10 docker exec "$cid" cat /opt/PasswordPusher/VERSION 2>/dev/null | tr -d '[:space:]')
  compare_app_version "$app_version"

  local ruby_v
  ruby_v=$(timeout 10 docker exec "$cid" ruby -v 2>/dev/null)
  compare_ruby "$ruby_v"

  local migrations
  migrations=$(get_migrations_docker "$cid")
  compare_migrations "$migrations"

  if timeout 10 docker exec "$cid" sh -c 'ps aux 2>/dev/null | grep -q "[t]hrust"'; then
    ok "This container runs Thruster as its own gateway (proxying to Puma internally)."
  fi
}

scan_docker() {
  command -v docker >/dev/null 2>&1 || { section "Docker"; info "docker is not installed on this host."; return; }
  if ! docker info >/dev/null 2>&1; then
    section "Docker"
    warn "docker is installed but not usable by this user (not root, not in the docker group, or the daemon is down). Re-run as root for a full scan."
    return
  fi

  local ids
  ids=$(docker ps -a --format '{{.ID}}\t{{.Image}}\t{{.Names}}' 2>/dev/null | grep -iE 'passwordpusher|pwpush' | cut -f1)
  if [ -z "$ids" ]; then
    section "Docker"
    info "No container with an image or name matching passwordpusher/pwpush was found."
    return
  fi

  local cid
  for cid in $ids; do
    audit_docker_container "$cid"
  done
}

# ---- bare-metal installs -------------------------------------------------------------------------
looks_like_passwordpusher() { # looks_like_passwordpusher <path>
  [ -f "$1/app/models/push.rb" ] && grep -q "ApplicationRecord" "$1/app/models/push.rb" 2>/dev/null
}

find_candidate_roots() {
  # A newline-accumulated string, not a bash array: an empty array expanded under `set -u` errors
  # out on bash < 4.4 (RHEL7's stock /bin/bash), which this script must not assume is newer.
  local roots=""

  local p
  for p in /opt/PasswordPusher /opt/passwordpusher /opt/pwpush /srv/passwordpusher /srv/pwpush; do
    [ -d "$p" ] && roots="$roots
$p"
  done
  while IFS= read -r p; do roots="$roots
$p"; done < <(find /var/www /srv /home -maxdepth 3 -iname "*pwpush*" -o -iname "*passwordpusher*" 2>/dev/null)

  if command -v systemctl >/dev/null 2>&1; then
    local unit
    for unit in $(systemctl list-unit-files --type=service --no-legend 2>/dev/null | awk '{print $1}' | grep -iE 'pwpush|passwordpusher'); do
      local wd
      wd=$(systemctl show "$unit" -p WorkingDirectory --value 2>/dev/null)
      [ -n "$wd" ] && [ -d "$wd" ] && roots="$roots
$wd"
    done
  fi

  while IFS= read -r pid; do
    local cwd
    cwd=$(readlink -f "/proc/$pid/cwd" 2>/dev/null)
    [ -n "$cwd" ] && roots="$roots
$cwd"
  done < <(ps -eo pid,cmd 2>/dev/null | grep -E '[p]uma|[t]hrust' | awk '{print $1}')

  echo "$roots" | grep -v '^$' | sort -u
}

audit_bare_metal_install() { # audit_bare_metal_install <path>
  local root="$1"
  looks_like_passwordpusher "$root" || return 1

  section "Bare-metal install: $root"

  if [ -d "$root/.git" ]; then
    info "Git remote: $(git -C "$root" remote get-url origin 2>/dev/null || echo unknown), HEAD: $(git -C "$root" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  fi

  local app_version
  app_version=$([ -r "$root/VERSION" ] && tr -d '[:space:]' < "$root/VERSION")
  compare_app_version "$app_version"

  local ruby_v
  ruby_v=$(cd "$root" && ruby -v 2>/dev/null)
  [ -n "$ruby_v" ] && info "(Ruby version checked against whatever 'ruby' resolves to in this shell -- verify this matches the actual service user's rbenv/rvm/asdf version if they differ.)"
  compare_ruby "$ruby_v"

  if [ -f "$root/Gemfile.lock" ] && command -v bundle >/dev/null 2>&1; then
    if (cd "$root" && bundle check >/dev/null 2>&1); then
      ok "bundle check passes -- gems are already installed and satisfied."
    else
      info "bundle check failed or bundler unavailable here -- a 'bundle install' will likely be needed during the upgrade."
    fi
  fi

  local migrations
  migrations=$(get_migrations_local "$root")
  compare_migrations "$migrations"

  if pgrep -f "thrust" >/dev/null 2>&1; then
    ok "Thruster process found running on this host (likely this install's own gateway)."
  fi
}

scan_bare_metal() {
  local roots found=0
  roots=$(find_candidate_roots)
  [ -z "$roots" ] && { section "Bare-metal"; info "No bare-metal install found under common paths/systemd units/running processes."; return; }

  local r
  while IFS= read -r r; do
    [ -z "$r" ] && continue
    if audit_bare_metal_install "$r"; then
      found=1
    fi
  done <<< "$roots"

  [ "$found" -eq 0 ] && { section "Bare-metal"; info "Found candidate paths but none looked like a real Password Pusher checkout (no app/models/push.rb)."; }
}

# ---- main -----------------------------------------------------------------------------------------
detect_os
echo "Password Pusher upgrade-compatibility audit"
echo "Host OS: $OS_PRETTY ($OS_FAMILY-based)"
echo "Comparing against fork: $MF_FORK_REPO @ $MF_FORK_BRANCH (${MF_FORK_COMMIT:0:12}), manifest generated $MF_FORK_GENERATED_AT"
[ -n "${MF_UPSTREAM_ONLY_MIGRATIONS:-}" ] && echo "Note: this fork itself is behind upstream by: $MF_UPSTREAM_ONLY_MIGRATIONS -- regenerate the manifest before trusting this run."

scan_gateway
[ "$DO_DOCKER" -eq 1 ] && scan_docker
[ "$DO_BARE_METAL" -eq 1 ] && scan_bare_metal

section "Summary"
echo "  BLOCKER: $BLOCKER_COUNT"
echo "  WARN:    $WARN_COUNT"

if [ "$BLOCKER_COUNT" -gt 0 ]; then
  exit 2
elif [ "$WARN_COUNT" -gt 0 ]; then
  exit 1
else
  exit 0
fi
