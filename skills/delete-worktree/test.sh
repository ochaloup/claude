#!/usr/bin/env bash
# Scenario tests for delete.sh on a throwaway repo; exits non-zero on any failed check.
set -u
S="$(cd "$(dirname "$0")" && pwd)/delete.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0

check() {
  local name=$1 want_exit=$2 want_status=$3 dir=$4
  shift 4
  local out code
  out=$(cd "$dir" && bash "$S" "$@" 2>&1)
  code=$?
  if [ "$code" = "$want_exit" ] && grep -q "^$want_status"$'\t' <<<"$out"; then
    echo "ok   $name"
  else
    echo "FAIL $name (exit $code, want $want_exit and $want_status)"
    sed 's/^/     /' <<<"$out"
    fails=$((fails + 1))
  fi
}
assert() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi
}
g() { git -C "$T/repo" -c user.email=t@t -c user.name=t "$@"; }

git init -q --bare "$T/remote.git"
git init -q -b main "$T/repo"
printf 'target/\n.env\n' >"$T/repo/.gitignore"
echo a >"$T/repo/a.txt"
g add .
g commit -qm init
g remote add marinade "$T/remote.git"
g push -q marinade main

W="$T/wt feat"
g branch -q feat
g worktree add -q "$W" feat
echo b >"$W/b.txt"
echo mod >>"$W/a.txt"
mkdir -p "$W/target"
echo x >"$W/target/o"
echo secret >"$W/.env"
check "ignored .env stops the run" 1 FAIL "$T/repo" feat
rm "$W/.env"
echo dirty >>"$T/repo/a.txt"
check "dirty main checkout stops the run" 1 FAIL "$T/repo" feat
g checkout -q a.txt
check "running inside the worktree stops the run" 1 FAIL "$W" feat
check "local-only branch, changes carried by stash" 0 RESTORED "$T/repo" feat
assert "carried changes are in the main checkout" '[ "$(g status --porcelain | tr "\n" " ")" = " M a.txt ?? b.txt " ]'
assert "no stash left behind" '[ -z "$(g stash list)" ]'
assert "worktree folder is gone" '[ ! -e "$W" ]'
g checkout -q -- .
g clean -fdq

g checkout -q main
g branch -q feat2
g push -q marinade feat2
g worktree add -q "$T/wt2" feat2
git clone -q "$T/remote.git" "$T/other"
git -C "$T/other" checkout -q feat2
echo c >"$T/other/c.txt"
git -C "$T/other" add c.txt
git -C "$T/other" -c user.email=t@t -c user.name=t commit -qm c
git -C "$T/other" push -q origin feat2
check "branch behind remote is fast-forwarded" 0 FASTFORWARD "$T/repo" feat2
assert "fast-forward reached the remote commit" '[ "$(g rev-parse feat2)" = "$(g rev-parse marinade/feat2)" ]'

g checkout -q main
g worktree add -q "$T/wt3" -b feat3
g worktree lock "$T/wt3"
check "locked worktree stops the run" 1 FAIL "$T/repo" feat3
g worktree unlock "$T/wt3"
rm -rf "$T/wt3"
check "missing folder is pruned" 0 PRUNED "$T/repo" feat3

check "branch without worktree fails" 1 FAIL "$T/repo" nope

[ "$fails" = 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
