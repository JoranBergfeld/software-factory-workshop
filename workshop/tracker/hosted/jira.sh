# The Jira Cloud tracker, through the Jira REST API with curl.
# Sourced by tracker.sh, which sets site, project and token. The token is the base64 of
# email:api-token, which Jira takes as Basic authentication.
# A ticket number is the number in the issue key: ticket 12 in project ESHOP is ESHOP-12.
# State labels are issue labels. A Jira label cannot contain a space.

jira() {
  local method=$1 url=$2 type=${3:-}
  if [ -n "$type" ]; then
    curl -sS -f -X "$method" -H "Authorization: Basic $token" -H "Accept: application/json" \
      -H "Content-Type: $type" --data-binary @- "$url"
  else
    curl -sS -f -X "$method" -H "Authorization: Basic $token" -H "Accept: application/json" "$url"
  fi
}

# Prints the issue's labels, one per line.
hosted_read() {
  jira GET "https://$site/rest/api/3/issue/$project-$1?fields=labels" | jq -r '.fields.labels[]'
}

# Replaces every label on the issue.
hosted_write() {
  local number=$1 value
  shift
  for value in "$@"; do
    case "$value" in *' '*) die "a Jira label cannot contain a space: $value" ;; esac
  done
  printf '%s\n' "$@" | jq -R . | jq -s -c '{fields: {labels: [.[] | select(. != "")]}}' |
    jira PUT "https://$site/rest/api/3/issue/$project-$number" application/json > /dev/null
}

# Version 2 of the API takes a comment as plain text. Version 3 needs Atlassian Document Format.
hosted_comment() {
  jq -n -c --arg body "$2" '{body: $body}' |
    jira POST "https://$site/rest/api/2/issue/$project-$1/comment" application/json > /dev/null
}

hosted_url() {
  jira GET "https://$site/rest/api/3/issue/$project-$1?fields=labels" > /dev/null &&
    echo "https://$site/browse/$project-$1"
}

# Prints the key of one issue in the project.
hosted_probe() {
  jira GET "https://$site/rest/api/3/search/jql?jql=project%3D$project&maxResults=1&fields=summary" |
    jq -r '.issues[0].key // empty' | tr -d '\r'
}
