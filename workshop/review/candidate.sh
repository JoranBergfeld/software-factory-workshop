#!/usr/bin/env bash
# The candidate: the local equivalent of a pull request. A candidate is the branch
# candidate/<ticket number> in the local repository. Its tip is the revision Review
# judges, and its base is where it leaves the target branch. See workshop/review/README.md.
#
#   bash workshop/review/candidate.sh show <ticket number>
#       Prints three lines, "branch: ", "revision: " and "base: ". Exit 1 when the
#       ticket has no candidate.
#   bash workshop/review/candidate.sh create <ticket number> <patch file>
#       Creates candidate/<ticket number> from the target branch with the patch as one
#       commit, without touching the working tree. Exit 1 when the candidate exists.
#
# Exit 2 is a usage error. REVIEW_REPO overrides the repository (the default is the
# one this file is in). REVIEW_TARGET overrides the target branch (the default is main).
# TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../tracker/tracker.sh"
repo="${REVIEW_REPO:-$(git -C "$here" rev-parse --show-toplevel)}"
target="${REVIEW_TARGET:-main}"

usage() {
  echo "usage: candidate.sh show <ticket number> | candidate.sh create <ticket number> <patch file>" >&2
  exit 2
}

command=${1:-}
ticket=${2:-}
case "$ticket" in '' | *[!0-9]*) usage ;; esac
branch="candidate/$ticket"

exists() {
  git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"
}

case "$command" in
  show)
    [ $# -eq 2 ] || usage
    if ! exists; then
      echo "ticket $ticket has no candidate: there is no branch $branch in $repo" >&2
      exit 1
    fi
    git -C "$repo" show-ref --verify --quiet "refs/heads/$target" ||
      { echo "candidate.sh: there is no target branch $target in $repo" >&2; exit 2; }
    echo "branch: $branch"
    echo "revision: $(git -C "$repo" rev-parse "$branch")"
    echo "base: $(git -C "$repo" merge-base "$target" "$branch")"
    ;;
  create)
    [ $# -eq 3 ] && [ -f "$3" ] || usage
    patch=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
    if exists; then
      echo "ticket $ticket already has a candidate: $branch" >&2
      exit 1
    fi
    title=$(bash "$tracker" show "$ticket" | awk 'NR > 1 && /^---$/ { exit } index($0, "title: ") == 1 { print substr($0, 8); exit }') || exit 2
    tree=$(mktemp -d)
    rmdir "$tree"
    git -C "$repo" worktree add -q -b "$branch" "$tree" "$target" || exit 2
    if git -C "$tree" apply "$patch" && git -C "$tree" add -A &&
      git -C "$tree" commit -q -m "Ticket $ticket: $title"; then
      git -C "$repo" worktree remove --force "$tree"
      echo "created $branch at $(git -C "$repo" rev-parse --short "$branch")"
    else
      git -C "$repo" worktree remove --force "$tree"
      git -C "$repo" branch -q -D "$branch"
      echo "candidate.sh: the patch $3 does not apply to $target" >&2
      exit 2
    fi
    ;;
  *) usage ;;
esac
