# The GitHub Issues tracker, through the gh CLI and GitHub's REST API.
# Sourced by tracker.sh, which sets repository and token. gh reads the token from GH_TOKEN.
# A ticket number is the issue number. State labels are issue labels.

gh_api() {
  GH_TOKEN=$token gh api "$@"
}

# Prints the issue's labels, one per line.
hosted_read() {
  gh_api "repos/$repository/issues/$1" | jq -r '.labels[].name'
}

# Replaces every label on the issue. GitHub creates a label the repository does not have yet.
hosted_write() {
  local number=$1
  shift
  printf '%s\n' "$@" | jq -R . | jq -s -c '{labels: [.[] | select(. != "")]}' |
    gh_api --method PUT --input - "repos/$repository/issues/$number/labels" > /dev/null
}

hosted_comment() {
  jq -n -c --arg body "$2" '{body: $body}' |
    gh_api --method POST --input - "repos/$repository/issues/$1/comments" > /dev/null
}

hosted_url() {
  gh_api "repos/$repository/issues/$1" | jq -r '.html_url' | tr -d '\r'
}

# Prints the number of one issue in the repository.
hosted_probe() {
  gh_api "repos/$repository/issues?state=all&per_page=1" | jq -r '.[0].number // empty' | tr -d '\r'
}
