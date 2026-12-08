"""Unit tests for the intake rules, GitHub side effects, and workflow guards."""

from __future__ import annotations

import contextlib
import copy
import io
import json
import re
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

import actions
import gate
import intake

ROOT = Path(__file__).resolve().parents[3]
WORKFLOWS = ROOT / ".github" / "workflows"
VALID = '{"type":"bug","size":"small","cross_cutting":false,"rationale":"save crashes"}'


class FakeGitHub:
    def __init__(self):
        self.label_defs = {}
        self.labels = {}
        self.issue_rows = {}
        self.comment_rows = {}
        self.comments_by_issue = {}
        self.timelines = {}
        self.next_comment = 1

    def ensure_label(self, name, color, description):
        self.label_defs[name] = {"color": color, "description": description}

    def add_labels(self, number, names):
        self.labels.setdefault(number, set()).update(names)

    def remove_label(self, number, name):
        self.labels.setdefault(number, set()).discard(name)

    def seed(self, number, title, body="", labels=None, user="octocat", created_at="2026-12-01T00:00:00Z", state="open"):
        self.issue_rows[number] = {
            "number": number,
            "title": title,
            "body": body,
            "state": state,
            "user": user,
            "created_at": created_at,
            "updated_at": created_at,
            "is_pull_request": False,
        }
        self.labels[number] = set(labels or [])
        self.comments_by_issue.setdefault(number, [])
        return number

    def get_issue(self, number):
        issue = dict(self.issue_rows[number])
        issue["labels"] = sorted(self.labels.get(number, set()))
        return issue

    def list_issues(self, state="open", labels=None, limit=100):
        rows = []
        for number, issue in sorted(self.issue_rows.items()):
            if state != "all" and issue["state"] != state:
                continue
            have = self.labels.get(number, set())
            if labels and not set(labels).issubset(have):
                continue
            row = dict(issue)
            row["labels"] = sorted(have)
            rows.append(row)
        return rows[:limit]

    def comments(self, number, limit=300):
        return list(self.comments_by_issue.get(number, []))[:limit]

    def add_comment(self, number, body):
        self.next_comment += 1
        row = {
            "id": self.next_comment,
            "body": body,
            "user": "tester",
            "created_at": "2026-12-08T00:00:00Z",
        }
        self.comment_rows[row["id"]] = row
        self.comments_by_issue.setdefault(number, []).append(row)
        return row["id"]

    def update_comment(self, comment_id, body):
        self.comment_rows[comment_id]["body"] = body

    def create_issue(self, title, body, labels):
        number = max(self.issue_rows, default=0) + 1
        self.seed(number, title, body=body, labels=labels, user="github-actions[bot]")
        return number

    def timeline(self, number, limit=100):
        return list(self.timelines.get(number, []))[:limit]


def decision_comment(**overrides):
    payload = {
        "record": "decision",
        "type": "bug",
        "size": "small",
        "gate": "await-confirm",
        "model": "test-model",
        "agent": "intake-agent",
        "prompt_version": "1.0.0",
        "prompt_sha256_12": "abc123abc123",
        "run_url": "https://example.test/run/1",
        "requested_by": "octocat",
        "instructions": "Add confirm.",
        "rationale": "save crashes",
        "cross_cutting": False,
    }
    payload.update(overrides)
    return gate.render_decision_comment(payload)


class ParseTests(unittest.TestCase):
    def test_accepts_fenced_json_and_drops_unknown_keys(self):
        text = '```json\n{"type":"bug","size":"small","cross_cutting":false,"rationale":"save crashes","priority":"p0"}\n```'
        parsed = gate.parse_classification(text)
        self.assertEqual(parsed["type"], "bug")
        self.assertNotIn("priority", parsed)

    def test_rejects_values_outside_the_allow_list(self):
        with self.assertRaises(gate.ModelOutputError):
            gate.parse_classification(
                '{"type":"epic","size":"small","cross_cutting":false,"rationale":"nope"}'
            )
        with self.assertRaises(gate.ModelOutputError):
            gate.parse_classification(
                '{"type":"bug","size":"tiny","cross_cutting":false,"rationale":"nope"}'
            )
        with self.assertRaises(gate.ModelOutputError):
            gate.parse_classification(
                '{"type":"bug","size":"small","cross_cutting":"false","rationale":"nope"}'
            )

    def test_keyword_gate_overrides_a_false_model_flag(self):
        parsed = gate.parse_classification(VALID)
        forced = gate.apply_keyword_gate(parsed, "Plan the data migration", ["migration"])
        self.assertTrue(forced["cross_cutting"])
        self.assertEqual(forced["keyword_hit"], "migration")

    def test_rationale_cannot_break_the_html_comment(self):
        parsed = gate.parse_classification(
            '{"type":"bug","size":"small","cross_cutting":false,"rationale":"a --> b"}'
        )
        self.assertNotIn("-->", parsed["rationale"])
        body = gate.render_decision_comment(
            {
                "record": "decision",
                "gate": "suggested",
                "agent": "intake-agent",
                "model": "m",
                "prompt_version": "1.0.0",
                "prompt_sha256_12": gate.prompt_fingerprint(),
                "run_url": "https://example.test/run/9",
                "requested_by": "octocat",
                "step": "1",
                "instructions": "look",
                **parsed,
            }
        )
        restored = gate.extract_comment_payload(body, gate.DECISION_MARKER)
        self.assertEqual(restored["agent"], "intake-agent")
        self.assertEqual(restored["model"], "m")
        self.assertEqual(restored["prompt_version"], "1.0.0")
        self.assertIn("example.test/run/9", restored["run_url"])
        self.assertEqual(restored["requested_by"], "octocat")
        self.assertIn("Requested-By: @octocat", body)
        self.assertEqual(len(restored["prompt_sha256_12"]), 12)


class PolicyTests(unittest.TestCase):
    def test_shipped_policy_grants_nothing(self):
        policy = gate.load_policy()
        self.assertTrue(all(not policy["categories"][kind]["graduated"] for kind in gate.TYPES))
        self.assertEqual(policy["categories"]["bug"]["auto_agent_ready_sizes"], ["small"])
        self.assertEqual(policy["min_decisions"], 20)
        self.assertEqual(policy["max_override_rate"], 0.15)

    def test_string_boolean_is_rejected(self):
        policy = gate.load_policy()
        policy["categories"]["bug"]["graduated"] = "true"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "graduation-policy.json"
            path.write_text(json.dumps(policy), encoding="utf-8")
            with self.assertRaises(gate.ConfigError):
                gate.load_policy(path)

    def test_empty_ledger_never_earns_autonomy(self):
        policy = gate.load_policy()
        policy["categories"]["bug"]["graduated"] = True
        policy["min_decisions"] = 1
        result = gate.evaluate(policy, [])
        self.assertFalse(result["bug"]["autonomous"])
        self.assertEqual(result["bug"]["reason"], gate.REASON_SAMPLE)

    def test_category_is_the_agents_suggestion_and_latest_vote_wins(self):
        policy = gate.load_policy()
        policy["categories"]["bug"]["graduated"] = True
        policy["min_decisions"] = 1
        policy["window"] = 10
        early = _outcome(1, "bug", type_match=False, size_match=True, logged_at="2026-01-01T00:00:00Z")
        late = _outcome(1, "bug", type_match=True, size_match=True, logged_at="2026-02-01T00:00:00Z")
        # The human's final type is chore, but the vote stays in the agent's category.
        late["type_final"] = "chore"
        late["type_match"] = True
        result = gate.evaluate(policy, [early, late])
        self.assertEqual(result["bug"]["sample"], 1)
        self.assertEqual(result["bug"]["overrides"], 0)
        self.assertTrue(result["bug"]["autonomous"])
        self.assertEqual(result["chore"]["sample"], 0)

    def test_rate_equal_to_the_threshold_stays_inside_and_above_demotes(self):
        policy = gate.load_policy()
        policy["categories"]["bug"]["graduated"] = True
        policy["min_decisions"] = 20
        policy["window"] = 20
        policy["max_override_rate"] = 0.15
        inside = [
            _outcome(index, "bug", type_match=index > 3, size_match=True, logged_at=f"2026-01-{index:02d}T00:00:00Z")
            for index in range(1, 21)
        ]
        # issues 1-3 mismatch: 3/20 = 0.15
        self.assertEqual(gate.evaluate(policy, inside)["bug"]["reason"], gate.REASON_OK)
        inside.append(_outcome(21, "bug", type_match=False, size_match=True, logged_at="2026-02-01T00:00:00Z"))
        policy["window"] = 21
        policy["min_decisions"] = 21
        self.assertEqual(gate.evaluate(policy, inside)["bug"]["reason"], gate.REASON_RATE)

    def test_one_bad_outcome_demotes_even_when_the_rate_is_low(self):
        policy = gate.load_policy()
        policy["categories"]["bug"]["graduated"] = True
        policy["min_decisions"] = 20
        rows = [_outcome(index, "bug", type_match=True, size_match=True, logged_at=f"2026-03-{index:02d}T00:00:00Z") for index in range(1, 21)]
        rows[0]["bad_outcome"] = True
        result = gate.evaluate(policy, rows)["bug"]
        self.assertLess(result["rate"], policy["max_override_rate"])
        self.assertEqual(result["reason"], gate.REASON_BAD)
        self.assertFalse(result["autonomous"])

    def test_example_fixture_matches_the_lab_answer_key(self):
        rows = gate.load_json(gate.EXAMPLE_OUTCOMES_PATH)
        bugs = [row for row in rows if row["category"] == "bug"]
        features = [row for row in rows if row["category"] == "feature"]
        chores = [row for row in rows if row["category"] == "chore"]
        self.assertEqual(len(bugs), 20)
        self.assertEqual(sum(not row["type_match"] for row in bugs), 1)
        self.assertEqual(len(features), 20)
        self.assertEqual(sum(not row["size_match"] for row in features), 8)
        self.assertEqual(len(chores), 5)
        policy = gate.load_policy()
        withheld = gate.evaluate(policy, rows)
        self.assertTrue(all(not withheld[kind]["autonomous"] for kind in gate.TYPES))
        granted = copy.deepcopy(policy)
        for kind in gate.TYPES:
            granted["categories"][kind]["graduated"] = True
        preview = gate.evaluate(granted, rows)
        self.assertTrue(preview["bug"]["autonomous"])
        self.assertEqual(preview["feature"]["reason"], gate.REASON_RATE)
        self.assertEqual(preview["chore"]["reason"], gate.REASON_SAMPLE)

    def test_sources_only_read_the_policy_file(self):
        for path in (ROOT / "modules" / "01-intake" / "scripts").glob("*.py"):
            for line in path.read_text(encoding="utf-8").splitlines():
                if "graduation-policy" in line and any(
                    token in line for token in ("'w'", '"w"', "'a'", '"a"', "write_text")
                ):
                    self.fail(f"{path.name} writes the policy: {line}")


class RouteTests(unittest.TestCase):
    def test_decoration_adds_suggestions_only(self):
        plan = gate.plan_route(step="1", classification=_bug(), error=None, evaluation=None)
        self.assertEqual(plan["name"], "suggested")
        self.assertIn("suggested:bug", plan["add"])
        self.assertIn("suggested:small", plan["add"])
        self.assertNotIn("type:bug", plan["add"])
        self.assertNotIn("agent-ready", plan["add"])
        self.assertNotIn("confirm", plan["add"])
        self.assertFalse(plan["open_wayfinder"])

    def test_decoration_rejection_does_not_apply_needs_human(self):
        plan = gate.plan_route(step="1", classification=None, error="nope", evaluation=None)
        self.assertNotIn("needs-human", plan["add"])

    def test_augmentation_rejection_routes_to_a_human(self):
        plan = gate.plan_route(step="2", classification=None, error="nope", evaluation=None)
        self.assertIn("needs-human", plan["add"])
        self.assertNotIn("type:bug", plan["add"])

    def test_augmentation_waits_for_confirm_and_does_not_open_a_map_yet(self):
        small = gate.plan_route(step="2", classification=_bug(), error=None, evaluation=None)
        self.assertIn("type:bug", small["add"])
        self.assertIn("agent-ready", small["remove"])
        self.assertNotIn("agent-ready", small["add"])
        self.assertNotIn("needs-triage", small["remove"])
        self.assertFalse(small["open_wayfinder"])
        large = gate.plan_route(
            step="2",
            classification=_bug(size="large"),
            error=None,
            evaluation=None,
        )
        self.assertIn("wayfinder", large["add"])
        self.assertFalse(large["open_wayfinder"])

    def test_graduated_small_bug_is_agent_ready_without_confirm(self):
        plan = gate.plan_route(
            step="3",
            classification=_bug(),
            error=None,
            evaluation=_eval("bug", autonomous=True, granted=True, sizes=["small"]),
        )
        self.assertIn("agent-ready", plan["add"])
        self.assertIn("needs-triage", plan["remove"])
        self.assertNotIn("confirm", plan["add"])
        self.assertFalse(plan["open_wayfinder"])

    def test_graduated_large_or_cross_cutting_still_wayfinds(self):
        plan = gate.plan_route(
            step="3",
            classification=_bug(size="small", cross_cutting=True),
            error=None,
            evaluation=_eval("bug", autonomous=True, granted=True, sizes=["small"]),
        )
        self.assertTrue(plan["open_wayfinder"])
        self.assertIn("wayfinder", plan["add"])
        self.assertNotIn("agent-ready", plan["add"])

    def test_graduated_feature_does_not_auto_ready_when_the_size_list_is_empty(self):
        plan = gate.plan_route(
            step="3",
            classification=_bug(kind="feature"),
            error=None,
            evaluation=_eval("feature", autonomous=True, granted=True, sizes=[]),
        )
        self.assertIn("triaged", plan["add"])
        self.assertNotIn("agent-ready", plan["add"])
        self.assertIn("needs-triage", plan["remove"])

    def test_demotion_keeps_the_human_gate_and_names_the_reason(self):
        plan = gate.plan_route(
            step="3",
            classification=_bug(),
            error=None,
            evaluation=_eval(
                "bug",
                autonomous=False,
                granted=True,
                sizes=["small"],
                reason=gate.REASON_BAD,
            ),
        )
        self.assertTrue(plan["demoted"])
        self.assertNotIn("agent-ready", plan["add"])
        self.assertIn("withholding autonomy", plan["instructions"])
        self.assertIn(gate.REASON_BAD, plan["instructions"])

    def test_a_short_sample_waits_without_calling_it_a_demotion(self):
        plan = gate.plan_route(
            step="3",
            classification=_bug(),
            error=None,
            evaluation=_eval(
                "bug",
                autonomous=False,
                granted=True,
                sizes=["small"],
                reason=gate.REASON_SAMPLE,
            ),
        )
        self.assertFalse(plan["demoted"])
        self.assertEqual(plan["name"], "await-confirm")
        self.assertIn(gate.REASON_SAMPLE, plan["instructions"])
        self.assertNotIn("not graduated", plan["instructions"])

    def test_confirmation_recomputes_the_route_from_human_labels(self):
        small = gate.plan_confirmation(kind="feature", size="small", cross_cutting=False)
        self.assertIn("agent-ready", small["add"])
        self.assertNotIn("wayfinder", small["add"])
        large = gate.plan_confirmation(kind="bug", size="large", cross_cutting=False)
        self.assertIn("wayfinder", large["add"])
        self.assertNotIn("agent-ready", large["add"])
        medium = gate.plan_confirmation(kind="chore", size="medium", cross_cutting=False)
        self.assertIn("triaged", medium["add"])
        self.assertNotIn("agent-ready", medium["add"])
        self.assertFalse(gate.plan_confirmation(kind=None, size="small", cross_cutting=False)["ok"])


class ModelRequestTests(unittest.TestCase):
    def setUp(self):
        self.config = gate.load_config()

    def test_openai_request_keeps_issue_text_in_json_and_the_key_in_the_header(self):
        url, headers, body = gate.build_model_request(
            {"LLM_API_KEY": "sk-test", "LLM_PROVIDER": "openai"},
            self.config,
            gate.SYSTEM_PROMPT,
            "Title:\n\"; rm -rf /\n",
        )
        self.assertTrue(url.endswith("/chat/completions"))
        encoded = json.dumps(body)
        self.assertNotIn("sk-test", encoded)
        self.assertIn("sk-test", headers["Authorization"])
        self.assertIn('"; rm -rf /', body["messages"][1]["content"])
        self.assertEqual(body["response_format"]["type"], "json_object")

    def test_json_mode_can_be_turned_off(self):
        _url, _headers, body = gate.build_model_request(
            {"LLM_API_KEY": "sk-test", "LLM_JSON_MODE": "false"},
            self.config,
            "system",
            "user",
        )
        self.assertNotIn("response_format", body)

    def test_azure_and_anthropic_shapes(self):
        azure_url, azure_headers, azure_body = gate.build_model_request(
            {
                "LLM_API_KEY": "azure-key",
                "LLM_PROVIDER": "azure",
                "LLM_API_BASE": "https://example.openai.azure.com",
                "LLM_MODEL": "intake-deploy",
            },
            self.config,
            "system",
            "user",
        )
        self.assertIn("/openai/deployments/intake-deploy/chat/completions", azure_url)
        self.assertEqual(azure_headers["api-key"], "azure-key")
        self.assertNotIn("azure-key", json.dumps(azure_body))
        _url, headers, body = gate.build_model_request(
            {"LLM_API_KEY": "anthropic-key", "LLM_PROVIDER": "anthropic"},
            self.config,
            "system",
            "user text",
        )
        self.assertEqual(headers["x-api-key"], "anthropic-key")
        self.assertEqual(body["messages"][0]["content"], "user text")
        self.assertNotIn("anthropic-key", json.dumps(body))

    def test_missing_key_and_unknown_provider_fail_before_the_network(self):
        with self.assertRaises(gate.ModelCallError):
            gate.build_model_request({}, self.config, "system", "user")
        with self.assertRaises(gate.ConfigError):
            gate.build_model_request(
                {"LLM_API_KEY": "x", "LLM_PROVIDER": "local-llama"},
                self.config,
                "system",
                "user",
            )


class ActionTests(unittest.TestCase):
    def setUp(self):
        self.github = FakeGitHub()
        self.config = gate.load_config()
        self.github.seed(42, "Save crashes", body="Clicking save crashes the tab")

    def test_step_1_suggests_and_leaves_real_labels_to_the_human(self):
        gate_name = self._classify(step="1")
        labels = self.github.labels[42]
        self.assertEqual(gate_name, "suggested")
        self.assertIn("suggested:bug", labels)
        self.assertIn("needs-triage", labels)
        self.assertNotIn("type:bug", labels)
        self.assertNotIn("agent-ready", labels)
        comment = self.github.comments(42)[0]["body"]
        self.assertIn("Requested-By: @octocat", comment)
        self.assertIn("intake-agent", comment)

    def test_invalid_output_in_step_2_does_not_apply_type(self):
        self._classify(step="2", response='{"type":"epic","size":"small","cross_cutting":false,"rationale":"nope"}')
        labels = self.github.labels[42]
        self.assertIn("needs-human", labels)
        self.assertNotIn("type:bug", labels)
        self.assertIn("needs-triage", labels)

    def test_keyword_marks_wayfinder_without_opening_tickets_before_confirm(self):
        self.github.issue_rows[42]["body"] = "We need a data migration"
        before = len(self.github.issue_rows)
        self._classify(step="2", title="Migrate", body="We need a data migration")
        self.assertIn("wayfinder", self.github.labels[42])
        self.assertIn("cross-cutting", self.github.labels[42])
        self.assertNotIn("agent-ready", self.github.labels[42])
        self.assertEqual(len(self.github.issue_rows), before)

    def test_agent_identity_does_not_classify_or_confirm(self):
        called = {"yes": False}

        def complete(*_args):
            called["yes"] = True
            return VALID, "test-model"

        result = actions.classify_issue(
            self.github,
            self.config,
            step="2",
            number=42,
            sender="github-actions[bot]",
            title="Save crashes",
            body="body",
            requested_by="octocat",
            run_url="https://example.test/run/1",
            env={},
            complete=complete,
        )
        self.assertEqual(result, "skipped")
        self.assertFalse(called["yes"])
        self.github.add_comment(42, decision_comment())
        self.github.add_labels(42, ["type:bug", "size:small"])
        skipped = actions.on_human_label(
            self.github,
            self.config,
            step="2",
            number=42,
            sender="github-actions[bot]",
            event_label="confirm",
            run_url="https://example.test/run/1",
        )
        self.assertEqual(skipped, "skipped")
        self.assertNotIn("agent-ready", self.github.labels[42])

    def test_human_override_is_logged_against_the_suggested_category(self):
        self.github.add_comment(42, decision_comment(type="feature", gate="suggested"))
        self.github.add_labels(42, ["type:bug", "size:small", "needs-triage"])
        actions.on_human_label(
            self.github,
            self.config,
            step="1",
            number=42,
            sender="octocat",
            event_label="type:bug",
            run_url="https://example.test/run/1",
        )
        ledger = actions.find_ledger(self.github, self.config)
        payload = gate.extract_comment_payload(self.github.comments(ledger)[0]["body"], gate.OUTCOME_MARKER)
        self.assertEqual(payload["category"], "feature")
        self.assertFalse(payload["type_match"])
        self.assertTrue(payload["size_match"])
        self.assertIn("override", self.github.labels[42])
        self.assertNotIn("agent-ready", self.github.labels[42])
        actions.on_human_label(
            self.github,
            self.config,
            step="1",
            number=42,
            sender="octocat",
            event_label="type:bug",
            run_url="https://example.test/run/1",
        )
        self.assertEqual(len(self.github.comments(ledger)), 1)

    def test_confirm_marks_small_items_agent_ready_and_large_items_as_a_map(self):
        self.github.add_comment(42, decision_comment())
        self.github.add_labels(42, ["type:bug", "size:small", "needs-triage", "confirm"])
        actions.on_human_label(
            self.github,
            self.config,
            step="2",
            number=42,
            sender="octocat",
            event_label="confirm",
            run_url="https://example.test/run/1",
        )
        self.assertIn("agent-ready", self.github.labels[42])
        self.assertNotIn("needs-triage", self.github.labels[42])
        self.assertFalse(any(row["title"].startswith("Decision map") for row in self.github.issue_rows.values()))

        self.github.seed(43, "Rewrite auth", labels=["type:bug", "size:large", "cross-cutting", "confirm"])
        self.github.add_comment(43, decision_comment(size="large", cross_cutting=True))
        before = set(self.github.issue_rows)
        actions.on_human_label(
            self.github,
            self.config,
            step="2",
            number=43,
            sender="octocat",
            event_label="confirm",
            run_url="https://example.test/run/1",
        )
        created = [self.github.issue_rows[number]["title"] for number in self.github.issue_rows if number not in before]
        self.assertTrue(any(title.startswith("Decision map for #43:") for title in created))
        self.assertEqual(sum(title.startswith("Decision:") for title in created), 3)
        self.assertNotIn("agent-ready", self.github.labels[43])
        again = set(self.github.issue_rows)
        actions.on_human_label(
            self.github,
            self.config,
            step="2",
            number=43,
            sender="octocat",
            event_label="confirm",
            run_url="https://example.test/run/1",
        )
        self.assertEqual(set(self.github.issue_rows), again)

    def test_graduation_uses_live_ledger_not_the_example_file(self):
        policy = copy.deepcopy(gate.load_policy())
        policy["min_decisions"] = 2
        policy["categories"]["bug"]["graduated"] = True
        original = gate.load_policy
        gate.load_policy = lambda path=gate.POLICY_PATH: policy
        try:
            self._seed_ledger(
                [
                    _outcome(7, "bug", True, True, "2026-04-01T00:00:00Z"),
                    _outcome(8, "bug", True, True, "2026-04-02T00:00:00Z"),
                ]
            )
            self._classify(step="3")
            self.assertIn("agent-ready", self.github.labels[42])
            self.assertNotIn("needs-triage", self.github.labels[42])
            self.github.seed(44, "Migrate accounts", body="data migration for accounts")
            self._classify(step="3", number=44, title="Migrate accounts", body="data migration for accounts")
            self.assertIn("wayfinder", self.github.labels[44])
            self.assertNotIn("agent-ready", self.github.labels[44])
            self.assertTrue(any(row["title"].startswith("Decision map for #44:") for row in self.github.issue_rows.values()))
        finally:
            gate.load_policy = original

    def test_baseline_queue_stale_reminder_and_report(self):
        self.assertEqual(
            actions.baseline_on_open(self.github, self.config, number=42, sender="github-actions[bot]"),
            "skipped",
        )
        self.assertNotIn("needs-triage", self.github.labels[42])
        self.assertEqual(
            actions.baseline_on_open(self.github, self.config, number=42, sender="octocat"),
            "queued",
        )
        self.assertIn("needs-triage", self.github.labels[42])
        self.github.issue_rows[42]["created_at"] = "2026-11-01T00:00:00Z"
        now = datetime(2026, 12, 8, tzinfo=timezone.utc)
        self.assertEqual(actions.stale_reminders(self.github, self.config, now=now), 1)
        self.assertEqual(actions.stale_reminders(self.github, self.config, now=now), 0)
        self.github.seed(
            50,
            "Done",
            labels=["type:bug", "size:small"],
            created_at="2026-12-01T00:00:00Z",
        )
        self.github.timelines[50] = [
            {"event": "labeled", "label": "type:bug", "created_at": "2026-12-01T04:00:00Z"}
        ]
        report = actions.baseline_report(self.github, self.config, now=now)
        self.assertIn("Open `needs-triage`: 1", report)
        self.assertIn("Median hours from open to first `type:*` label", report)

    def _classify(self, step, response=VALID, number=42, title="Save crashes", body="Clicking save crashes the tab"):
        return actions.classify_issue(
            self.github,
            self.config,
            step=step,
            number=number,
            sender="octocat",
            title=title,
            body=body,
            requested_by="octocat",
            run_url="https://example.test/run/1",
            env={"LLM_PROVIDER": "openai"},
            response_text=response,
        )

    def _seed_ledger(self, outcomes):
        number = self.github.create_issue(self.config["ledger_title"], "ledger", ["calibration-ledger"])
        for outcome in outcomes:
            self.github.add_comment(number, gate.render_outcome_comment(outcome))
        return number


class CommandTests(unittest.TestCase):
    def test_parse_policy_and_example_commands(self):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(intake.main(["parse", "--text", VALID]), 0)
            self.assertEqual(intake.main(["parse", "--text", '{"type":"epic"}']), 1)
            self.assertEqual(intake.main(["policy-check"]), 0)
            self.assertEqual(intake.main(["evaluate-example"]), 0)
            self.assertEqual(intake.main([]), 2)

    def test_copilot_prompt_files_contain_issue_text_as_data(self):
        with tempfile.TemporaryDirectory() as directory:
            import os

            previous = dict(os.environ)
            os.environ["PROMPT_DIR"] = directory
            os.environ["ISSUE_TITLE"] = '"; rm -rf /'
            os.environ["ISSUE_BODY"] = "body"
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(intake.main(["write-copilot-prompt"]), 0)
            finally:
                os.environ.clear()
                os.environ.update(previous)
            user = (Path(directory) / "copilot-user.txt").read_text(encoding="utf-8")
            system = (Path(directory) / "copilot-system.txt").read_text(encoding="utf-8")
            self.assertIn('"; rm -rf /', user)
            self.assertIn("JSON", system)


class WorkflowTests(unittest.TestCase):
    def test_workflows_exist_and_keep_untrusted_text_out_of_the_shell(self):
        expected = {
            "intake-00-baseline.yml",
            "intake-00-report.yml",
            "intake-00-stale.yml",
            "intake-01-decoration.yml",
            "intake-01-decoration-copilot.yml",
            "intake-02-augmentation.yml",
            "intake-03-graduation.yml",
            "intake-calibration-report.yml",
            "intake-human-gate.yml",
            "workshop-checks.yml",
        }
        found = {path.name for path in WORKFLOWS.glob("*.yml")}
        self.assertEqual(expected, found)
        model_workflows = {
            "intake-01-decoration.yml",
            "intake-02-augmentation.yml",
            "intake-03-graduation.yml",
        }
        for path in sorted(WORKFLOWS.glob("*.yml")):
            text = path.read_text(encoding="utf-8")
            self.assertIn("permissions:", text, path.name)
            self.assertNotIn("pull_request_target", text, path.name)
            self.assertNotIn("pull-requests:", text, path.name)
            for script in _run_scripts(text):
                self.assertNotIn("${{", script, f"{path.name} interpolates an expression into run")
            secrets = set(re.findall(r"secrets\.([A-Z0-9_]+)", text))
            self.assertTrue(
                secrets <= {"LLM_API_KEY", "COPILOT_GITHUB_TOKEN"},
                f"{path.name} uses unexpected secrets: {secrets}",
            )
            if path.name in model_workflows:
                self.assertIn("secrets.LLM_API_KEY", text)


def _bug(kind="bug", size="small", cross_cutting=False):
    return {
        "type": kind,
        "size": size,
        "cross_cutting": cross_cutting,
        "rationale": "save crashes",
        "keyword_hit": "migration" if cross_cutting else None,
    }


def _eval(kind, autonomous, granted, sizes, reason=gate.REASON_OK):
    return {
        kind: {
            "autonomous": autonomous,
            "granted": granted,
            "reason": reason,
            "auto_agent_ready_sizes": sizes,
        }
    }


def _outcome(issue, category, type_match, size_match, logged_at, bad=False):
    return {
        "record": "outcome",
        "issue": issue,
        "category": category,
        "type_suggested": category,
        "size_suggested": "small",
        "type_final": category if type_match else "chore",
        "size_final": "small" if size_match else "large",
        "type_match": type_match,
        "size_match": size_match,
        "bad_outcome": bad,
        "actor": "octocat",
        "logged_at": logged_at,
    }


def _run_scripts(text: str):
    lines = text.splitlines()
    index = 0
    while index < len(lines):
        line = lines[index]
        stripped = line.lstrip()
        if stripped.startswith("run:"):
            indent = len(line) - len(stripped)
            rest = stripped[4:].strip()
            if rest in {"|", ">", "|-", ">-", "|+", ">+"}:
                block = []
                index += 1
                while index < len(lines):
                    nxt = lines[index]
                    if nxt.strip() == "":
                        block.append(nxt)
                        index += 1
                        continue
                    if len(nxt) - len(nxt.lstrip()) <= indent:
                        break
                    block.append(nxt)
                    index += 1
                yield "\n".join(block)
                continue
            yield rest
        index += 1


if __name__ == "__main__":
    unittest.main()
