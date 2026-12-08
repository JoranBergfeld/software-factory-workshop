"""Rules for the intake lane.

This module is the part a human can review without reading any HTTP code.
It parses model output, applies the allow-list, decides a route, and
measures whether a category has earned autonomy.

Nothing here opens a pull request, writes the graduation policy, or
approves its own work. Callers in ``actions.py`` perform the GitHub writes
the functions below describe.
"""

from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

INTAKE_ROOT = Path(__file__).resolve().parents[1]
CONFIG_PATH = INTAKE_ROOT / "config" / "intake.json"
LABELS_PATH = INTAKE_ROOT / "config" / "labels.json"
POLICY_PATH = INTAKE_ROOT / "step-3-graduation" / "graduation-policy.json"
EXAMPLE_OUTCOMES_PATH = INTAKE_ROOT / "step-3-graduation" / "example-outcomes.json"

TYPES = ("bug", "feature", "chore")
SIZES = ("small", "medium", "large")
OVERRIDE_FIELDS = ("type", "size", "bad_outcome")

REASON_NOT_GRANTED = "human has not granted autonomy"
REASON_SAMPLE = "not enough decisions yet"
REASON_BAD = "a bad outcome is inside the window"
REASON_RATE = "override rate is above the threshold"
REASON_OK = "calibrated"

DECISION_MARKER = "<!-- intake-decision"
OUTCOME_MARKER = "<!-- intake-outcome"
WAYFINDER_MARKER = "<!-- wayfinder-map"
STALE_MARKER = "<!-- stale-triage-reminder"

SYSTEM_PROMPT = """You classify one GitHub issue for a software team.

Reply with one JSON object and no markdown. Use exactly these keys:
- type: "bug", "feature", or "chore"
- size: "small", "medium", or "large" (a heuristic from the title and body only)
- cross_cutting: true or false
- rationale: one short sentence

Set cross_cutting to true when the work spans several systems, or touches authentication, a data migration, or a public API.

Do not choose priority. Do not say whether the work should be done.
"""

BODY_PROMPT_LIMIT = 6000
RATIONALE_LIMIT = 400


class ConfigError(Exception):
    """The human-owned config is missing or invalid. Fail closed."""


class ModelOutputError(Exception):
    """The model replied, and the allow-list rejected the reply."""


class ModelCallError(Exception):
    """The model API was not called successfully. This is a workflow failure."""


def load_json(path: Path) -> dict | list:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise ConfigError(f"missing config file: {path}") from exc
    except json.JSONDecodeError as exc:
        raise ConfigError(f"{path} is not valid JSON ({exc.lineno}:{exc.colno})") from exc


def load_config(path: Path = CONFIG_PATH) -> dict:
    raw = load_json(path)
    if not isinstance(raw, dict):
        raise ConfigError("intake.json must be a JSON object")
    _require_str(raw, "agent_name")
    _require_str(raw, "prompt_version")
    _require_int(raw, "stale_days", minimum=0)
    _require_int(raw, "reminder_gap_days", minimum=0)
    _require_str_list(raw, "agent_logins")
    _require_str(raw, "ledger_title")
    _require_str_list(raw, "skip_title_prefixes")
    _require_str_list(raw, "cross_cutting_keywords")
    models = raw.get("models")
    if not isinstance(models, dict):
        raise ConfigError("intake.json models must be an object")
    for provider in ("openai", "anthropic", "azure"):
        if provider not in models or not isinstance(models[provider], str):
            raise ConfigError(f"intake.json models.{provider} must be a string")
    providers = raw.get("providers")
    if not isinstance(providers, dict):
        raise ConfigError("intake.json providers must be an object")
    for key in ("openai_base", "anthropic_base", "azure_api_version"):
        if not isinstance(providers.get(key), str) or not providers[key].strip():
            raise ConfigError(f"intake.json providers.{key} must be a non-empty string")
    return raw


def load_labels(path: Path = LABELS_PATH) -> list[dict]:
    raw = load_json(path)
    if not isinstance(raw, list) or not raw:
        raise ConfigError("labels.json must be a non-empty list")
    seen: set[str] = set()
    labels: list[dict] = []
    for index, item in enumerate(raw):
        if not isinstance(item, dict):
            raise ConfigError(f"labels.json[{index}] must be an object")
        name = item.get("name")
        color = item.get("color")
        description = item.get("description")
        if not isinstance(name, str) or not name.strip():
            raise ConfigError(f"labels.json[{index}].name must be a non-empty string")
        if name in seen:
            raise ConfigError(f"duplicate label {name}")
        seen.add(name)
        if not isinstance(color, str) or len(color) != 6 or any(
            ch not in "0123456789abcdefABCDEF" for ch in color
        ):
            raise ConfigError(f"label {name} needs a 6-digit hex color")
        if not isinstance(description, str) or not description.strip():
            raise ConfigError(f"label {name} needs a description")
        if len(description) > 100:
            raise ConfigError(f"label {name} description is longer than 100 characters")
        labels.append(
            {"name": name, "color": color.lower(), "description": description}
        )
    required = {
        "needs-triage",
        "needs-human",
        "confirm",
        "triaged",
        "agent-ready",
        "wayfinder",
        "cross-cutting",
        "outcome:bad",
        "override",
        "calibration-ledger",
        "decision-map",
        "decision",
    }
    for kind in TYPES:
        required.add(f"type:{kind}")
        required.add(f"suggested:{kind}")
    for size in SIZES:
        required.add(f"size:{size}")
        required.add(f"suggested:{size}")
    required.add("suggested:cross-cutting")
    missing = sorted(required - seen)
    if missing:
        raise ConfigError("labels.json is missing: " + ", ".join(missing))
    return labels


def load_policy(path: Path = POLICY_PATH) -> dict:
    """Read the graduation policy. This function never writes the file."""
    raw = load_json(path)
    if not isinstance(raw, dict):
        raise ConfigError("graduation policy must be a JSON object")
    if raw.get("version") != 1:
        raise ConfigError("graduation policy version must be 1")
    window = _require_int(raw, "window", minimum=1)
    minimum = _require_int(raw, "min_decisions", minimum=1)
    if minimum > window:
        raise ConfigError("min_decisions cannot be larger than window")
    rate = raw.get("max_override_rate")
    if isinstance(rate, bool) or not isinstance(rate, (int, float)) or not 0 <= float(rate) <= 1:
        raise ConfigError("max_override_rate must be a number from 0 to 1")
    if not isinstance(raw.get("bad_outcome_demotes"), bool):
        raise ConfigError("bad_outcome_demotes must be true or false")
    fields = raw.get("override_fields")
    if (
        not isinstance(fields, list)
        or not fields
        or any(field not in OVERRIDE_FIELDS for field in fields)
        or len(fields) != len(set(fields))
    ):
        raise ConfigError(
            "override_fields must be a non-empty unique list drawn from "
            "type, size, bad_outcome"
        )
    categories = raw.get("categories")
    if not isinstance(categories, dict) or set(categories) != set(TYPES):
        raise ConfigError("categories must be exactly bug, feature, and chore")
    cleaned_categories: dict[str, dict] = {}
    for name in TYPES:
        category = categories[name]
        if not isinstance(category, dict):
            raise ConfigError(f"categories.{name} must be an object")
        if not isinstance(category.get("graduated"), bool):
            raise ConfigError(f"categories.{name}.graduated must be true or false")
        sizes = category.get("auto_agent_ready_sizes")
        if (
            not isinstance(sizes, list)
            or any(size not in SIZES for size in sizes)
            or len(sizes) != len(set(sizes))
        ):
            raise ConfigError(
                f"categories.{name}.auto_agent_ready_sizes must be a unique list "
                "of small, medium, large"
            )
        cleaned_categories[name] = {
            "graduated": category["graduated"],
            "auto_agent_ready_sizes": list(sizes),
        }
    return {
        "version": 1,
        "window": window,
        "min_decisions": minimum,
        "max_override_rate": float(rate),
        "bad_outcome_demotes": raw["bad_outcome_demotes"],
        "override_fields": list(fields),
        "categories": cleaned_categories,
        "notes": raw.get("notes") if isinstance(raw.get("notes"), str) else "",
    }


def _require_str(raw: dict, key: str) -> str:
    value = raw.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ConfigError(f"intake.json {key} must be a non-empty string")
    return value


def _require_str_list(raw: dict, key: str) -> list[str]:
    value = raw.get(key)
    if not isinstance(value, list) or not value or any(not isinstance(item, str) or not item.strip() for item in value):
        raise ConfigError(f"intake.json {key} must be a non-empty list of strings")
    return value


def _require_int(raw: dict, key: str, minimum: int) -> int:
    value = raw.get(key)
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        raise ConfigError(f"{key} must be an integer >= {minimum}")
    return value


def prompt_fingerprint(text: str = SYSTEM_PROMPT) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:12]


def user_prompt(title: str, body: str) -> tuple[str, bool]:
    """Build the user message. Issue text is data inside this string.

    Callers send the result as a JSON string to the model API. They do not
    pass it through a shell.
    """
    safe_title = title or ""
    safe_body = body or ""
    truncated = len(safe_body) > BODY_PROMPT_LIMIT
    if truncated:
        safe_body = safe_body[:BODY_PROMPT_LIMIT]
    text = f"Title:\n{safe_title.strip()}\n\nBody:\n{safe_body.strip()}\n"
    return text, truncated


def one_line(text: str, limit: int = 80) -> str:
    cleaned = "".join(ch for ch in (text or "") if ch >= " " and ch != "\x7f")
    cleaned = " ".join(cleaned.split())
    if len(cleaned) <= limit:
        return cleaned
    return cleaned[: limit - 1].rstrip() + "…"


def sanitize_rationale(text: str) -> str:
    cleaned = " ".join((text or "").replace("-->", "→").replace("<!--", "").split())
    if len(cleaned) <= RATIONALE_LIMIT:
        return cleaned
    return cleaned[: RATIONALE_LIMIT - 1].rstrip() + "…"


def extract_json_object(text: str) -> dict:
    raw = (text or "").strip()
    if not raw:
        raise ModelOutputError("model output was empty")
    start = raw.find("{")
    if start < 0:
        raise ModelOutputError("model output did not contain a JSON object")
    try:
        value, _end = json.JSONDecoder().raw_decode(raw[start:])
    except json.JSONDecodeError as exc:
        raise ModelOutputError(f"model output was not valid JSON ({exc.msg})") from exc
    if not isinstance(value, dict):
        raise ModelOutputError("model output must be a JSON object")
    return value


def parse_classification(text: str) -> dict:
    """Accept a model reply only when every field is on the allow-list.

    Unknown keys are ignored and are not copied into the decision comment.
    Values are not coerced: the string ``"false"`` is not a boolean.
    """
    payload = extract_json_object(text)
    kind = payload.get("type")
    size = payload.get("size")
    cross = payload.get("cross_cutting")
    rationale = payload.get("rationale")
    if kind not in TYPES:
        raise ModelOutputError(
            f"type {kind!r} is outside the allow-list (bug, feature, chore)"
        )
    if size not in SIZES:
        raise ModelOutputError(
            f"size {size!r} is outside the allow-list (small, medium, large)"
        )
    if not isinstance(cross, bool):
        raise ModelOutputError("cross_cutting must be a JSON boolean")
    if not isinstance(rationale, str) or not rationale.strip():
        raise ModelOutputError("rationale must be a non-empty string")
    return {
        "type": kind,
        "size": size,
        "cross_cutting": cross,
        "rationale": sanitize_rationale(rationale),
    }


def apply_keyword_gate(classification: dict, text: str, keywords: list[str]) -> dict:
    """Force cross-cutting when a human-owned keyword appears in the issue.

    The keyword list is applied after the model reply, so a model that says
    ``false`` cannot hide a migration or an auth change.
    """
    result = dict(classification)
    result["keyword_hit"] = None
    haystack = (text or "").lower()
    for keyword in keywords:
        needle = keyword.lower()
        if needle and needle in haystack:
            result["cross_cutting"] = True
            result["keyword_hit"] = keyword
            break
    return result


def json_for_comment(payload: dict) -> str:
    def scrub(value):
        if isinstance(value, str):
            return value.replace("-->", "→").replace("<!--", "")
        if isinstance(value, dict):
            return {key: scrub(item) for key, item in value.items()}
        if isinstance(value, list):
            return [scrub(item) for item in value]
        return value

    return json.dumps(scrub(payload), indent=2, sort_keys=True)


def extract_comment_payload(body: str, marker: str) -> dict | None:
    start = (body or "").find(marker)
    if start < 0:
        return None
    rest = body[start + len(marker) :]
    end = rest.find("-->")
    if end < 0:
        return None
    try:
        value = json.loads(rest[:end])
    except json.JSONDecodeError:
        return None
    if not isinstance(value, dict):
        return None
    return value


def mention(login: str) -> str:
    if login and all(ch.isalnum() or ch in "-_" for ch in login):
        return f"@{login}"
    if not login:
        return "`unknown`"
    return f"`{one_line(login, 60)}`"


def render_decision_comment(payload: dict) -> str:
    blob = json_for_comment(payload)
    rows = [
        ("Agent", f"`{payload.get('agent', '')}`"),
        ("Model", f"`{payload.get('model', '')}`"),
        ("Prompt version", f"`{payload.get('prompt_version', '')}`"),
        ("Prompt sha256", f"`{payload.get('prompt_sha256_12', '')}`"),
        ("Run", str(payload.get("run_url") or "")),
        ("Requested-By", mention(str(payload.get("requested_by") or ""))),
        ("Step", f"`{payload.get('step', '')}`"),
        ("Gate", f"`{payload.get('gate', '')}`"),
    ]
    table = "\n".join(f"| {name} | {value} |" for name, value in rows)
    lines = [
        "### Intake decision",
        DECISION_MARKER,
        blob,
        "-->",
        "",
        "| | |",
        "|---|---|",
        table,
        "",
    ]
    if payload.get("gate") == "rejected":
        lines.append(f"The allow-list rejected the model output: {payload.get('error')}")
    else:
        keyword = payload.get("keyword_hit")
        keyword_note = f" Keyword `{keyword}` forced cross-cutting." if keyword else ""
        lines.append(
            f"**Type:** `{payload.get('type')}` · **Size:** `{payload.get('size')}` · "
            f"**Cross-cutting:** `{str(payload.get('cross_cutting')).lower()}`."
            f"{keyword_note}"
        )
        lines.append("")
        lines.append(str(payload.get("rationale") or ""))
    lines.append("")
    lines.append(str(payload.get("instructions") or ""))
    lines.append("")
    lines.append(f"Requested-By: {mention(str(payload.get('requested_by') or ''))}")
    return "\n".join(lines).rstrip() + "\n"


def render_outcome_comment(payload: dict) -> str:
    blob = json_for_comment(payload)
    overridden = _is_override_payload(payload)
    lines = [
        "### Intake outcome",
        OUTCOME_MARKER,
        blob,
        "-->",
        "",
        "| | |",
        "|---|---|",
        f"| Requested-By | {mention(str(payload.get('actor') or ''))} |",
        f"| Agent category | `{payload.get('category')}` |",
        f"| Type match | `{str(payload.get('type_match')).lower()}` |",
        f"| Size match | `{str(payload.get('size_match')).lower()}` |",
        f"| Bad outcome | `{str(bool(payload.get('bad_outcome'))).lower()}` |",
        f"| Run | {payload.get('run_url') or ''} |",
        "",
        (
            "Recorded as an override. The latest outcome for this issue is the one calibration counts."
            if overridden
            else "Recorded as agreement with the agent's type and size."
        ),
        "",
        f"Requested-By: {mention(str(payload.get('actor') or ''))}",
    ]
    return "\n".join(lines).rstrip() + "\n"


def _is_override_payload(payload: dict) -> bool:
    if payload.get("type_match") is False or payload.get("size_match") is False:
        return True
    return bool(payload.get("bad_outcome"))


def type_labels() -> list[str]:
    return [f"type:{kind}" for kind in TYPES]


def size_labels() -> list[str]:
    return [f"size:{size}" for size in SIZES]


def suggested_labels() -> list[str]:
    names = [f"suggested:{kind}" for kind in TYPES]
    names.extend(f"suggested:{size}" for size in SIZES)
    names.append("suggested:cross-cutting")
    return names


def plan_route(
    *,
    step: str,
    classification: dict | None,
    error: str | None,
    evaluation: dict | None,
) -> dict:
    """Choose labels and instructions for a freshly classified issue.

    ``open_wayfinder`` is true only when autonomy has already been granted and
    the route is a planning pass. Otherwise the map waits for ``confirm``,
    so a wrong size does not open decision tickets on its own.
    """
    step_name = "1" if step in {"1", "1-copilot"} else step
    if error or classification is None:
        add = [] if step_name == "1" else ["needs-human"]
        return {
            "name": "rejected",
            "autonomous": False,
            "demoted": False,
            "add": add,
            "remove": ["agent-ready"],
            "open_wayfinder": False,
            "instructions": _rejection_instructions(step_name, error or "model output was empty"),
        }

    if step_name == "1":
        add = [f"suggested:{classification['type']}", f"suggested:{classification['size']}"]
        if classification.get("cross_cutting"):
            add.append("suggested:cross-cutting")
        return {
            "name": "suggested",
            "autonomous": False,
            "demoted": False,
            "add": add,
            "remove": [label for label in suggested_labels() if label not in add],
            "open_wayfinder": False,
            "instructions": (
                "This is a suggestion. The agent did not apply `type:*` or `size:*` labels. "
                "A human applies those, and that choice is what calibration compares."
            ),
        }

    category_eval = (evaluation or {}).get(classification["type"], {})
    autonomous = bool(category_eval.get("autonomous"))
    granted = bool(category_eval.get("granted"))
    reason = str(category_eval.get("reason") or REASON_NOT_GRANTED)
    # A grant with a bad rate or a bad outcome is a demotion. A grant that is
    # still short of min_decisions is waiting, which is a different message.
    withheld = step_name == "3" and granted and not autonomous
    demoted = withheld and reason in {REASON_BAD, REASON_RATE}
    waiting_for_sample = withheld and reason == REASON_SAMPLE
    cross = bool(classification.get("cross_cutting"))
    wayfinder = classification["size"] == "large" or cross
    ready_sizes = list(category_eval.get("auto_agent_ready_sizes") or [])

    add = [f"type:{classification['type']}", f"size:{classification['size']}"]
    if cross:
        add.append("cross-cutting")
    remove = (
        type_labels()
        + size_labels()
        + suggested_labels()
        + ["needs-human", "agent-ready", "cross-cutting", "wayfinder", "triaged"]
    )
    open_wayfinder = False

    if wayfinder and autonomous:
        add.extend(["wayfinder", "triaged"])
        remove.append("needs-triage")
        open_wayfinder = True
        name = "wayfinder"
        instructions = (
            "Autonomy is granted for this category and the numbers are inside the policy. "
            "Type and size are final. The route is a wayfinder planning pass, so this issue "
            "is not marked `agent-ready`. The graduation policy was not modified."
        )
    elif wayfinder:
        add.append("wayfinder")
        name = "demoted" if demoted else "await-confirm"
        instructions = _confirm_instructions(
            step_name=step_name,
            demoted=demoted,
            waiting_for_sample=waiting_for_sample,
            reason=reason,
            follow=(
                "The proposed route is a wayfinder. Add the `confirm` label to accept it "
                "and open the decision map. Change the size or remove `cross-cutting` first "
                "if that route is wrong. Confirm will recompute the route from the labels."
            ),
        )
    elif autonomous and classification["size"] in ready_sizes:
        add.extend(["triaged", "agent-ready"])
        remove.append("needs-triage")
        name = "autonomous"
        instructions = (
            "Autonomy is granted for this category and the numbers are inside the policy. "
            f"Size `{classification['size']}` is in `auto_agent_ready_sizes`, so `agent-ready` "
            "was applied with no confirmation. The graduation policy was not modified."
        )
    elif autonomous:
        add.append("triaged")
        remove.append("needs-triage")
        name = "autonomous"
        instructions = (
            "Autonomy is granted for this category and the numbers are inside the policy. "
            "Type and size are final. This size is not listed for automatic `agent-ready`, "
            "so the issue is `triaged` only. The graduation policy was not modified."
        )
    else:
        name = "demoted" if demoted else "await-confirm"
        follow = (
            "Add the `confirm` label to accept these labels. "
            + (
                "Small items are marked `agent-ready` when you confirm. "
                if classification["size"] == "small"
                else "A medium item is marked `triaged` when you confirm and waits for the spec lane. "
            )
            + "Change `type:*` or `size:*` before confirming if you disagree."
        )
        instructions = _confirm_instructions(
            step_name=step_name,
            demoted=demoted,
            waiting_for_sample=waiting_for_sample,
            reason=reason,
            follow=follow,
        )

    remove = [label for label in dict.fromkeys(remove) if label not in add]
    return {
        "name": name,
        "autonomous": autonomous and name in {"wayfinder", "autonomous"},
        "demoted": demoted,
        "add": add,
        "remove": remove,
        "open_wayfinder": open_wayfinder,
        "instructions": instructions,
        "reason": reason,
    }


def plan_confirmation(*, kind: str | None, size: str | None, cross_cutting: bool) -> dict:
    """Recompute the route from the labels a human left in place."""
    if kind not in TYPES or size not in SIZES:
        return {
            "ok": False,
            "add": [],
            "remove": [],
            "open_wayfinder": False,
            "instructions": (
                "Confirmation needs exactly one `type:*` label and one `size:*` label. "
                "Set those, then add `confirm` again."
            ),
        }
    add = ["triaged", "confirm"]
    remove = ["needs-triage", "needs-human", "agent-ready", "wayfinder"]
    open_wayfinder = False
    if size == "large" or cross_cutting:
        add.append("wayfinder")
        open_wayfinder = True
        instructions = (
            "Confirmation accepted. The route is a wayfinder: a decision map is the next step, "
            "and `agent-ready` was not applied."
        )
    elif size == "small":
        add.append("agent-ready")
        instructions = (
            "Confirmation accepted. This small item is marked `agent-ready` for the coding agent. "
            "The build lane that consumes the label is not in this workshop yet."
        )
    else:
        instructions = (
            "Confirmation accepted. This item is `triaged`. Medium work waits for a spec "
            "rather than going straight to `agent-ready`."
        )
    remove = [label for label in remove if label not in add]
    return {
        "ok": True,
        "add": add,
        "remove": remove,
        "open_wayfinder": open_wayfinder,
        "instructions": instructions,
        "type": kind,
        "size": size,
    }


def _rejection_instructions(step_name: str, error: str) -> str:
    if step_name == "1":
        return (
            f"{error} No suggested labels were applied. A human classifies this issue. "
            "Decoration does not decide, including not deciding that the item is blocked."
        )
    return (
        f"{error} The `needs-human` label was applied and no type or size label was taken "
        "from the model. A human classifies this issue."
    )


def _confirm_instructions(
    *,
    step_name: str,
    demoted: bool,
    waiting_for_sample: bool,
    reason: str,
    follow: str,
) -> str:
    if demoted:
        prefix = (
            "This category is granted in `graduation-policy.json`, and the gate is withholding "
            f"autonomy: {reason}. A human confirmation is required. The policy file was not modified. "
        )
    elif waiting_for_sample:
        prefix = (
            "This category is granted in `graduation-policy.json`, and the gate is waiting: "
            f"{reason}. A human confirmation is required until the sample is large enough. "
            "The policy file was not modified. "
        )
    elif step_name == "3":
        prefix = (
            "This category is not graduated. Autonomy is a human edit to `graduation-policy.json`. "
            "This run did not modify that file. "
        )
    else:
        prefix = "The agent applied type and size labels and is waiting for a human gate. "
    return prefix + follow


def single_label_value(labels: list[str] | set[str], prefix: str, event_label: str | None = None) -> str | None:
    """Return the one value for ``prefix``, preferring the label in this event."""
    if event_label and event_label.startswith(prefix):
        return event_label.split(":", 1)[1]
    values = []
    for label in labels:
        if label.startswith(prefix):
            values.append(label.split(":", 1)[1])
    if len(values) == 1:
        return values[0]
    return None


def is_overridden(outcome: dict, fields: list[str]) -> bool:
    if "type" in fields and outcome.get("type_match") is False:
        return True
    if "size" in fields and outcome.get("size_match") is False:
        return True
    if "bad_outcome" in fields and bool(outcome.get("bad_outcome")):
        return True
    return False


def latest_outcomes(outcomes: list[dict]) -> list[dict]:
    """Keep the newest outcome per issue. Later edits replace earlier votes."""
    best: dict[int, tuple[tuple, dict]] = {}
    for index, outcome in enumerate(outcomes):
        issue = outcome.get("issue")
        if isinstance(issue, bool) or not isinstance(issue, int):
            continue
        stamp = str(outcome.get("logged_at") or "")
        key = (stamp, index)
        current = best.get(issue)
        if current is None or key >= current[0]:
            best[issue] = (key, outcome)
    return [item[1] for item in best.values()]


def evaluate(policy: dict, outcomes: list[dict]) -> dict[str, dict]:
    """Score each category. The category is the type the agent suggested.

    Grouping by the human's final type would move overrides out of the
    category and hide them. Latest-per-issue means a corrected decision
    replaces the earlier vote instead of counting twice.
    """
    grouped: dict[str, list[dict]] = {kind: [] for kind in TYPES}
    for outcome in latest_outcomes(outcomes):
        category = outcome.get("category")
        if category in grouped:
            grouped[category].append(outcome)

    results: dict[str, dict] = {}
    for kind in TYPES:
        rows = sorted(grouped[kind], key=lambda item: str(item.get("logged_at") or ""))
        window = rows[-policy["window"] :]
        sample = len(window)
        overrides = sum(1 for row in window if is_overridden(row, policy["override_fields"]))
        bad = bool(policy["bad_outcome_demotes"]) and any(bool(row.get("bad_outcome")) for row in window)
        rate = None if sample == 0 else overrides / sample
        granted = bool(policy["categories"][kind]["graduated"])
        if not granted:
            reason = REASON_NOT_GRANTED
            autonomous = False
        elif sample < policy["min_decisions"]:
            reason = REASON_SAMPLE
            autonomous = False
        elif bad:
            reason = REASON_BAD
            autonomous = False
        elif rate is not None and rate > policy["max_override_rate"]:
            reason = REASON_RATE
            autonomous = False
        else:
            reason = REASON_OK
            autonomous = True
        results[kind] = {
            "category": kind,
            "granted": granted,
            "sample": sample,
            "overrides": overrides,
            "rate": rate,
            "bad": bad,
            "autonomous": autonomous,
            "reason": reason,
            "auto_agent_ready_sizes": list(
                policy["categories"][kind]["auto_agent_ready_sizes"]
            ),
        }
    return results


def format_percent(rate: float | None) -> str:
    if rate is None:
        return "n/a"
    return f"{rate * 100:.1f}%"


def format_report(policy: dict, results: dict[str, dict], *, source: str) -> str:
    lines = [
        f"## Intake calibration",
        "",
        f"Source: {source}",
        "",
        f"Policy version {policy['version']}. Window {policy['window']}. "
        f"Minimum sample {policy['min_decisions']}. "
        f"Max override rate {format_percent(policy['max_override_rate'])}.",
        f"Override fields: {', '.join(policy['override_fields'])}.",
        "A bad outcome demotes immediately: "
        + ("yes." if policy["bad_outcome_demotes"] else "no."),
        "A rate above the max demotes. A rate equal to the max stays inside the policy.",
        "The workflow reads this policy and does not write it.",
        "",
        "| Category | Granted | Sample | Overrides | Rate | Bad outcome in window | Autonomous | Why |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for kind in TYPES:
        row = results[kind]
        lines.append(
            "| {category} | {granted} | {sample} | {overrides} | {rate} | {bad} | {autonomous} | {reason} |".format(
                category=kind,
                granted="yes" if row["granted"] else "no",
                sample=row["sample"],
                overrides=row["overrides"],
                rate=format_percent(row["rate"]),
                bad="yes" if row["bad"] else "no",
                autonomous="yes" if row["autonomous"] else "no",
                reason=row["reason"],
            )
        )
    lines.append("")
    return "\n".join(lines)


def parse_time(value: str) -> datetime | None:
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def age_days(created_at: str, now: datetime) -> float | None:
    opened = parse_time(created_at)
    if opened is None:
        return None
    return (now - opened).total_seconds() / 86400


def needs_reminder(
    *,
    created_at: str,
    comments: list[str],
    now: datetime,
    stale_days: int,
    gap_days: int,
) -> bool:
    age = age_days(created_at, now)
    if age is None or age < stale_days:
        return False
    last_reminder: datetime | None = None
    for body in comments:
        marker = body.find(STALE_MARKER)
        if marker < 0:
            continue
        rest = body[marker + len(STALE_MARKER) :].strip()
        stamp = rest.split()[0] if rest else ""
        parsed = parse_time(stamp)
        if parsed and (last_reminder is None or parsed > last_reminder):
            last_reminder = parsed
    if last_reminder is None:
        return True
    quiet = (now - last_reminder).total_seconds() / 86400
    return quiet >= gap_days


def first_type_label_time(events: list[dict]) -> str | None:
    stamps = []
    for event in events:
        if event.get("event") != "labeled":
            continue
        label = event.get("label") or ""
        if label.startswith("type:"):
            stamp = event.get("created_at")
            if stamp:
                stamps.append(stamp)
    if not stamps:
        return None
    return sorted(stamps)[0]


def hours_between(start: str, end: str) -> float | None:
    opened = parse_time(start)
    closed = parse_time(end)
    if opened is None or closed is None:
        return None
    return (closed - opened).total_seconds() / 3600


def skipped_title(title: str, prefixes: list[str]) -> bool:
    for prefix in prefixes:
        if title.startswith(prefix):
            return True
    return False


def build_model_request(env: dict, config: dict, system: str, user: str) -> tuple[str, dict, dict]:
    """Return ``(url, headers, body)`` for the configured provider.

    The API key is placed only in a header. ``user`` is a JSON string field,
    so issue text cannot break out of the request body.
    """
    provider = (env.get("LLM_PROVIDER") or "openai").strip().lower() or "openai"
    api_key = env.get("LLM_API_KEY") or ""
    if not api_key:
        raise ModelCallError(
            "LLM_API_KEY is empty. Add it as an Actions secret before running steps 1–3."
        )
    if provider not in {"openai", "azure", "anthropic"}:
        raise ConfigError(
            f"LLM_PROVIDER {provider!r} is not supported (openai, azure, anthropic)"
        )
    override_model = (env.get("LLM_MODEL") or "").strip()
    model = override_model or config["models"][provider]
    if provider == "azure":
        return _azure_request(env, config, system, user, api_key, model)
    if provider == "anthropic":
        return _anthropic_request(env, config, system, user, api_key, model)
    return _openai_request(env, config, system, user, api_key, model)


def _openai_request(env, config, system, user, api_key, model) -> tuple[str, dict, dict]:
    if not model:
        raise ConfigError("No OpenAI model is configured. Set models.openai or LLM_MODEL.")
    base = (env.get("LLM_API_BASE") or config["providers"]["openai_base"]).rstrip("/")
    body: dict = {
        "model": model,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
    }
    if (env.get("LLM_JSON_MODE") or "true").strip().lower() != "false":
        body["response_format"] = {"type": "json_object"}
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }
    return f"{base}/chat/completions", headers, body


def _azure_request(env, config, system, user, api_key, model) -> tuple[str, dict, dict]:
    if not model:
        raise ConfigError(
            "Azure OpenAI needs the deployment name in LLM_MODEL or models.azure."
        )
    base = (env.get("LLM_API_BASE") or "").rstrip("/")
    if not base:
        raise ConfigError(
            "Azure OpenAI needs LLM_API_BASE, for example https://YOUR_RESOURCE.openai.azure.com"
        )
    version = (env.get("LLM_AZURE_API_VERSION") or config["providers"]["azure_api_version"]).strip()
    url = f"{base}/openai/deployments/{model}/chat/completions?api-version={version}"
    body: dict = {
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
    }
    if (env.get("LLM_JSON_MODE") or "").strip().lower() == "true":
        body["response_format"] = {"type": "json_object"}
    headers = {"api-key": api_key, "Content-Type": "application/json"}
    return url, headers, body


def _anthropic_request(env, config, system, user, api_key, model) -> tuple[str, dict, dict]:
    if not model:
        raise ConfigError("No Anthropic model is configured. Set models.anthropic or LLM_MODEL.")
    url = (env.get("LLM_API_BASE") or config["providers"]["anthropic_base"]).strip()
    body = {
        "model": model,
        "max_tokens": 512,
        "system": system,
        "messages": [{"role": "user", "content": user}],
    }
    headers = {
        "x-api-key": api_key,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json",
    }
    return url, headers, body


def extract_model_text(provider: str, payload: dict) -> str:
    if provider == "anthropic":
        content = payload.get("content")
        if isinstance(content, list) and content and isinstance(content[0], dict):
            text = content[0].get("text")
            if isinstance(text, str) and text.strip():
                return text
        raise ModelCallError("Anthropic response did not include text")
    choices = payload.get("choices")
    if isinstance(choices, list) and choices and isinstance(choices[0], dict):
        message = choices[0].get("message") or {}
        content = message.get("content")
        if isinstance(content, str) and content.strip():
            return content
        if isinstance(content, list):
            parts = []
            for item in content:
                if isinstance(item, dict) and isinstance(item.get("text"), str):
                    parts.append(item["text"])
            joined = "".join(parts).strip()
            if joined:
                return joined
    raise ModelCallError("model response did not include message text")


def redact(text: str, secret: str) -> str:
    if secret and secret in text:
        return text.replace(secret, "[redacted]")
    return text
