# Find a handoff

The local tracker stores one Markdown file per ticket. The rehearsal keeps them under `.factory/tickets/`. Read the labels at the top and the dated comments below the request.

```bash
TRACKER_DIR="$PWD/.factory/tickets" bash workshop/tracker/tracker.sh list
```

After recovery look for the accepted feature, the incident marked `follow-up-filed` and the prevention ticket on `needs-triage`. For hosted trackers see [setup](../setup/README.md).
