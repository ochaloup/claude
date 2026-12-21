#!/usr/bin/env bash
# Usage: delete.sh [--drop-ignored] <branch>
set -uo pipefail

drop_ignored=0
branch=""
for a in "$@"; do
  case "$a" in
    --drop-ignored) drop_ignored=1 ;;
    -*) echo -e "FAIL\targs\tunknown flag $a"; exit 2 ;;
    *) branch="$a" ;;
  esac
done
[ -n "$branch" ] || { echo -e "FAIL\targs\tusage: delete.sh [--drop-ignored] <branch>"; exit 2; }

caller_pwd=$(pwd -P)
git rev-parse --git-dir >/dev/null 2>&1 || { echo -e "FAIL\trepo\tnot inside a git repository"; exit 1; }

porcelain=$(git worktree list --porcelain)
main=$(awk '/^worktree /{print substr($0,10); exit}' <<<"$porcelain")
IFS=$'\t' read -r wt locked prunable < <(awk -v OFS='\t' -v ref="refs/heads/$branch" '
  /^worktree /{p=substr($0,10); l=0; r=0; b=""}
  /^branch /{b=substr($0,8)}
  /^locked/{l=1}
  /^prunable/{r=1}
  /^$/{if(b==ref){print p, l, r; found=1; exit}}
  END{if(!found && b==ref) print p, l, r}' <<<"$porcelain"$'\n')

if [ -z "${wt:-}" ]; then
  cur=$(git -C "$main" branch --show-current)
  if [ "$cur" = "$branch" ]; then
    echo -e "DONE\t$branch\talready checked out in $main, no worktree holds it"; exit 0
  fi
  echo -e "FAIL\t$branch\tno worktree holds this branch"; exit 1
fi
[ "$wt" = "$main" ] && { echo -e "FAIL\t$wt\tthis is the main worktree"; exit 1; }
[ "$locked" = 1 ] && { echo -e "FAIL\t$wt\tworktree is locked (git worktree unlock first)"; exit 1; }

cd "$main" || exit 1
stashed=""

if [ "$prunable" = 1 ]; then
  git worktree prune
  echo -e "PRUNED\t$wt\tfolder was already gone"
else
  case "$caller_pwd/" in "$wt"/*) echo -e "FAIL\t$wt\tcurrent folder is inside the worktree; run from $main"; exit 1 ;; esac

  users=""
  for d in /proc/[0-9]*; do
    c=$(readlink "$d/cwd" 2>/dev/null) || continue
    case "$c/" in "$wt"/*) users+="${d#/proc/}:$(tr '\0' ' ' <"$d/cmdline" 2>/dev/null | cut -c1-80); " ;; esac
  done
  [ -n "$users" ] && { echo -e "FAIL\t$wt\tprocesses still work in it: $users"; exit 1; }

  for op in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG; do
    p=$(git -C "$wt" rev-parse --git-path "$op")
    case "$p" in /*) ;; *) p="$wt/$p" ;; esac
    [ -e "$p" ] && { echo -e "FAIL\t$wt\t$op in progress; finish or abort it first"; exit 1; }
  done

  [ -n "$(git -C "$main" status --porcelain)" ] && { echo -e "FAIL\t$main\tmain checkout has uncommitted changes"; exit 1; }

  if [ "$drop_ignored" = 0 ]; then
    keep=""
    while IFS= read -r f; do
      [ -z "$f" ] && continue
      base=$(basename "${f%/}")
      case "$base" in
        target|node_modules|dist|build|out|.venv|venv|__pycache__|.pytest_cache|.mypy_cache|.ruff_cache|coverage|.next|.turbo|.cache|.direnv|.DS_Store|*.pyc|*.log) ;;
        *) keep+="$f " ;;
      esac
    done < <(git -C "$wt" ls-files --others --ignored --exclude-standard --directory)
    [ -n "$keep" ] && { echo -e "FAIL\t$wt\tignored files that removal would delete: $keep"; exit 1; }
  fi
fi

remote_ref=""
for r in marinade origin; do
  git remote get-url "$r" >/dev/null 2>&1 || continue
  git fetch --quiet "$r" 2>/dev/null || echo -e "WARN\t$r\tfetch failed; remote state may be stale"
done
up=$(git rev-parse --abbrev-ref --symbolic-full-name "$branch@{u}" 2>/dev/null || true)
case "$up" in marinade/*|origin/*) remote_ref="$up" ;; esac
if [ -z "$remote_ref" ]; then
  for r in marinade origin; do
    git rev-parse --verify --quiet "refs/remotes/$r/$branch" >/dev/null && { remote_ref="$r/$branch"; break; }
  done
fi
ahead=0; behind=0
if [ -z "$remote_ref" ]; then
  echo -e "REMOTE\t$branch\tno marinade or origin copy; branch is local only"
else
  read -r ahead behind < <(git rev-list --left-right --count "$branch...$remote_ref")
  if [ "$ahead" = 0 ] && [ "$behind" = 0 ]; then
    echo -e "REMOTE\t$remote_ref\tin sync"
  elif [ "$ahead" != 0 ] && [ "$behind" != 0 ]; then
    echo -e "REMOTE\t$remote_ref\tdiverged: $ahead local-only, $behind remote-only commits; left as is"
  elif [ "$ahead" != 0 ]; then
    echo -e "REMOTE\t$remote_ref\t$ahead unpushed commits"
  else
    echo -e "REMOTE\t$remote_ref\t$behind commits behind; will fast-forward"
  fi
fi

if [ "$prunable" != 1 ]; then
  if [ -n "$(git -C "$wt" status --porcelain)" ]; then
    git -C "$wt" stash push --quiet --include-untracked -m "delete-worktree $branch" || { echo -e "FAIL\t$wt\tstash failed"; exit 1; }
    stashed=$(git rev-parse stash@{0})
    echo -e "STASHED\t$wt\t$(git stash show --include-untracked --name-only "$stashed" | wc -l) files, $stashed"
  fi
  if ! git worktree remove "$wt"; then
    [ -n "$stashed" ] && git -C "$wt" stash pop --quiet
    echo -e "FAIL\t$wt\tgit worktree remove failed; worktree left as it was"; exit 1
  fi
  echo -e "REMOVED\t$wt\t"
fi

git checkout --quiet "$branch" || { echo -e "FAIL\t$branch\tcheckout failed${stashed:+; changes kept in stash $stashed}"; exit 1; }
echo -e "SWITCHED\t$main\t$branch"

if [ -n "$remote_ref" ] && [ "$ahead" = 0 ] && [ "$behind" != 0 ]; then
  git merge --quiet --ff-only "$remote_ref" && echo -e "FASTFORWARD\t$branch\t$behind commits from $remote_ref"
fi

if [ -n "$stashed" ]; then
  idx=$(git stash list --format='%gd %H' | awk -v h="$stashed" '$2==h{print $1}')
  if git stash pop --quiet "$idx"; then
    echo -e "RESTORED\t$main\tworktree changes applied, stash dropped"
  else
    echo -e "CONFLICT\t$main\tstash $idx did not apply cleanly; resolve, then git stash drop $idx"
    exit 1
  fi
fi
echo -e "DONE\t$branch\t"
