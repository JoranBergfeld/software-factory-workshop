# Find a handoff

Open the text files in the ZIP's tickets folder. The [local rehearsal](../MAINTAINERS.md#generate-the-exercise) stores the original Markdown in `.factory/tickets/`. Read the labels at the top and the dated comments below the request.

```bash
TRACKER_DIR="$PWD/.factory/tickets" bash workshop/tracker/tracker.sh list
```

After recovery look for the accepted feature, the incident marked `follow-up-filed` and the prevention ticket on `needs-triage`. For hosted trackers see [setup](../setup/README.md).
