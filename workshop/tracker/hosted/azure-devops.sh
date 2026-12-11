# The Azure DevOps tracker, through the Azure DevOps REST API with curl.
# Sourced by tracker.sh, which sets organization, project and token. The token is the
# base64 of email:pat, which Azure DevOps takes as Basic authentication.
# A ticket number is the work item id. State labels are tags, which Azure DevOps keeps
# in the System.Tags field as one string joined with "; ".

ado() {
  local method=$1 url=$2 type=${3:-}
  if [ -n "$type" ]; then
    curl -sS -f -X "$method" -H "Authorization: Basic $token" -H "Accept: application/json" \
      -H "Content-Type: $type" --data-binary @- "$url"
  else
    curl -sS -f -X "$method" -H "Authorization: Basic $token" -H "Accept: application/json" "$url"
  fi
}

# Prints the work item's tags, one per line.
hosted_read() {
  ado GET "https://dev.azure.com/$organization/_apis/wit/workitems/$1?api-version=7.1" |
    jq -r '.fields["System.Tags"] // "" | split(";")[] | gsub("^ +| +$"; "") | select(. != "")'
}

# Replaces every tag on the work item. Setting System.Tags replaces the whole string.
hosted_write() {
  local id=$1 value
  shift
  for value in "$@"; do
    case "$value" in *';'*) die "an Azure DevOps tag cannot contain a semicolon: $value" ;; esac
  done
  printf '%s\n' "$@" | jq -R . | jq -s -c '[{op: "add", path: "/fields/System.Tags", value: ([.[] | select(. != "")] | join("; "))}]' |
    ado PATCH "https://dev.azure.com/$organization/_apis/wit/workitems/$id?api-version=7.1" application/json-patch+json > /dev/null
}

hosted_comment() {
  jq -n -c --arg text "$2" '{text: $text}' |
    ado POST "https://dev.azure.com/$organization/$project/_apis/wit/workItems/$1/comments?format=markdown&api-version=7.1-preview.4" application/json > /dev/null
}

hosted_url() {
  ado GET "https://dev.azure.com/$organization/_apis/wit/workitems/$1?api-version=7.1" > /dev/null &&
    echo "https://dev.azure.com/$organization/$project/_workitems/edit/$1"
}

# Prints the id of one work item in the project.
hosted_probe() {
  jq -n -c '{query: "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project"}' |
    ado POST "https://dev.azure.com/$organization/$project/_apis/wit/wiql?\$top=1&api-version=7.1" application/json |
    jq -r '.workItems[0].id // empty' | tr -d '\r'
}
