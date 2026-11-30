#!/bin/zsh
# Fixture test for dev-cleanup.sh. Usage: test.zsh [path-to-script]
SCRIPT=${1:-${0:A:h}/../scripts/dev-cleanup.sh}
T=$(mktemp -d /tmp/dev-cleanup-test.XXXXXX) || exit 1
T=${T:A}
BUSY_PID=; BUSY_PID2=
trap 'kill $BUSY_PID $BUSY_PID2 2>/dev/null; rm -rf "$T"' EXIT
export HOME=$T/home DEV=$T/dev GIT_CONFIG_GLOBAL=$T/gitconfig GIT_CONFIG_SYSTEM=/dev/null
mkdir -p $HOME/.claude $DEV $T/bin $T/prs; echo '{}' > $HOME/.claude/settings.json
git config --global user.email t@t; git config --global user.name t
git config --global init.defaultBranch main; git config --global protocol.file.allow always
NOW=$(date +%s); OLD="$((NOW-10*86400)) +0000"
git_old() { GIT_COMMITTER_DATE=$OLD GIT_AUTHOR_DATE=$OLD git "$@"; }

# --- stubs
cat > $T/bin/gh <<'EOF'
#!/bin/zsh
[[ $1 == auth ]] && { echo tok; exit 0; }
# gh pr list --head BRANCH ...
f=$STUB_PRS/${${4}//\//_}; [[ -f $f.err ]] && { echo "error connecting to api.github.com" >&2; exit 1; }
[[ -f $f ]] && cat $f; exit 0
EOF
cat > $T/bin/colima <<'EOF'
#!/bin/zsh
exit 0
EOF
cat > $T/bin/docker <<'EOF'
#!/bin/zsh
echo "docker $*" >> $STUB_LOG
case "$1 $2" in
  "volume ls") print -l $ANON8 $ANON2 named_data;;
  "volume inspect") case "${@[-1]}" in $ANON8) date -u -v-8d +%Y-%m-%dT%H:%M:%SZ;; $ANON2) date -u -v-2d +%Y-%m-%dT%H:%M:%SZ;; *) date -u -v-30d +%Y-%m-%dT%H:%M:%SZ;; esac;;
esac
exit 0
EOF
cat > $T/bin/tracks <<'EOF'
#!/bin/zsh
case $1 in ls) echo '{"tracks":[]}';; sessions) echo '{"sessions":[]}';; esac
EOF
chmod +x $T/bin/*
export TRACKS=$T/bin/tracks
export CLEANUP_PATH_PREFIX=$T/bin STUB_PRS=$T/prs STUB_LOG=$T/docker.log
export ANON8=$(printf 'a%.0s' {1..64}) ANON2=$(printf 'b%.0s' {1..64})

# --- repos
git init -q --bare $T/origin.git
git clone -q $T/origin.git $DEV/proj 2>/dev/null
cd $DEV/proj
printf 'target/\nnode_modules/\n.env*\n' > .gitignore; echo a > f; echo '[package]' > Cargo.toml; mkdir docs; echo d > docs/d
git add -A; git_old commit -qm init; git push -q origin main
git remote set-head origin main >/dev/null
# make an extra remote commit to main so squash cases differ
SQ=0
typeset -A EXPECT   # name -> removed|kept
wt_new() { # name [old]  (new branch at main, old timestamps)
  GIT_COMMITTER_DATE=$OLD git worktree add -q -b $1 $DEV/$1 main 2>/dev/null
  touch -t $(date -v-10d +%Y%m%d%H%M) $(git -C $DEV/$1 rev-parse --git-path index) 2>/dev/null
}
commit_in() { (cd $DEV/$1 && echo $2 > $2 && git add -A && git_old commit -qm $2 && [[ $3 == push ]] && git push -q origin $1); }
ago() { date -u -v-$1d +%Y-%m-%dT%H:%M:%SZ; }
# pr NAME STATE [SHA] [CLOSED_AT]
pr() { echo "$2 ${3:-$(git -C $DEV/$1 rev-parse HEAD)} $4" > $STUB_PRS/$1; }
age_index() { touch -t $(date -v-10d +%Y%m%d%H%M) $(git -C $DEV/$1 rev-parse --git-path index); }
OLDT() { touch -h -t $(date -v-10d +%Y%m%d%H%M) "$@"; }
deps() { mkdir -p $DEV/$1/node_modules/pkg $DEV/$1/target/debug $DEV/$1/web/node_modules $DEV/$1/docs/target; echo x > $DEV/$1/node_modules/pkg/i.js; echo x > $DEV/$1/target/debug/b; echo x > $DEV/$1/docs/target/keep; OLDT $DEV/$1/node_modules $DEV/$1/target $DEV/$1/web/node_modules $DEV/$1/docs/target; }

wt_new merged-target; commit_in merged-target c1 push; mkdir $DEV/merged-target/target; echo x > $DEV/merged-target/target/x; pr merged-target MERGED; EXPECT[merged-target]=removed
wt_new squash; commit_in squash c2; pr squash MERGED; EXPECT[squash]=removed
wt_new open; commit_in open c3 push; pr open OPEN; EXPECT[open]=kept
wt_new closed-recent; commit_in closed-recent c4 push; age_index closed-recent; pr closed-recent CLOSED "" $(ago 2); EXPECT[closed-recent]=kept
wt_new closed-old; commit_in closed-old c10 push; age_index closed-old; pr closed-old CLOSED "" $(ago 10); EXPECT[closed-old]=removed
wt_new closed-unpushed; commit_in closed-unpushed c11; age_index closed-unpushed; pr closed-unpushed CLOSED "" $(ago 10); EXPECT[closed-unpushed]=kept
wt_new closed-active; commit_in closed-active c12 push; pr closed-active CLOSED "" $(ago 10); EXPECT[closed-active]=kept
# strip cases: all kept (open PR), differ in activity
wt_new strip-idle; commit_in strip-idle s1 push; age_index strip-idle; pr strip-idle OPEN; deps strip-idle; EXPECT[strip-idle]=kept
wt_new strip-oldedit; commit_in strip-oldedit s2 push; pr strip-oldedit OPEN; deps strip-oldedit; echo e >> $DEV/strip-oldedit/f; age_index strip-oldedit
touch -t $(date -v-10d +%Y%m%d%H%M) $DEV/strip-oldedit/f; EXPECT[strip-oldedit]=kept
wt_new strip-newedit; commit_in strip-newedit s3 push; pr strip-newedit OPEN; deps strip-newedit; echo e >> $DEV/strip-newedit/f; age_index strip-newedit; EXPECT[strip-newedit]=kept
wt_new strip-newfile; commit_in strip-newfile s4 push; pr strip-newfile OPEN; deps strip-newfile; age_index strip-newfile; echo e > $DEV/strip-newfile/untracked.txt; EXPECT[strip-newfile]=kept
wt_new strip-busy; commit_in strip-busy s5 push; pr strip-busy OPEN; deps strip-busy; echo e >> $DEV/strip-busy/f; age_index strip-busy; touch -t $(date -v-10d +%Y%m%d%H%M) $DEV/strip-busy/f; EXPECT[strip-busy]=kept
wt_new strip-recent; commit_in strip-recent s6 push; pr strip-recent OPEN; deps strip-recent; EXPECT[strip-recent]=kept
# nested checkouts inside an idle open-PR worktree: none may lose anything
wt_new nest-outer; commit_in nest-outer n1 push; pr nest-outer OPEN; deps nest-outer; EXPECT[nest-outer]=kept
git worktree add -q -b nest-inner $DEV/nest-outer/.claude/worktrees/inner main 2>/dev/null
git worktree lock $DEV/nest-outer/.claude/worktrees/inner
mkdir -p $DEV/nest-outer/.claude/worktrees/inner/node_modules/q; echo q > $DEV/nest-outer/.claude/worktrees/inner/node_modules/q/i
git clone -q $T/origin.git $DEV/nest-outer/vendor-clone 2>/dev/null
mkdir -p $DEV/nest-outer/vendor-clone/node_modules/v; echo v > $DEV/nest-outer/vendor-clone/node_modules/v/i
(cd $DEV/nest-outer/vendor-clone && git add -f node_modules && git_old commit -qm nm)
echo edit >> $DEV/nest-outer/vendor-clone/node_modules/v/i
OLDT $DEV/nest-outer/.claude/worktrees/inner/node_modules $DEV/nest-outer/vendor-clone/node_modules $DEV/nest-outer/vendor-clone $DEV/nest-outer/.claude/worktrees/inner $DEV/nest-outer/.claude/worktrees $DEV/nest-outer/.claude $DEV/nest-outer/vendor-clone/node_modules/v/i
age_index nest-outer; OLDT $DEV/nest-outer
git init -q $T/subrepo; (cd $T/subrepo && mkdir -p node_modules/s && echo s > node_modules/s/i && git add -f node_modules && git_old commit -qm sub)
wt_new sub-outer; (cd $DEV/sub-outer && git submodule add -q $T/subrepo libs/sub 2>/dev/null && git_old commit -qm addsub && git push -q origin sub-outer); pr sub-outer OPEN; deps sub-outer; EXPECT[sub-outer]=kept
echo edit >> $DEV/sub-outer/libs/sub/node_modules/s/i; OLDT $DEV/sub-outer/libs/sub/node_modules/s/i $DEV/sub-outer/libs/sub/node_modules $DEV/sub-outer/libs/sub $DEV/sub-outer/libs; age_index sub-outer
# fresh dependency dir counts as activity; untracked-not-ignored node_modules is not stripped
wt_new strip-freshdir; commit_in strip-freshdir f1 push; age_index strip-freshdir; pr strip-freshdir OPEN; deps strip-freshdir; touch $DEV/strip-freshdir/node_modules; EXPECT[strip-freshdir]=kept
wt_new strip-notignored; (cd $DEV/strip-notignored && echo '!keepme/node_modules/' >> .gitignore && git add -A && git_old commit -qm ni && git push -q origin strip-notignored); pr strip-notignored OPEN; deps strip-notignored
mkdir -p $DEV/strip-notignored/keepme/node_modules; echo k > $DEV/strip-notignored/keepme/node_modules/k; OLDT $DEV/strip-notignored/keepme/node_modules/k $DEV/strip-notignored/keepme/node_modules $DEV/strip-notignored/keepme; age_index strip-notignored; OLDT $DEV/strip-notignored/.gitignore; EXPECT[strip-notignored]=kept
# a path with [ must still read as busy
GIT_COMMITTER_DATE=$OLD git worktree add -q -b brk "$DEV/br[k" main 2>/dev/null
(cd "$DEV/br[k" && echo c > c && git add -A && git_old commit -qm c && git push -q origin brk); echo "OPEN $(git -C "$DEV/br[k" rev-parse HEAD)" > $STUB_PRS/brk
mkdir -p "$DEV/br[k/node_modules/p"; echo e >> "$DEV/br[k/f"; OLDT "$DEV/br[k/node_modules/p" "$DEV/br[k/node_modules" "$DEV/br[k/f" "$DEV/br[k/c"; age_index 'br[k'
(cd "$DEV/br[k" && exec sleep 300) & BUSY_PID2=$!
mkdir -p $DEV/proj/node_modules $DEV/proj/target; echo x > $DEV/proj/target/x
(cd $DEV/strip-busy && exec sleep 300) & BUSY_PID=$!
sleep 1
wt_new nopr-idle; EXPECT[nopr-idle]=removed
wt_new gh-err; touch $STUB_PRS/gh-err.err; EXPECT[gh-err]=kept
git worktree add -q -b nopr-fresh $DEV/nopr-fresh main 2>/dev/null; EXPECT[nopr-fresh]=kept
wt_new nopr-fresh-index; touch $(git -C $DEV/nopr-fresh-index rev-parse --git-path index); EXPECT[nopr-fresh-index]=kept
GIT_COMMITTER_DATE=$OLD git worktree add -q --detach $DEV/detached-idle main 2>/dev/null
touch -t $(date -v-10d +%Y%m%d%H%M) $(git -C $DEV/detached-idle rev-parse --git-path index); EXPECT[detached-idle]=removed
git worktree add -q --detach $DEV/detached-fresh main 2>/dev/null; EXPECT[detached-fresh]=kept
wt_new dirty; commit_in dirty c5 push; pr dirty MERGED; echo y >> $DEV/dirty/f; EXPECT[dirty]=kept
wt_new envlocal; commit_in envlocal c6 push; pr envlocal MERGED; echo s > $DEV/envlocal/.env.local; EXPECT[envlocal]=kept
wt_new locked; commit_in locked c7 push; pr locked MERGED; git worktree lock $DEV/locked; EXPECT[locked]=kept
wt_new unpushed-nopr; commit_in unpushed-nopr c8; EXPECT[unpushed-nopr]=kept
wt_new merged-later; commit_in merged-later c9; pr merged-later MERGED deadbeef; EXPECT[merged-later]=kept
cd /

fails=0
check() { if [[ $2 == $3 ]]; then print "ok   $1"; else print "FAIL $1: expected $3, got $2"; fails=$((fails+1)); fi }

: > $STUB_LOG
out=$(DRY_RUN=1 /bin/zsh $SCRIPT 2>&1); print -- "--- dry-run output"; print -- $out
for n in ${(k)EXPECT}; do
  got=kept; print -- $out | grep -q "^would remove $n " && got=removed
  check "dry-run $n" $got $EXPECT[$n]
  [[ -d $DEV/$n ]] || check "dry-run left $n on disk" gone present
done
print -- $out | grep -q "would remove anonymous volume ${ANON8[1,12]}" ; check "dry-run anon 8d listed" $? 0
print -- $out | grep -q "would remove anonymous volume ${ANON2[1,12]}" ; check "dry-run anon 2d not listed" $? 1
print -- $out | grep -q "named_data" ; check "dry-run named not listed" $? 1
print -- $out | grep -q "anonymous volumes that would be removed: 1"; check "dry-run volume count" $? 0
grep -q "volume rm" $STUB_LOG; check "dry-run no docker volume rm" $? 1
print -- $out | grep -q "^would remove closed-old (.*, PR closed)$"; check "dry-run closed-old logs PR closed" $? 0
for n in strip-idle strip-oldedit; do
  print -- $out | grep -q "^would strip $n: node_modules, target (.*)$"; check "dry-run would strip $n" $? 0
done
for n in strip-newedit strip-newfile strip-busy strip-recent; do
  print -- $out | grep -q "^would strip $n:"; check "dry-run no strip $n" $? 1
done
print -- $out | grep -q "would strip proj"; check "dry-run main checkout not stripped" $? 1
for n in strip-idle strip-oldedit strip-newedit strip-newfile strip-busy strip-recent; do
  [[ -d $DEV/$n/node_modules/pkg && -f $DEV/$n/target/debug/b ]]; check "dry-run left deps of $n" $? 0
done

: > $STUB_LOG
out=$(/bin/zsh $SCRIPT 2>&1); print -- "--- real-run output"; print -- $out
for n in ${(k)EXPECT}; do
  got=kept; [[ -d $DEV/$n ]] || got=removed
  check "real-run $n" $got $EXPECT[$n]
done
print -- $out | grep -q "^removed closed-old (.*, PR closed)$"; check "real closed-old logs PR closed" $? 0
git -C $DEV/proj rev-parse -q --verify refs/heads/closed-old >/dev/null; check "real closed-old branch kept" $? 0
for n in strip-idle strip-oldedit; do
  print -- $out | grep -q "^stripped $n: node_modules, target (.*)$"; check "real stripped $n" $? 0
  [[ ! -e $DEV/$n/node_modules && ! -e $DEV/$n/web/node_modules && ! -e $DEV/$n/target ]]; check "real $n deps gone" $? 0
  [[ -f $DEV/$n/docs/target/keep && -f $DEV/$n/f && -f $DEV/$n/Cargo.toml && -f $DEV/$n/docs/d ]]; check "real $n docs/target and tracked files intact" $? 0
  [[ -z $(git -C $DEV/$n ls-files --deleted) ]]; check "real $n no tracked file deleted" $? 0
done
for n in strip-newedit strip-newfile strip-busy strip-recent strip-freshdir; do
  [[ -d $DEV/$n/node_modules/pkg && -f $DEV/$n/target/debug/b ]]; check "real $n not stripped" $? 0
done
[[ -d "$DEV/br[k/node_modules/p" ]]; check "real busy br[k not stripped" $? 0
[[ ! -e $DEV/nest-outer/node_modules && ! -e $DEV/nest-outer/target ]]; check "real nest-outer own deps stripped" $? 0
[[ -f $DEV/nest-outer/.claude/worktrees/inner/node_modules/q/i ]]; check "real nested locked worktree deps intact" $? 0
[[ -f $DEV/nest-outer/vendor-clone/node_modules/v/i ]] && grep -q edit $DEV/nest-outer/vendor-clone/node_modules/v/i; check "real nested clone deps intact" $? 0
[[ -z $(git -C $DEV/nest-outer/vendor-clone status --porcelain | grep -v '^ M') ]] && [[ -z $(git -C $DEV/nest-outer/vendor-clone ls-files --deleted) ]]; check "real nested clone tracked files intact" $? 0
[[ ! -e $DEV/sub-outer/node_modules && ! -e $DEV/sub-outer/target ]]; check "real sub-outer own deps stripped" $? 0
[[ -f $DEV/sub-outer/libs/sub/node_modules/s/i ]] && grep -q edit $DEV/sub-outer/libs/sub/node_modules/s/i; check "real submodule committed node_modules intact with edit" $? 0
[[ -z $(git -C $DEV/sub-outer/libs/sub ls-files --deleted) ]]; check "real submodule no tracked file deleted" $? 0
[[ ! -e $DEV/strip-notignored/node_modules && -f $DEV/strip-notignored/keepme/node_modules/k ]]; check "real untracked-not-ignored node_modules kept, ignored stripped" $? 0
[[ -d $DEV/proj/node_modules && -f $DEV/proj/target/x ]]; check "real main checkout not stripped" $? 0
grep -q "volume rm $ANON8" $STUB_LOG; check "real anon 8d removed" $? 0
grep -q "volume rm $ANON2" $STUB_LOG; check "real anon 2d kept" $? 1
grep -q "volume rm named" $STUB_LOG; check "real named kept" $? 1

print; (( fails )) && { print "$fails FAILED"; exit 1; } || print "ALL PASSED"
