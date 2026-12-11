#!/usr/bin/env bash
# The build-ready check. See workshop/specification/spec-writing/README.md.
#
#   bash workshop/specification/spec-writing/checks/build-ready.sh <ticket number>
#
# Reads the spec in a ticket of the Markdown tracker: the "## Spec" section, written
# from workshop/specification/spec-writing/spec-template.md. Passes when every section
# of the template is filled, the Ticket section links to the ticket as #<number>, and
# there is at least one acceptance criterion.
#
# Exit 0 when the spec passes, 1 when it fails, with one line per problem, and 2 on a
# usage error. The check reads the ticket and changes nothing: no label, no comment.
# It cannot tell whether a criterion is verifiable. That is the critique's job.
#
# TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
sections=("Ticket" "Outcome" "Boundaries" "Acceptance criteria")

[ $# -eq 1 ] || { echo "usage: build-ready.sh <ticket number>" >&2; exit 2; }
ticket=$1
path=$(bash "$tracker" path "$ticket") || exit 2

# Prints the "## Spec" section of the ticket without HTML comments, which is where the
# template keeps its guidance. Prints nothing when the ticket has no spec.
spec=$(tr -d '\r' < "$path" | awk '
  /^## / { inside = ($0 == "## Spec"); next }
  inside' | sed -e ':a' -e '/<!--/ { /-->/! { N; ba; }; s/<!--.*-->//g; }')

# Prints the body of one "### " section of the spec. Exit 1 when there is no such heading.
section() {
  printf '%s\n' "$spec" | awk -v name="### $1" '
    /^### / { inside = ($0 == name); if (inside) found = 1; next }
    inside { print }
    END { exit !found }'
}

# A filled section has a line of text. An empty checkbox, "- [ ]", is not text.
filled() {
  grep -v -E '^[[:space:]]*([-*][[:space:]]*(\[[ xX]?\])?)?[[:space:]]*$' > /dev/null
}

problems=()
if ! tr -d '\r' < "$path" | grep -q -x '## Spec'; then
  problems+=("the ticket has no spec: there is no \"## Spec\" section")
else
  for name in "${sections[@]}"; do
    if ! body=$(section "$name"); then
      problems+=("the spec has no $name section")
    elif ! printf '%s\n' "$body" | filled; then
      problems+=("the $name section is not filled")
    fi
  done
  # The Ticket section links to this ticket: #<number>, a GitHub issue URL that ends in
  # /issues/<number>, or a path to the ticket's file in the Markdown tracker.
  if section Ticket | filled && ! section Ticket | grep -q -E \
    "(^|[^[:alnum:]&/])#$ticket([^0-9]|\$)|/issues/$ticket([^0-9]|\$)|tickets/$ticket-"; then
    problems+=("the spec does not link to its ticket, #$ticket")
  fi
  # An acceptance criterion is a list item with text, with or without a checkbox.
  if ! section "Acceptance criteria" | sed -E 's/^([[:space:]]*([-*]|[0-9]+\.)[[:space:]]+)\[[ xX]?\]/\1/' |
    grep -q -E '^[[:space:]]*([-*]|[0-9]+\.)[[:space:]]+[^[:space:]]'; then
    problems+=("the spec has no acceptance criterion")
  fi
fi

if [ ${#problems[@]} -gt 0 ]; then
  echo "ticket $ticket: build-ready check failed"
  printf -- '- %s\n' "${problems[@]}"
  exit 1
fi
echo "ticket $ticket: build-ready check passed"
