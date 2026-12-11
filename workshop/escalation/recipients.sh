#!/usr/bin/env bash
# Prints the escalation recipients from codeowners.md at the repository root,
# as one comma-separated line. See workshop/escalation/README.md.
#
#   bash workshop/escalation/recipients.sh
#
# Exit 0 with the addresses. Exit 1 when the file lists no address.
# CODEOWNERS_FILE overrides the file.

set -u
here=$(cd "$(dirname "$0")" && pwd)
owners="${CODEOWNERS_FILE:-$here/../../codeowners.md}"

[ -f "$owners" ] || { echo "recipients.sh: no file at $owners" >&2; exit 1; }

# An address is a list item: "- name@example.com".
addresses=$(tr -d '\r' < "$owners" |
  sed -n -E 's/^[-*][[:space:]]+<?([^[:space:]<>@]+@[^[:space:]<>@]+\.[^[:space:]<>]+)>?[[:space:]]*$/\1/p' |
  paste -s -d ',' -)

[ -n "$addresses" ] || { echo "recipients.sh: $owners lists no address" >&2; exit 1; }
echo "$addresses"
