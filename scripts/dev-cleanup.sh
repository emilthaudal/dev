#!/bin/zsh
# Daily disk cleanup: prunes old Docker data in Colima and removes git worktrees
# whose PR is merged. Run by ~/Library/LaunchAgents/com.emtb.dev-cleanup.plist.
# DRY_RUN=1 dev-cleanup.sh  -> report only, delete nothing.

# CLEANUP_PATH_PREFIX lets the test put stub gh/docker/colima first.
export PATH="${CLEANUP_PATH_PREFIX:+$CLEANUP_PATH_PREFIX:}/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
# Read-only git calls must not rewrite a worktree's index (its mtime counts as activity).
export GIT_OPTIONAL_LOCKS=0
DEV=${DEV:-$HOME/Developer}
DRY_RUN=${DRY_RUN:-0}

echo "=== $(date '+%F %T') dev-cleanup (dry_run=$DRY_RUN)"

# --- Docker (Colima) -------------------------------------------------------
# Dangling anonymous volumes (64 hex char names) created 7+ days ago.
# Named volumes are never touched.
prune_anon_volumes() {
  local cutoff=$(( $(/bin/date +%s) - 7*86400 )) v ts created n=0
  for v in ${(f)"$(docker volume ls -qf dangling=true 2>/dev/null)"}; do
    [[ $v =~ '^[0-9a-f]{64}$' ]] || continue
    ts=$(docker volume inspect -f '{{.CreatedAt}}' "$v" 2>/dev/null)
    created=$(/bin/date -j -u -f '%Y-%m-%dT%H:%M:%S' "${ts[1,19]}" +%s 2>/dev/null) || continue
    (( created < cutoff )) || continue
    if [[ $DRY_RUN == 1 ]]; then
      echo "would remove anonymous volume ${v[1,12]} (created ${ts[1,10]})"
    else
      docker volume rm "$v" >/dev/null 2>&1 && echo "removed anonymous volume ${v[1,12]}" || echo "FAILED volume ${v[1,12]}"
    fi
    n=$((n+1))
  done
  if [[ $DRY_RUN == 1 ]]; then echo "anonymous volumes that would be removed: $n"; else echo "anonymous volumes removed: $n"; fi
}

# Only touches things unused for 3+ days so today's images and cache survive.
if colima status >/dev/null 2>&1; then
  if [[ $DRY_RUN == 1 ]]; then
    docker system df
    prune_anon_volumes
  else
    docker container prune -f --filter until=24h | tail -1
    docker image prune -af --filter until=72h | tail -1
    docker builder prune -af --filter until=72h | tail -1
    # Busy build days can outgrow the age filter, so also cap the cache size.
    docker builder prune -af --max-used-space 15GB | tail -1
    # No blanket volume prune: named volumes hold data. Containers are pruned
    # after 24h, which orphans their anonymous volumes, so those are removed
    # below once they are 7+ days old.
    prune_anon_volumes
    docker network prune -f --filter until=24h >/dev/null
    colima ssh -- sudo fstrim -a >/dev/null 2>&1
  fi
else
  echo "colima not running, skipping docker"
fi

# --- Worktrees -------------------------------------------------------------
# True when the worktree's HEAD commit, HEAD reflog and index are all 24h+ old.
# Unknown timestamps count as 0 but if all are unknown it is not idle.
worktree_idle() {
  local wt=$1 latest=0 t idx
  t=$(git -C "$wt" log -1 --format=%ct HEAD 2>/dev/null); (( t > latest )) && latest=$t
  t=$(git -C "$wt" log -g -1 --date=unix --format=%gd HEAD 2>/dev/null)
  t=${${t#*@\{}%\}}; [[ $t == <-> ]] && (( t > latest )) && latest=$t
  idx=$(git -C "$wt" rev-parse --git-path index 2>/dev/null)
  [[ $idx == /* ]] || idx=$wt/$idx
  t=$(/usr/bin/stat -f %m "$idx" 2>/dev/null); [[ $t == <-> ]] && (( t > latest )) && latest=$t
  (( latest > 0 && $(/bin/date +%s) - latest >= 86400 ))
}

# Tokens are per call, so the active gh account is never switched.
WORK_TOKEN=$(gh auth token --user emilthaudalwg 2>/dev/null)
PERSONAL_TOKEN=$(gh auth token --user emilthaudal 2>/dev/null)
# Directories some process (e.g. a running agent or shell) is sitting in.
BUSY=$(lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
REGENERABLE='(^|/)(node_modules|dist|build|out|coverage|\.turbo|\.next|target|\.build|\.terraform|\.terraform-bin|__pycache__|\.nyc_output|\.cache|cdk\.out|\.serverless|test-results|generated)(/|$)|(^|/)\.yarn/(cache|unplugged|install-state\.gz|build-state\.yml)|(^|/)\.DS_Store$|\.tsbuildinfo$|\.eslintcache$|(^|/)\.terraform\.lock\.hcl$|(^|/)\.husky/_(/|$)|(^|/)next-env\.d\.ts$'

# Folders that belong to open tracks: each track's card dir and the cwd of every
# session that has not ended. A stopped session waiting on Emil holds no cwd, so
# BUSY misses it. If tracks or jq fails, TRACKS_OK=0 keeps every worktree.
TRACKS=${TRACKS:-$HOME/.local/bin/tracks}
TRACKS_OK=1
TRACK_DIRS=$(setopt pipefail
  "$TRACKS" ls --json 2>/dev/null | jq -r '.tracks | map(.dir // empty) | .[]' &&
  "$TRACKS" sessions --json 2>/dev/null | jq -r '.sessions | map(select(.ended_at == null) | .cwd // empty) | .[]') || TRACKS_OK=0

find "$DEV" -maxdepth 4 -name .git -type d -prune 2>/dev/null | while read -r g; do
  repo=${g:h}
  [[ $repo == $DEV/wag/* ]] && token=$WORK_TOKEN || token=$PERSONAL_TOKEN

  git -C "$repo" worktree prune
  # The repo's default branch, e.g. origin/main, for "already merged" detection.
  defref=$(git -C "$repo" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
  if [[ -z $defref ]] && git -C "$repo" rev-parse -q --verify refs/remotes/origin/main >/dev/null 2>&1; then
    defref=origin/main
  fi
  # Fields: path, branch ref or "-" when detached, 1 when locked.
  git -C "$repo" worktree list --porcelain | awk '
    /^worktree /{ if (p != "") print p "\t" b "\t" l; p=substr($0,10); b="-"; l=0 }
    /^branch /{ b=substr($0,8) }
    /^locked/{ l=1 }
    END{ if (p != "") print p "\t" b "\t" l }' | tail -n +2 |
  while IFS=$'\t' read -r wt ref locked; do
    branch=${ref#refs/heads/}
    [[ $ref == - ]] && branch=""
    name=${wt:t}

    if [[ $locked == 1 ]]; then
      echo "keep $name: locked"; continue
    fi
    if [[ -n $(git -C "$wt" status --porcelain 2>/dev/null) ]]; then
      echo "keep $name: uncommitted changes"; continue
    fi
    # Ignored files are deleted too, so only allow regenerable build output.
    extra=$(git -C "$wt" status --porcelain --ignored 2>/dev/null | sed -n 's/^!! //p' | grep -vE "$REGENERABLE" | head -3)
    if [[ -n $extra ]]; then
      echo "keep $name: ignored files ${(f)extra}"; continue
    fi
    # The checks above don't see ignored files inside submodules.
    force=()
    if [[ -f $wt/.gitmodules ]]; then
      extra=$(git -C "$wt" submodule foreach --quiet --recursive 'git status --porcelain --ignored' 2>/dev/null | sed 's/^!! //' | grep -vE "$REGENERABLE" | head -3)
      if [[ -n $extra ]]; then
        echo "keep $name: changes in submodule ${(f)extra}"; continue
      fi
      # git refuses to remove a worktree with submodules without --force.
      force=(--force)
    fi
    if print -l -- $BUSY | grep -q "^$wt\(/\|$\)"; then
      echo "keep $name: in use"; continue
    fi
    # e.g. a plugin marketplace loaded from a worktree
    if grep -qF "\"$wt\"" "$HOME/.claude/settings.json" 2>/dev/null; then
      echo "keep $name: referenced in ~/.claude/settings.json"; continue
    fi
    if [[ $TRACKS_OK != 1 ]]; then
      echo "keep $name: tracks did not answer"; continue
    fi
    # Only a track working inside this worktree counts, not one whose dir is
    # the repo that holds it.
    if print -l -- ${(f)TRACK_DIRS} | grep -q "^$wt\(/\|$\)"; then
      echo "keep $name: open track"; continue
    fi
    head=$(git -C "$wt" rev-parse HEAD 2>/dev/null)
    state=""; prsha=""
    if [[ -n $branch ]]; then
      # A failed lookup (offline after wake, auth, no GitHub remote) must
      # never read as "no PR", or the no-PR rule below could remove it.
      if ! pr=$(cd "$repo" && GH_TOKEN=$token gh pr list --head "$branch" --state all --json state,headRefOid -q '(.[0] // empty) | "\(.state) \(.headRefOid)"' 2>/dev/null); then
        echo "keep $name: PR lookup failed"; continue
      fi
      read -r state prsha <<<"$pr"
    fi
    in_default=0
    if [[ -n $defref ]] && git -C "$wt" merge-base --is-ancestor HEAD "$defref" 2>/dev/null; then
      in_default=1
    fi
    # Squash-merge deletes the remote branch, so HEAD may be on no remote.
    if [[ $in_default == 0 && -z $(git -C "$wt" branch -r --contains HEAD 2>/dev/null) ]] &&
       ! [[ $state == MERGED && -n $head && $head == $prsha ]]; then
      echo "keep $name: unpushed commits"; continue
    fi
    if [[ $state == OPEN || $state == CLOSED ]]; then
      echo "keep $name: PR $state"; continue
    fi
    if [[ -n $state && $state != MERGED ]]; then
      echo "keep $name: unknown PR state $state"; continue
    fi
    if [[ $state != MERGED ]]; then
      # No PR: done only when already in the default branch, and a worktree
      # just created from it also matches, so require 24h of idleness.
      # Claude session worktrees can sit idle while a session waits on a
      # question; only a merged PR removes them.
      if [[ $wt == */.claude/* ]]; then
        echo "keep $name: Claude session worktree without a merged PR"; continue
      fi
      if [[ $in_default == 0 ]]; then
        if [[ -n $branch ]]; then echo "keep $name: PR none, not in ${defref:-default branch}"; else echo "keep $name: detached HEAD not in ${defref:-default branch}"; fi; continue
      fi
      if ! worktree_idle "$wt"; then
        echo "keep $name: in $defref but active in the last 24h"; continue
      fi
    fi

    size=$(du -sh "$wt" 2>/dev/null | cut -f1)
    if [[ $DRY_RUN == 1 ]]; then
      echo "would remove $name ($size)"
    elif git -C "$repo" worktree remove $force "$wt" 2>&1; then
      echo "removed $name ($size)"
    else
      echo "FAILED $name"
    fi
  done
done

df -h "$HOME" | tail -1
