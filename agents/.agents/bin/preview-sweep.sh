#!/usr/bin/env bash
# Stops super_api preview stacks that have no app or test container running.
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

preview_script="$HOME/Developer/code/scripts/preview.sh"
worktree_root="$HOME/Developer"

hour=$((10#$(date +%H)))
if [[ "${1:-}" != "--force" ]] && ((hour < 9 || hour >= 17)); then
  exit 0
fi

docker info >/dev/null 2>&1 || exit 0

# An app or test container whose docker run client is gone, or reparented to launchd, has no owner left to stop it.
clients=$(ps -axo ppid=,command= | awk '$2 == "docker" && $3 == "run" { for (i = 4; i < NF; i++) if ($i == "--name") print $1, $(i + 1) }')
for container in $(docker ps --format '{{.Names}}' | grep -E -- '-preview-(app|test)$' || true); do
  if awk -v c="$container" '$2 == c && $1 != 1 { found = 1 } END { exit !found }' <<<"$clients"; then
    continue
  fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') removing orphaned $container"
  docker rm -fv "$container" >/dev/null
done

all=$(docker ps -a --format '{{.Names}}')
running=$(docker ps --format '{{.Names}}')

previews=$(grep -E -- '-preview-(postgres|redis)$' <<<"$all" | sed -E 's/-preview-(postgres|redis)$//' | sort -u || true)

for name in $previews; do
  if grep -E -- "^${name}-preview-" <<<"$running" | grep -qvE -- '-preview-(postgres|redis)$'; then
    continue
  fi
  echo "$(date '+%Y-%m-%d %H:%M:%S') stopping $name"
  bash "$preview_script" stop "$worktree_root/$name"
done
