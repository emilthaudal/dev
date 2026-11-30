#!/bin/zsh
# Hourly disk cleanup: prunes old Docker data in Colima, removes git worktrees
# whose PR is merged (or closed 7+ days ago) and strips node_modules and Rust
# target dirs from worktrees it keeps that have been idle 3+ days. Run by ~/Library/LaunchAgents/com.emtb.dev-cleanup.plist.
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
# True when the worktree's last activity is at least $2 seconds old (default 24h).
# Activity is the newest of the HEAD commit, HEAD reflog, index and every path
# `git status` lists, so uncommitted edits count. Unknown timestamps count as 0
# but if all are unknown it is not idle.
worktree_idle() {
  local wt=$1 min=${2:-86400} latest=0 t idx e p skip=0
  t=$(git -C "$wt" log -1 --format=%ct HEAD 2>/dev/null); (( t > latest )) && latest=$t
  t=$(git -C "$wt" log -g -1 --date=unix --format=%gd HEAD 2>/dev/null)
  t=${${t#*@\{}%\}}; [[ $t == <-> ]] && (( t > latest )) && latest=$t
  idx=$(git -C "$wt" rev-parse --git-path index 2>/dev/null)
  [[ $idx == /* ]] || idx=$wt/$idx
  t=$(/usr/bin/stat -f %m "$idx" 2>/dev/null); [[ $t == <-> ]] && (( t > latest )) && latest=$t
  # NUL-separated entries "XY path"; a rename or copy is followed by its source path.
  for e in ${(0)"$(git -C "$wt" status --porcelain -z -uall 2>/dev/null)"}; do
    if (( skip )); then skip=0; continue; fi
    [[ $e[1] == [RC] || $e[2] == [RC] ]] && skip=1
    p=$wt/${e[4,-1]}
    # A deleted path has no mtime; its nearest existing parent changed instead.
    until [[ -e $p || -L $p || $p == $wt ]]; do p=${p:h}; done
    t=$(/usr/bin/stat -f %m "$p" 2>/dev/null); [[ $t == <-> ]] && (( t > latest )) && latest=$t
  done
  (( latest > 0 && $(/bin/date +%s) - latest >= min ))
}

# True when a line of $2 is the directory $1 or lies inside it. Fixed-string, so
# a path containing [ or * matches itself only.
path_in() { local l; for l in ${(f)2}; do [[ $l == "$1" || $l == "$1"/* ]] && return 0; done; return 1 }

# Removes node_modules dirs and Rust target dirs (a Cargo.toml beside them) from
# an idle worktree that is being kept. Nothing tracked by git is touched.
strip_deps() {
  local wt=$1 name=$2 d t top size kinds=() dirs=()
  (( protected )) && return
  worktree_idle "$wt" $STRIP_IDLE_SECS || return
  # Stops at every nested repo, worktree or submodule (a .git entry) above a
  # candidate: their dependencies belong to their own checks.
  for d in ${(f)"$(find "$wt" -mindepth 1 \( -type d -exec test -e '{}/.git' \; -prune \) -o \( -type d \( -name node_modules -o -name target \) -print -prune \) 2>/dev/null)"}; do
    [[ $d == "$wt"/* ]] || continue
    [[ ${d:t} == target && ! -f ${d:h}/Cargo.toml ]] && continue
    top=$(git -C "${d:h}" rev-parse --show-toplevel 2>/dev/null)
    [[ -n $top && ${top:A} == ${wt:A} ]] || continue
    git -C "$wt" check-ignore -q -- "$d" 2>/dev/null || continue
    [[ -n $(git -C "$wt" ls-files -- "$d" 2>/dev/null | head -1) ]] && continue
    # A checkout inside the dir (e.g. a patched package cloned into node_modules)
    # may hold local work, so the dir is left alone.
    [[ -n $(find "$d" -name .git -print -quit 2>/dev/null) ]] && continue
    # A dependency dir touched recently (a fresh install) counts as activity.
    t=$(/usr/bin/stat -f %m "$d" 2>/dev/null)
    [[ $t == <-> ]] && (( $(/bin/date +%s) - t < STRIP_IDLE_SECS )) && return
    dirs+=("$d")
  done
  (( ${#dirs} )) || return
  (( ${dirs[(I)*/node_modules]} )) && kinds+=(node_modules)
  (( ${dirs[(I)*/target]} )) && kinds+=(target)
  size=$(du -shc "${dirs[@]}" 2>/dev/null | tail -1 | cut -f1); size=${size// /}
  if [[ $DRY_RUN == 1 ]]; then
    echo "would strip $name: ${(j:, :)kinds} ($size)"
  elif rm -rf -- "${dirs[@]}"; then
    echo "stripped $name: ${(j:, :)kinds} ($size)"
  else
    echo "FAILED strip $name"
  fi
}

# Logs why a worktree stays and strips its dependencies when it is idle.
keep_idle() { echo "keep $name: $1"; strip_deps "$wt" "$name"; }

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
STRIP_IDLE_SECS=$((3*86400))
CLOSED_PR_SECS=$((7*86400))
TRACK_DIRS=$(setopt pipefail
  "$TRACKS" ls --json 2>/dev/null | jq -r '.tracks | map(.dir // empty) | .[]' &&
  "$TRACKS" sessions --json 2>/dev/null | jq -r '.sessions | map(select(.ended_at == null) | .cwd // empty) | .[]') || TRACKS_OK=0

find "$DEV" -maxdepth 4 -name .git -type d -prune 2>/dev/null | while read -r g; do
  repo=${g:h}
  [[ $repo == $DEV/wag/* ]] && token=$WORK_TOKEN || token=$PERSONAL_TOKEN

  [[ $DRY_RUN == 1 ]] || git -C "$repo" worktree prune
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
    # Worktrees something is using are never stripped either.
    protected=0
    path_in "$wt" "$BUSY" && protected=1
    grep -qF "\"$wt\"" "$HOME/.claude/settings.json" 2>/dev/null && protected=1
    [[ $TRACKS_OK != 1 ]] && protected=1
    path_in "$wt" "$TRACK_DIRS" && protected=1
    if [[ -n $(git -C "$wt" status --porcelain 2>/dev/null) ]]; then
      keep_idle "uncommitted changes"; continue
    fi
    # Ignored files are deleted too, so only allow regenerable build output.
    extra=$(git -C "$wt" status --porcelain --ignored 2>/dev/null | sed -n 's/^!! //p' | grep -vE "$REGENERABLE" | head -3)
    if [[ -n $extra ]]; then
      keep_idle "ignored files ${(f)extra}"; continue
    fi
    # The checks above don't see ignored files inside submodules.
    force=()
    if [[ -f $wt/.gitmodules ]]; then
      extra=$(git -C "$wt" submodule foreach --quiet --recursive 'git status --porcelain --ignored' 2>/dev/null | sed 's/^!! //' | grep -vE "$REGENERABLE" | head -3)
      if [[ -n $extra ]]; then
        keep_idle "changes in submodule ${(f)extra}"; continue
      fi
      # git refuses to remove a worktree with submodules without --force.
      force=(--force)
    fi
    if path_in "$wt" "$BUSY"; then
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
    if path_in "$wt" "$TRACK_DIRS"; then
      echo "keep $name: open track"; continue
    fi
    head=$(git -C "$wt" rev-parse HEAD 2>/dev/null)
    state=""; prsha=""; closedat=""
    if [[ -n $branch ]]; then
      # A failed lookup (offline after wake, auth, no GitHub remote) must
      # never read as "no PR", or the no-PR rule below could remove it.
      if ! pr=$(cd "$repo" && GH_TOKEN=$token gh pr list --head "$branch" --state all --json state,headRefOid,closedAt -q '(.[0] // empty) | "\(.state) \(.headRefOid) \(.closedAt)"' 2>/dev/null); then
        keep_idle "PR lookup failed"; continue
      fi
      read -r state prsha closedat <<<"$pr"
    fi
    in_default=0
    if [[ -n $defref ]] && git -C "$wt" merge-base --is-ancestor HEAD "$defref" 2>/dev/null; then
      in_default=1
    fi
    # Squash-merge deletes the remote branch, so HEAD may be on no remote.
    if [[ $in_default == 0 && -z $(git -C "$wt" branch -r --contains HEAD 2>/dev/null) ]] &&
       ! [[ $state == MERGED && -n $head && $head == $prsha ]]; then
      keep_idle "unpushed commits"; continue
    fi
    if [[ $state == OPEN ]]; then
      keep_idle "PR OPEN"; continue
    fi
    if [[ -n $state && $state != MERGED && $state != CLOSED ]]; then
      keep_idle "unknown PR state $state"; continue
    fi
    why=""
    if [[ $state == CLOSED ]]; then
      # Closed PRs are sometimes reopened, so wait a week and require 24h of idleness.
      closed_ts=$(/bin/date -j -u -f '%Y-%m-%dT%H:%M:%S' "${closedat[1,19]}" +%s 2>/dev/null)
      if [[ -z $closed_ts ]]; then
        keep_idle "PR CLOSED at unknown time"; continue
      fi
      if (( $(/bin/date +%s) - closed_ts < CLOSED_PR_SECS )); then
        keep_idle "PR CLOSED less than 7 days ago"; continue
      fi
      if ! worktree_idle "$wt"; then
        keep_idle "PR CLOSED but active in the last 24h"; continue
      fi
      why=", PR closed"
    elif [[ $state != MERGED ]]; then
      # No PR: done only when already in the default branch, and a worktree
      # just created from it also matches, so require 24h of idleness.
      # Claude session worktrees can sit idle while a session waits on a
      # question; only a merged PR removes them.
      if [[ $wt == */.claude/* ]]; then
        keep_idle "Claude session worktree without a merged PR"; continue
      fi
      if [[ $in_default == 0 ]]; then
        if [[ -n $branch ]]; then keep_idle "PR none, not in ${defref:-default branch}"; else keep_idle "detached HEAD not in ${defref:-default branch}"; fi; continue
      fi
      if ! worktree_idle "$wt"; then
        keep_idle "in $defref but active in the last 24h"; continue
      fi
    fi

    size=$(du -sh "$wt" 2>/dev/null | cut -f1); size=${size// /}
    if [[ $DRY_RUN == 1 ]]; then
      echo "would remove $name ($size$why)"
    elif git -C "$repo" worktree remove $force "$wt" 2>&1; then
      echo "removed $name ($size$why)"
    else
      echo "FAILED $name"
    fi
  done
done

df -h "$HOME" | tail -1
