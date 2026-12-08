"""Command line for the intake workflows.

Workflows call one subcommand and pass issue text through the environment,
never through the shell string.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

import actions
import gate
import github_api


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if not args or args[0] in {"-h", "--help"}:
        print(_usage())
        return 0 if args else 2
    command = args[0]
    handlers = {
        "parse": _parse,
        "policy-check": _policy_check,
        "evaluate-example": _evaluate_example,
        "write-copilot-prompt": _write_copilot_prompt,
        "baseline-on-open": _baseline_on_open,
        "baseline-report": _baseline_report,
        "stale": _stale,
        "classify": _classify,
        "on-human-label": _on_human_label,
        "report": _report,
    }
    handler = handlers.get(command)
    if handler is None:
        print(f"unknown command {command}\n\n{_usage()}", file=sys.stderr)
        return 2
    try:
        handler(args[1:])
    except gate.ConfigError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 2
    except gate.ModelCallError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    except gate.ModelOutputError as exc:
        print(exc, file=sys.stderr)
        return 1
    except github_api.GitHubError as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1
    return 0


def _usage() -> str:
    return """Usage: intake.py <command>

  parse --text '<json>'     Check a model reply against the allow-list
  policy-check              Validate graduation-policy.json
  evaluate-example          Score the checked-in example outcomes
  write-copilot-prompt      Write prompt files for actions/ai-inference
  baseline-on-open          Add needs-triage to a new human issue
  baseline-report           Print queue age and time-to-triage
  stale                     Remind on stale needs-triage issues
  classify                  Suggest or apply a classification
  on-human-label            Log a human decision and honor confirm
  report                    Print live calibration from the ledger
"""


def _parse(args: list[str]) -> None:
    text = _flag(args, "--text")
    if text is None:
        raise gate.ConfigError("parse requires --text")
    parsed = gate.parse_classification(text)
    print(gate.json_for_comment(parsed))


def _policy_check(_args: list[str]) -> None:
    policy = gate.load_policy()
    print("graduation policy is valid")
    print(
        f"window={policy['window']} min_decisions={policy['min_decisions']} "
        f"max_override_rate={policy['max_override_rate']}"
    )
    for name, category in policy["categories"].items():
        granted = "granted" if category["graduated"] else "not granted"
        sizes = ", ".join(category["auto_agent_ready_sizes"]) or "none"
        print(f"{name}: {granted}; auto agent-ready sizes: {sizes}")


def _evaluate_example(_args: list[str]) -> None:
    policy = gate.load_policy()
    raw = gate.load_json(gate.EXAMPLE_OUTCOMES_PATH)
    if not isinstance(raw, list):
        raise gate.ConfigError("example-outcomes.json must be a list")
    results = gate.evaluate(policy, raw)
    report = gate.format_report(
        policy,
        results,
        source="example-outcomes.json (not the live ledger)",
    )
    banner = (
        "EXAMPLE DATA. This is not the live ledger. "
        "Editing graduation-policy.json changes both this preview and live routing.\n\n"
    )
    _emit(banner + report)


def _write_copilot_prompt(_args: list[str]) -> None:
    directory = Path(os.environ.get("PROMPT_DIR") or ".")
    directory.mkdir(parents=True, exist_ok=True)
    title = os.environ.get("ISSUE_TITLE") or ""
    body = os.environ.get("ISSUE_BODY") or ""
    user, _truncated = gate.user_prompt(title, body)
    system_path = directory / "copilot-system.txt"
    user_path = directory / "copilot-user.txt"
    system_path.write_text(gate.SYSTEM_PROMPT, encoding="utf-8")
    user_path.write_text(user, encoding="utf-8")
    _set_output("system_file", str(system_path))
    _set_output("user_file", str(user_path))
    print(f"wrote {system_path} and {user_path}")


def _baseline_on_open(_args: list[str]) -> None:
    config = gate.load_config()
    actions.baseline_on_open(
        _github(),
        config,
        number=_issue_number(),
        sender=os.environ.get("EVENT_SENDER") or "",
    )


def _baseline_report(_args: list[str]) -> None:
    config = gate.load_config()
    report = actions.baseline_report(_github(), config)
    _emit(report)


def _stale(_args: list[str]) -> None:
    config = gate.load_config()
    actions.stale_reminders(_github(), config)


def _classify(_args: list[str]) -> None:
    config = gate.load_config()
    step = (os.environ.get("INTAKE_STEP") or "").strip()
    if step not in {"1", "2", "3", "1-copilot"}:
        print(f"skip: INTAKE_STEP is {step!r}; classify runs for 1, 2, 3, or 1-copilot")
        return
    response = _model_response_from_env()
    actions.classify_issue(
        _github(),
        config,
        step=step,
        number=_issue_number(),
        sender=os.environ.get("EVENT_SENDER") or "",
        title=os.environ.get("ISSUE_TITLE") or "",
        body=os.environ.get("ISSUE_BODY") or "",
        requested_by=os.environ.get("REQUESTED_BY") or "",
        run_url=os.environ.get("RUN_URL") or "",
        env=dict(os.environ),
        response_text=response,
    )


def _on_human_label(_args: list[str]) -> None:
    config = gate.load_config()
    actions.on_human_label(
        _github(),
        config,
        step=(os.environ.get("INTAKE_STEP") or "").strip(),
        number=_issue_number(),
        sender=os.environ.get("EVENT_SENDER") or "",
        event_label=os.environ.get("EVENT_LABEL") or "",
        run_url=os.environ.get("RUN_URL") or "",
    )


def _report(_args: list[str]) -> None:
    config = gate.load_config()
    _emit(actions.calibration_report(_github(), config))


def _github() -> github_api.GitHub:
    return github_api.GitHub.from_env()


def _issue_number() -> int:
    raw = (os.environ.get("ISSUE_NUMBER") or "").strip()
    if not raw.isdigit() or int(raw) <= 0:
        raise gate.ConfigError("ISSUE_NUMBER is missing")
    return int(raw)


def _model_response_from_env() -> str | None:
    inline = os.environ.get("MODEL_RESPONSE")
    if inline:
        return inline
    path = (os.environ.get("MODEL_RESPONSE_FILE") or "").strip()
    if not path:
        return None
    file_path = Path(path)
    if not file_path.is_file():
        raise gate.ModelCallError(f"MODEL_RESPONSE_FILE does not exist: {path}")
    return file_path.read_text(encoding="utf-8")


def _flag(args: list[str], name: str) -> str | None:
    if name not in args:
        return None
    index = args.index(name)
    if index + 1 >= len(args):
        raise gate.ConfigError(f"{name} needs a value")
    return args[index + 1]


def _emit(text: str) -> None:
    print(text.rstrip())
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(text)
            if not text.endswith("\n"):
                handle.write("\n")


def _set_output(name: str, value: str) -> None:
    path = os.environ.get("GITHUB_OUTPUT")
    if not path:
        print(f"{name}={value}")
        return
    with open(path, "a", encoding="utf-8") as handle:
        handle.write(f"{name}={value}\n")


if __name__ == "__main__":
    sys.exit(main())
