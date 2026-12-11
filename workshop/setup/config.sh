#!/usr/bin/env bash
# Reads workshop/config.yml, the file workshop setup writes (see workshop/setup/README.md).
# The scripts that read the configuration source this file and do not parse it themselves:
#   . workshop/setup/config.sh
#
# ws_config_entries <file> prints one line per entry, its parts separated by tabs:
#   setting <key> <value>     a top-level "key: value" line, such as tracker or remote
#   lane <name> <value>       a line under lanes:, such as "azure: true"
#   field <name>              labels: field, unless it is none
#   map <label> <value>       a line under labels: map:, the state label and its stored value
# It prints nothing when the file does not exist. CR line endings are dropped.
#
# ws_config_setting <file> <key> prints a top-level setting, or nothing.
# ws_config_lane_on <file> <lane> exits 0 when the lane is true, and 1 otherwise.

ws_config_entries() {
  [ -f "$1" ] || return 0
  tr -d '\r' < "$1" | awk '
    /^[a-z-]+: [^[:space:]]/ { key = $0; sub(/:.*/, "", key); print "setting\t" key "\t" substr($0, length(key) + 3) }
    /^[^[:space:]#]/ { section = $0; sub(/:.*/, "", section); in_map = 0; next }
    section == "lanes" && /^  [a-z-]+: / { name = substr($0, 3); sub(/:.*/, "", name); value = substr($0, length(name) + 5); gsub(/[[:space:]]/, "", value); print "lane\t" name "\t" value; next }
    section != "labels" { next }
    /^  field: / { field = substr($0, 10); if (field != "none") print "field\t" field "\t"; next }
    /^  map:$/ { in_map = 1; next }
    /^  [^[:space:]]/ { in_map = 0; next }
    in_map && /^    "[^"]*": "[^"]*"$/ {
      line = substr($0, 6); split(line, parts, "\": \"")
      sub(/"$/, "", parts[2]); print "map\t" parts[1] "\t" parts[2]
    }'
}

ws_config_setting() {
  ws_config_entries "$1" | awk -F '\t' -v key="$2" '$1 == "setting" && $2 == key { print $3; exit }'
}

ws_config_lane_on() {
  ws_config_entries "$1" | awk -F '\t' -v lane="$2" '$1 == "lane" && $2 == lane && $3 == "true" { on = 1 } END { exit !on }'
}
