#!/usr/bin/env bash
# Removes linked worktrees of the code monorepo that are clean, pushed, finished and not open in any Rex or herdr pane.
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"

main=$HOME/Developer/code
stale_days=7
fetch_timeout_s=120
gh_timeout_s=20
pane_timeout_s=10
docker_timeout_s=20
build_allowlist=(_build/ deps/ node_modules/ tmp/ priv/plts/ priv/static/assets/ .elixir_ls/ .venv/ cover/
  assets/css/design_system/tokens.css assets/css/design_system/utilities/utilities.gen.css)

usage() {
  echo "usage: worktree-sweep.sh [--dry-run]" >&2
  exit 2
}

dry_run=false
case "$*" in
  "") ;;
  --dry-run) dry_run=true ;;
  *) usage ;;
esac

find_cli() {
  local path login_shell
  if ! path=$(command -v "$1"); then
    login_shell=$(dscl . -read "/Users/$(id -un)" UserShell | awk '{print $2}') || return 1
    path=$(timeout "$pane_timeout_s" "$login_shell" -lc "command -v $1" 2>/dev/null) || return 1
  fi
  [[ -x $path ]] || return 1
  echo "$path"
}

rx() {
  timeout "$pane_timeout_s" env -u REX_SESSION -u REX_BLOCK "$rex_bin" --autostart=false "$@"
}

rex_cwds() {
  local sessions session blocks block info ec
  sessions=$(rx ls --json | jq -r '.sessions[].session_id') || return 1
  for session in $sessions; do
    blocks=$(rx block ls -s "$session" --json |
      jq -r '.blocks[] | select(.creator_name == "com.superlogical.terminal") | .block_id') || return 1
    for block in $blocks; do
      ec=0
      info=$(rx block call -b "$block" process 2>/dev/null) || ec=$?
      # Rex exits 3 for a block that closed since it was listed
      if ((ec == 3)); then
        continue
      fi
      ((ec == 0)) || return 1
      jq -r '.foreground.cwd // empty' <<<"$info" || return 1
    done
  done
}

herdr_cwds() {
  timeout "$pane_timeout_s" "$herdr_bin" pane list |
    jq -r '[.result.panes[] | .foreground_cwd // .cwd] | if any(. == null) then error("pane without cwd") else .[] end'
}

# Rex must always answer, since terminal.sh's env check always says "none" under launchd
pane_cwds=
pane_error=
if ! rex_bin=$(find_cli rex); then
  pane_error="rex CLI not found"
elif cwds=$(rex_cwds); then
  pane_cwds+=$cwds$'\n'
else
  pane_error="Rex pane lookup failed"
fi
herdr_bin=$(find_cli herdr) || herdr_bin=
if [[ ${HERDR_ENV:-} == 1 || -n $herdr_bin ]] || pgrep -qx herdr; then
  if [[ -z $herdr_bin ]]; then
    pane_error="herdr is running but its CLI was not found"
  elif cwds=$(herdr_cwds); then
    pane_cwds+=$cwds$'\n'
  else
    pane_error="herdr pane lookup failed"
  fi
fi

in_pane() {
  local cwd
  while IFS= read -r cwd; do
    [[ -n $cwd ]] || continue
    if [[ $cwd == "$1" || $cwd == "$1"/* ]]; then
      return 0
    fi
  done <<<"$pane_cwds"
  return 1
}

untouched_days() {
  local wt=$1 gitdir path mtime newest=0
  gitdir=$(git -C "$wt" rev-parse --absolute-git-dir) || return 1
  # Not logs/HEAD, which reflog expiry in the main checkout rewrites for every worktree
  for path in "$gitdir/HEAD" "$gitdir/index" "$wt/.git" "$wt"; do
    [[ -e $path ]] || continue
    mtime=$(stat -f %m "$path")
    if ((mtime > newest)); then
      newest=$mtime
    fi
  done
  echo $((($(date +%s) - newest) / 86400))
}

# Prints the first ignored path that is not build output, matched at any depth
unlisted_ignored() {
  local line path entry
  while IFS= read -r line; do
    [[ $line == '!! '* ]] || continue
    path=${line#!! }
    for entry in "${build_allowlist[@]}"; do
      if [[ $path == "$entry"* || $path == */"$entry"* ]]; then
        continue 2
      fi
    done
    echo "$path"
    return
  done <<<"$1"
}

# Prints "<STATE> <number>", or NONE. An open PR outranks a merged one, which outranks a closed one.
branch_pr() {
  timeout "$gh_timeout_s" gh pr list --state all --head "$1" --json state,number |
    jq -er 'if length == 0 then "NONE"
      else (map(select(.state == "OPEN")) + map(select(.state == "MERGED")) + map(select(.state == "CLOSED")))[0]
        | "\(.state) \(.number)" end'
}

numbered_pr() {
  timeout "$gh_timeout_s" gh pr view "$1" --json state,number --jq '"\(.state) \(.number)"'
}

# A branch with no commits of its own is an ancestor too, so that alone also needs the untouched clock
judge_branch() {
  local wt=$1 branch=$2 on_main=false age_days= pr state number
  if git -C "$main" merge-base --is-ancestor "refs/heads/$branch" origin/main; then
    on_main=true
    age_days=$(untouched_days "$wt") || {
      reason="could not read its modification times"
      return
    }
    if ((age_days >= stale_days)); then
      verdict=remove reason="on origin/main, untouched for $age_days days" delete_branch=true
      return
    fi
  fi
  pr=$(branch_pr "$branch") || {
    reason="could not check PR"
    return
  }
  read -r state number <<<"$pr"
  case $state in
    MERGED) verdict=remove reason="PR #$number merged" delete_branch=true ;;
    CLOSED) verdict=remove reason="PR #$number closed without merging" delete_branch=$on_main ;;
    OPEN) reason="PR #$number open" ;;
    NONE)
      if $on_main; then
        reason="on origin/main without a merged PR, touched $age_days days ago"
      else
        reason="no PR and not merged into origin/main"
      fi
      ;;
    *) reason="could not check PR" ;;
  esac
}

judge_detached() {
  local wt=$1 name age_days pr state number
  name=$(basename "$wt")
  age_days=$(untouched_days "$wt") || {
    reason="could not read its modification times"
    return
  }
  if ((age_days >= stale_days)); then
    verdict=remove reason="detached, untouched for $age_days days"
    return
  fi
  if [[ ! $name =~ ^code-(review|feedback)-pr-([0-9]+)$ ]]; then
    reason="detached, touched $age_days days ago"
    return
  fi
  pr=$(numbered_pr "${BASH_REMATCH[2]}") || {
    reason="could not check PR"
    return
  }
  read -r state number <<<"$pr"
  case $state in
    MERGED) verdict=remove reason="PR #$number merged" ;;
    CLOSED) verdict=remove reason="PR #$number closed" ;;
    OPEN) reason="PR #$number open, touched $age_days days ago" ;;
    *) reason="could not check PR" ;;
  esac
}

# Sets verdict, reason and delete_branch
judge() {
  local wt=$1 branch=$2 flag=$3 real status ignored unpushed
  verdict=keep reason= delete_branch=false
  if [[ $wt == "$main" ]]; then
    reason="main checkout"
    return
  fi
  if [[ -n $flag ]]; then
    reason="worktree is $flag"
    return
  fi
  if [[ -n $pane_error ]]; then
    reason="$pane_error, so every worktree is kept"
    return
  fi
  real=$(cd "$wt" && pwd -P) || {
    reason="cannot enter $wt"
    return
  }
  if in_pane "$wt" || in_pane "$real"; then
    reason="a terminal pane is working in it"
    return
  fi
  # --no-optional-locks stops status refreshing the index, which would reset the untouched clock
  status=$(git -C "$wt" --no-optional-locks status --porcelain --ignored) || {
    reason="git status failed"
    return
  }
  if [[ -n $(grep -v '^!! ' <<<"$status" || true) ]]; then
    reason="uncommitted changes"
    return
  fi
  ignored=$(unlisted_ignored "$status")
  if [[ -n $ignored ]]; then
    reason="ignored files outside the build allowlist: $ignored"
    return
  fi
  unpushed=$(git -C "$wt" rev-list --max-count=1 HEAD --not --remotes) || {
    reason="git rev-list failed"
    return
  }
  if [[ -n $unpushed ]]; then
    reason="commits not on the remote"
    return
  fi
  if [[ -n $branch ]]; then
    judge_branch "$wt" "$branch"
  else
    judge_detached "$wt"
  fi
}

dk() {
  timeout "$docker_timeout_s" docker "$@"
}

# Names mirror scripts/preview.sh, as in watch_pr_session.sh's stop_preview. Fails only when docker stops answering.
stop_preview() {
  local network containers container
  network=$(basename "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g')-preview
  containers=$(dk ps -aq --filter "name=^$network-") || return 1
  for container in $containers; do
    dk rm -fv "$container" >/dev/null 2>&1 || true
  done
  for container in $(dk network inspect "$network" --format '{{range .Containers}}{{.Name}} {{end}}' 2>/dev/null); do
    dk network disconnect "$network" "$container" >/dev/null 2>&1 || true
  done
  dk network rm "$network" >/dev/null 2>&1 || true
  dk volume rm "$network-pgdata" "$network-deps" "$network-build" >/dev/null 2>&1 || true
}

cd "$main"

fetch_args=(--quiet)
if ! $dry_run; then
  fetch_args+=(--prune)
fi
if ! timeout "$fetch_timeout_s" git fetch "${fetch_args[@]}" origin; then
  echo "$(date '+%Y-%m-%d %H:%M:%S') git fetch failed, so every worktree is kept"
  exit 1
fi

default_branch=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || default_branch=origin/main
default_branch=${default_branch#origin/}

paths=()
branches=()
flags=()
porcelain=$(git worktree list --porcelain)
while IFS= read -r line; do
  case $line in
    "worktree "*)
      paths+=("${line#worktree }")
      branches+=("")
      flags+=("")
      ;;
    "branch refs/heads/"*) branches[${#paths[@]} - 1]=${line#branch refs/heads/} ;;
    locked* | prunable*) flags[${#paths[@]} - 1]=${line%% *} ;;
  esac
done <<<"$porcelain"

removed=0
kept=0
for i in "${!paths[@]}"; do
  wt=${paths[$i]}
  branch=${branches[$i]}
  name=$(basename "$wt")
  judge "$wt" "$branch" "${flags[$i]}"

  if [[ $verdict == keep ]]; then
    echo "kept $name: $reason"
    kept=$((kept + 1))
    continue
  fi
  if ! dk info >/dev/null 2>&1; then
    echo "kept $name: docker is not available, so its preview cannot be stopped"
    kept=$((kept + 1))
    continue
  fi
  if [[ $branch == main || $branch == "$default_branch" ]]; then
    delete_branch=false
    reason+=", default branch kept"
  fi
  if $dry_run; then
    if $delete_branch; then
      reason+=", branch to be deleted"
    fi
    echo "would remove $name ($reason)"
    removed=$((removed + 1))
    continue
  fi

  if ! error=$(git worktree remove "$wt" 2>&1); then
    echo "kept $name: git worktree remove failed: ${error%%$'\n'*}"
    kept=$((kept + 1))
    continue
  fi
  if ! stop_preview "$wt"; then
    reason+=", preview not stopped as docker stopped answering"
  fi
  if $delete_branch; then
    if git branch -d "$branch" >/dev/null 2>&1; then
      reason+=", branch deleted"
    else
      reason+=", branch kept as git branch -d refused"
    fi
  fi
  echo "removed $name ($reason)"
  removed=$((removed + 1))
done

if $dry_run; then
  echo "$(date '+%Y-%m-%d %H:%M:%S') dry run: $removed would be removed, $kept kept"
else
  echo "$(date '+%Y-%m-%d %H:%M:%S') $removed removed, $kept kept"
fi
