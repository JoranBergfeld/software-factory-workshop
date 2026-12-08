"""GitHub side effects for the intake lane.

``gate.py`` decides. This module writes labels, comments, the wayfinder
issues, and the calibration ledger. It does not edit the graduation policy.
"""

from __future__ import annotations

import json
import urllib.error
import urllib.request
from datetime import datetime, timezone

import gate

DECISION_TICKETS = (
    (
        "Scope",
        "What is in scope for this change, and what is explicitly out?",
    ),
    (
        "Approach",
        "What approach will we take, and which alternatives are we rejecting?",
    ),
    (
        "Rollout",
        "How will this ship, and how do we reverse it if it goes badly?",
    ),
)


def ensure_labels(github, labels: list[dict] | None = None) -> None:
    for label in labels or gate.load_labels():
        github.ensure_label(label["name"], label["color"], label["description"])


def apply_label_plan(github, number: int, plan: dict) -> None:
    for name in plan.get("remove") or []:
        github.remove_label(number, name)
    github.add_labels(number, list(plan.get("add") or []))


def upsert_decision_comment(github, number: int, body: str) -> None:
    existing = _find_comment(github, number, gate.DECISION_MARKER)
    if existing is None:
        github.add_comment(number, body)
        return
    github.update_comment(existing["id"], body)


def classify_issue(
    github,
    config: dict,
    *,
    step: str,
    number: int,
    sender: str,
    title: str,
    body: str,
    requested_by: str,
    run_url: str,
    env: dict,
    response_text: str | None = None,
    complete=None,
) -> str:
    """Classify one issue. Returns the gate name, or ``skipped``."""
    if sender in config["agent_logins"]:
        print(f"skip: issue #{number} was opened by agent identity {sender}")
        return "skipped"
    if gate.skipped_title(title, config["skip_title_prefixes"]):
        print(f"skip: issue #{number} title is reserved for intake bookkeeping")
        return "skipped"

    # The human queue label is applied before the model call so a failed API
    # request still leaves the issue visible. Later steps remove it only when
    # the gate says the classification is final. Step 0 uses the baseline
    # workflow instead, so the two writers are not racing.
    ensure_labels(github)
    github.add_labels(number, ["needs-triage"])

    policy = None
    evaluation = None
    if step == "3":
        # Fail closed before calling the model if a human broke the policy file.
        policy = gate.load_policy()
        evaluation = gate.evaluate(policy, _ledger_outcomes(github, config))

    if response_text is not None:
        raw = response_text
        model_name = (env.get("COPILOT_MODEL") or env.get("LLM_MODEL") or "copilot").strip() or "copilot"
        provider = "copilot"
    else:
        system = gate.SYSTEM_PROMPT
        user, _truncated = gate.user_prompt(title, body)
        caller = complete or call_model
        raw, model_name = caller(env, config, system, user)
        provider = (env.get("LLM_PROVIDER") or "openai").strip().lower() or "openai"

    _user, truncated = gate.user_prompt(title, body)
    try:
        classification = gate.parse_classification(raw)
        error = None
    except gate.ModelOutputError as exc:
        classification = None
        error = str(exc)

    if classification is not None:
        classification = gate.apply_keyword_gate(
            classification,
            f"{title}\n{body}",
            config["cross_cutting_keywords"],
        )

    plan = gate.plan_route(
        step=step,
        classification=classification,
        error=error,
        evaluation=evaluation,
    )
    apply_label_plan(github, number, plan)
    payload = _decision_payload(
        config=config,
        step=step,
        number=number,
        requested_by=requested_by,
        run_url=run_url,
        model_name=model_name,
        provider=provider,
        classification=classification,
        error=error,
        plan=plan,
        body_truncated=truncated,
    )
    upsert_decision_comment(github, number, gate.render_decision_comment(payload))
    if plan["open_wayfinder"] and classification is not None:
        open_wayfinder(
            github,
            config,
            parent_number=number,
            parent_title=title,
            requested_by=requested_by,
            run_url=run_url,
            model_name=model_name,
        )
    print(f"issue #{number} gate={plan['name']} step={step}")
    return plan["name"]


def on_human_label(
    github,
    config: dict,
    *,
    step: str,
    number: int,
    sender: str,
    event_label: str,
    run_url: str,
) -> str:
    """Log a human decision, and route when they add ``confirm``."""
    if sender in config["agent_logins"]:
        print(f"skip: label event from agent identity {sender}")
        return "skipped"
    ensure_labels(github)
    if step not in {"1", "2", "3", "1-copilot"}:
        print(f"skip: INTAKE_STEP {step!r} does not record outcomes")
        return "skipped"

    issue = github.get_issue(number)
    if gate.skipped_title(issue["title"], config["skip_title_prefixes"]):
        return "skipped"
    decision = _latest_decision(github, number)
    if decision is None or decision.get("gate") == "rejected":
        print(f"issue #{number} has no accepted intake decision to compare")
        return "skipped"

    labels = set(issue["labels"])
    if event_label.startswith("type:"):
        for name in gate.type_labels():
            if name != event_label and name in labels:
                github.remove_label(number, name)
                labels.discard(name)
    if event_label.startswith("size:"):
        for name in gate.size_labels():
            if name != event_label and name in labels:
                github.remove_label(number, name)
                labels.discard(name)

    kind = gate.single_label_value(labels, "type:", event_label)
    size = gate.single_label_value(labels, "size:", event_label)
    bad = event_label == "outcome:bad" or "outcome:bad" in labels
    step_name = "1" if step in {"1", "1-copilot"} else step

    # A size or cross-cutting override must take agent-ready back immediately,
    # including when step 3 had applied it without a confirmation.
    if step_name in {"2", "3"} and (
        (event_label.startswith("size:") and event_label != "size:small")
        or event_label == "cross-cutting"
        or "cross-cutting" in labels
        or size == "large"
    ):
        github.remove_label(number, "agent-ready")

    should_log = False
    if step_name == "1" and kind in gate.TYPES and size in gate.SIZES:
        should_log = True
    if step_name in {"2", "3"} and (event_label == "confirm" or bad or event_label.startswith(("type:", "size:"))):
        if kind in gate.TYPES and size in gate.SIZES or bad:
            should_log = True
    if should_log:
        _record_outcome(
            github,
            config,
            number=number,
            actor=sender,
            run_url=run_url,
            step=step_name,
            decision=decision,
            kind=kind,
            size=size,
            bad=bad,
        )

    if step_name in {"2", "3"} and event_label == "confirm":
        cross = "cross-cutting" in labels
        plan = gate.plan_confirmation(kind=kind, size=size, cross_cutting=cross)
        apply_label_plan(github, number, plan)
        github.add_comment(
            number,
            "### Intake confirmation\n\n"
            f"{plan['instructions']}\n\n"
            f"Requested-By: {gate.mention(sender)}\n",
        )
        if plan["open_wayfinder"]:
            open_wayfinder(
                github,
                config,
                parent_number=number,
                parent_title=issue["title"],
                requested_by=sender,
                run_url=run_url,
                model_name=str(decision.get("model") or ""),
            )
        return "confirmed" if plan["ok"] else "confirm-incomplete"
    return "logged" if should_log else "ignored"


def open_wayfinder(
    github,
    config: dict,
    *,
    parent_number: int,
    parent_title: str,
    requested_by: str,
    run_url: str,
    model_name: str,
) -> int | None:
    existing = existing_wayfinder(github, parent_number)
    if existing is not None:
        print(f"wayfinder for #{parent_number} already exists at #{existing}")
        return existing

    title = gate.one_line(parent_title, 70)
    map_number = github.create_issue(
        title=f"Decision map for #{parent_number}: {title}",
        body=(
            f"Planning pass for #{parent_number}.\n\n"
            "The child tickets are a fixed list. The model does not write them. "
            "A human owns each decision. The checklist is the first comment on this issue.\n\n"
            f"Requested-By: {gate.mention(requested_by)}\n"
            f"Agent: `{config['agent_name']}`\n"
            f"Model: `{model_name}`\n"
            f"Prompt version: `{config['prompt_version']}`\n"
            f"Run: {run_url}\n"
        ),
        labels=["decision-map", "wayfinder"],
    )
    children = []
    for name, question in DECISION_TICKETS:
        child_number = github.create_issue(
            title=f"Decision: {name} for #{parent_number}",
            body=(
                f"Parent issue: #{parent_number}\n"
                f"Decision map: #{map_number}\n\n"
                f"{question}\n\n"
                "A human writes the decision. The intake agent opened this ticket "
                "because the accepted route was large or cross-cutting.\n\n"
                f"Requested-By: {gate.mention(requested_by)}\n"
                f"Agent: `{config['agent_name']}`\n"
                f"Model: `{model_name}`\n"
                f"Prompt version: `{config['prompt_version']}`\n"
                f"Run: {run_url}\n"
            ),
            labels=["decision"],
        )
        children.append((name, child_number, question))

    checklist = "\n".join(f"- [ ] #{child} — {name}: {question}" for name, child, question in children)
    # The map was created first so children can point at it. The body is updated
    # by a comment on the map rather than a second issue-edit permission we do
    # not need: the checklist lives on the map as a comment.
    github.add_comment(
        map_number,
        "### Decision tickets\n\n"
        f"{checklist}\n\n"
        f"Requested-By: {gate.mention(requested_by)}\n",
    )
    github.add_comment(
        parent_number,
        "### Wayfinder\n\n"
        f"Decision map: #{map_number}\n\n"
        "Child decision tickets:\n"
        f"{checklist}\n\n"
        f"{gate.WAYFINDER_MARKER} {map_number} -->\n\n"
        f"Requested-By: {gate.mention(requested_by)}\n"
        f"Agent: `{config['agent_name']}`\n"
        f"Run: {run_url}\n",
    )
    print(f"opened wayfinder #{map_number} for #{parent_number}")
    return map_number


def existing_wayfinder(github, parent_number: int) -> int | None:
    for comment in github.comments(parent_number):
        body = comment["body"]
        marker = body.find(gate.WAYFINDER_MARKER)
        if marker < 0:
            continue
        rest = body[marker + len(gate.WAYFINDER_MARKER) :].strip()
        token = rest.split()[0] if rest else ""
        if token.isdigit():
            return int(token)
    prefix = f"Decision map for #{parent_number}:"
    for issue in github.list_issues(state="all", labels=["decision-map"], limit=100):
        if issue["title"].startswith(prefix):
            return issue["number"]
    return None


def baseline_on_open(github, config: dict, *, number: int, sender: str) -> str:
    if sender in config["agent_logins"]:
        print(f"skip: baseline ignores issues opened by {sender}")
        return "skipped"
    issue = github.get_issue(number)
    if gate.skipped_title(issue["title"], config["skip_title_prefixes"]):
        return "skipped"
    ensure_labels(github)
    github.add_labels(number, ["needs-triage"])
    print(f"issue #{number} labeled needs-triage")
    return "queued"


def baseline_report(github, config: dict, *, now: datetime | None = None, timeline_limit: int = 20) -> str:
    ensure_labels(github)
    moment = now or gate.utc_now()
    queue = [
        issue
        for issue in github.list_issues(state="open", labels=["needs-triage"], limit=100)
        if not gate.skipped_title(issue["title"], config["skip_title_prefixes"])
    ]
    ages = []
    missing_type = 0
    missing_size = 0
    for issue in queue:
        age = gate.age_days(issue["created_at"], moment)
        if age is not None:
            ages.append(age)
        labels = set(issue["labels"])
        if gate.single_label_value(labels, "type:") not in gate.TYPES:
            missing_type += 1
        if gate.single_label_value(labels, "size:") not in gate.SIZES:
            missing_size += 1
    completed = []
    for issue in github.list_issues(state="all", limit=100):
        if gate.skipped_title(issue["title"], config["skip_title_prefixes"]):
            continue
        labels = set(issue["labels"])
        if "needs-triage" in labels:
            continue
        if gate.single_label_value(labels, "type:") not in gate.TYPES:
            continue
        completed.append(issue)
    completed.sort(key=lambda item: item.get("updated_at") or "", reverse=True)
    durations = []
    for issue in completed[:timeline_limit]:
        events = github.timeline(issue["number"])
        stamped = gate.first_type_label_time(events)
        if not stamped:
            continue
        hours = gate.hours_between(issue["created_at"], stamped)
        if hours is not None:
            durations.append(hours)

    def summarize(values: list[float]) -> tuple[str, str]:
        if not values:
            return "n/a", "n/a"
        ordered = sorted(values)
        mid = ordered[len(ordered) // 2]
        return f"{ordered[-1]:.1f}", f"{mid:.1f}"

    oldest, median_age = summarize(ages)
    _longest, median_hours = summarize(durations)
    lines = [
        "## Intake baseline",
        "",
        "Humans still classify and size. This report is the queue, not a model score.",
        "",
        f"Open `needs-triage`: {len(queue)}",
        f"Oldest waiting (days): {oldest}",
        f"Median waiting (days): {median_age}",
        f"Waiting without a type label: {missing_type}",
        f"Waiting without a size label: {missing_size}",
        f"Median hours from open to first `type:*` label (up to {timeline_limit} recent triaged issues): {median_hours}",
        "",
        "Time-to-triage above is measured from issue creation to the first type label on the timeline.",
        "Label accuracy is not available until steps 1–2 record suggestion versus human decision.",
    ]
    return "\n".join(lines) + "\n"


def stale_reminders(github, config: dict, *, now: datetime | None = None) -> int:
    ensure_labels(github)
    moment = now or gate.utc_now()
    sent = 0
    for issue in github.list_issues(state="open", labels=["needs-triage"], limit=100):
        if gate.skipped_title(issue["title"], config["skip_title_prefixes"]):
            continue
        comments = [comment["body"] for comment in github.comments(issue["number"])]
        if not gate.needs_reminder(
            created_at=issue["created_at"],
            comments=comments,
            now=moment,
            stale_days=config["stale_days"],
            gap_days=config["reminder_gap_days"],
        ):
            continue
        age = gate.age_days(issue["created_at"], moment) or 0
        stamp = moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        github.add_comment(
            issue["number"],
            "### Triage reminder\n\n"
            f"This issue has been in `needs-triage` for about {age:.0f} days "
            f"(opened {issue['created_at']}).\n\n"
            "Triage is still a human step. Add one `type:*` label and one `size:*` label, "
            "then remove `needs-triage`.\n\n"
            f"{gate.STALE_MARKER} {stamp} -->\n\n"
            "Requested-By: `intake-baseline`\n"
            f"Agent: `{config['agent_name']}`\n",
        )
        sent += 1
    print(f"stale reminders sent: {sent}")
    return sent


def calibration_report(github, config: dict) -> str:
    policy = gate.load_policy()
    outcomes = _ledger_outcomes(github, config)
    source = "no calibration ledger yet"
    ledger = find_ledger(github, config)
    if ledger is not None:
        source = f"ledger issue #{ledger} (latest outcome per issue)"
    results = gate.evaluate(policy, outcomes)
    return gate.format_report(policy, results, source=source)


def call_model(env: dict, config: dict, system: str, user: str) -> tuple[str, str]:
    url, headers, body = gate.build_model_request(env, config, system, user)
    provider = (env.get("LLM_PROVIDER") or "openai").strip().lower() or "openai"
    model_name = body.get("model") or (env.get("LLM_MODEL") or "").strip() or provider
    data = json.dumps(body).encode("utf-8")
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")
    secret = env.get("LLM_API_KEY") or ""
    try:
        with urllib.request.urlopen(request, timeout=45) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = gate.redact(exc.read().decode("utf-8", errors="replace")[:500], secret)
        raise gate.ModelCallError(f"model API returned {exc.code}: {detail}") from exc
    except urllib.error.URLError as exc:
        raise gate.ModelCallError(f"model API request failed: {exc.reason}") from exc
    text = gate.extract_model_text(provider, payload)
    return text, str(model_name)


def _decision_payload(
    *,
    config,
    step,
    number,
    requested_by,
    run_url,
    model_name,
    provider,
    classification,
    error,
    plan,
    body_truncated,
) -> dict:
    payload = {
        "record": "decision",
        "agent": config["agent_name"],
        "model": model_name,
        "provider": provider,
        "prompt_version": config["prompt_version"],
        "prompt_sha256_12": gate.prompt_fingerprint(),
        "run_url": run_url,
        "requested_by": requested_by,
        "issue": number,
        "step": step,
        "gate": plan["name"],
        "autonomous": bool(plan.get("autonomous")),
        "body_truncated": body_truncated,
        "instructions": plan["instructions"],
    }
    if error or classification is None:
        payload["error"] = error or "model output was empty"
        return payload
    payload.update(
        {
            "type": classification["type"],
            "size": classification["size"],
            "cross_cutting": bool(classification["cross_cutting"]),
            "keyword_hit": classification.get("keyword_hit"),
            "rationale": classification["rationale"],
        }
    )
    return payload


def _record_outcome(
    github,
    config,
    *,
    number: int,
    actor: str,
    run_url: str,
    step: str,
    decision: dict,
    kind: str | None,
    size: str | None,
    bad: bool,
) -> None:
    suggested_type = decision.get("type")
    suggested_size = decision.get("size")
    payload = {
        "record": "outcome",
        "issue": number,
        "category": suggested_type if suggested_type in gate.TYPES else "bug",
        "type_suggested": suggested_type,
        "size_suggested": suggested_size,
        "type_final": kind,
        "size_final": size,
        "type_match": kind == suggested_type if kind in gate.TYPES else False,
        "size_match": size == suggested_size if size in gate.SIZES else False,
        "bad_outcome": bool(bad),
        "actor": actor,
        "step": step,
        "run_url": run_url,
        "logged_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    if suggested_type not in gate.TYPES:
        # A decision comment without a type cannot be scored. Don't invent a category.
        print(f"issue #{number} decision has no allow-listed type; outcome not recorded")
        return
    previous = _latest_outcome_for_issue(_ledger_outcomes(github, config), number)
    if previous and _same_vote(previous, payload):
        print(f"issue #{number} outcome unchanged; ledger not updated")
        return
    body = gate.render_outcome_comment(payload)
    github.add_comment(number, body)
    ledger = find_or_create_ledger(github, config)
    github.add_comment(ledger, body)
    mismatched = payload["type_match"] is False or payload["size_match"] is False or payload["bad_outcome"]
    if mismatched:
        github.add_labels(number, ["override"])
    elif kind in gate.TYPES and size in gate.SIZES:
        github.remove_label(number, "override")
    print(f"recorded outcome for #{number} type_match={payload['type_match']} size_match={payload['size_match']}")


def _same_vote(previous: dict, payload: dict) -> bool:
    keys = ("issue", "category", "type_final", "size_final", "type_match", "size_match", "bad_outcome")
    return all(previous.get(key) == payload.get(key) for key in keys)


def _latest_outcome_for_issue(outcomes: list[dict], number: int) -> dict | None:
    rows = [row for row in gate.latest_outcomes(outcomes) if row.get("issue") == number]
    return rows[0] if rows else None


def find_ledger(github, config: dict) -> int | None:
    matches = github.list_issues(state="all", labels=["calibration-ledger"], limit=20)
    titled = [issue for issue in matches if issue["title"] == config["ledger_title"]]
    pool = titled or matches
    if not pool:
        return None
    return sorted(issue["number"] for issue in pool)[0]


def find_or_create_ledger(github, config: dict) -> int:
    existing = find_ledger(github, config)
    if existing is not None:
        return existing
    ensure_labels(github)
    return github.create_issue(
        title=config["ledger_title"],
        body=(
            "Append-only log of intake outcomes. Each comment is one human decision "
            "compared with the agent's classification.\n\n"
            "Calibration reads the latest comment per issue. Do not delete comments. "
            "Closing this issue makes the next log entry reopen the search and create "
            "a replacement, which splits the history.\n\n"
            "The intake agent writes comments here and does not edit "
            "`graduation-policy.json`.\n"
        ),
        labels=["calibration-ledger"],
    )


def _ledger_outcomes(github, config: dict) -> list[dict]:
    ledger = find_ledger(github, config)
    if ledger is None:
        return []
    outcomes = []
    for comment in github.comments(ledger, limit=1000):
        payload = gate.extract_comment_payload(comment["body"], gate.OUTCOME_MARKER)
        if payload and payload.get("record") == "outcome":
            outcomes.append(payload)
    return outcomes


def _latest_decision(github, number: int) -> dict | None:
    found = None
    for comment in github.comments(number):
        payload = gate.extract_comment_payload(comment["body"], gate.DECISION_MARKER)
        if payload and payload.get("record") == "decision":
            found = payload
    return found


def _find_comment(github, number: int, marker: str) -> dict | None:
    found = None
    for comment in github.comments(number):
        if marker in comment["body"]:
            found = comment
    return found
