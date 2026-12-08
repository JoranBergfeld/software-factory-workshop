"""Small GitHub REST client used by the intake workflows.

The standard library is enough. Workflows do not pip install anything.
"""

from __future__ import annotations

import json
import os
import urllib.error
import urllib.parse
import urllib.request


class GitHubError(RuntimeError):
    pass


class GitHub:
    def __init__(self, token: str, repo: str, api_base: str = "https://api.github.com"):
        if not token:
            raise GitHubError("GITHUB_TOKEN is empty")
        if "/" not in repo:
            raise GitHubError("GITHUB_REPOSITORY must look like owner/name")
        self.token = token
        self.repo = repo
        self.api_base = api_base.rstrip("/")

    @classmethod
    def from_env(cls) -> "GitHub":
        return cls(
            token=os.environ.get("GITHUB_TOKEN", ""),
            repo=os.environ.get("GITHUB_REPOSITORY", ""),
            api_base=os.environ.get("GITHUB_API_URL", "https://api.github.com"),
        )

    def request(self, method: str, path: str, body: dict | None = None, accept_404: bool = False):
        url = self.api_base + path
        data = None if body is None else json.dumps(body).encode("utf-8")
        req = urllib.request.Request(
            url,
            data=data,
            method=method,
            headers={
                "Authorization": f"Bearer {self.token}",
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "User-Agent": "software-factory-workshop",
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                raw = response.read().decode("utf-8")
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", errors="replace")[:500]
            if accept_404 and exc.code == 404:
                return None
            raise GitHubError(f"{method} {path} failed ({exc.code}): {detail}") from exc
        except urllib.error.URLError as exc:
            raise GitHubError(f"{method} {path} failed: {exc.reason}") from exc

    def paginate(self, path: str, limit: int = 300) -> list:
        items: list = []
        separator = "&" if "?" in path else "?"
        page = 1
        while len(items) < limit:
            batch = self.request("GET", f"{path}{separator}per_page=100&page={page}")
            if not isinstance(batch, list) or not batch:
                break
            items.extend(batch)
            if len(batch) < 100:
                break
            page += 1
        return items[:limit]

    def ensure_label(self, name: str, color: str, description: str) -> None:
        quoted = urllib.parse.quote(name, safe="")
        path = f"/repos/{self.repo}/labels/{quoted}"
        existing = self.request("GET", path, accept_404=True)
        payload = {"name": name, "color": color, "description": description[:100]}
        if existing is None:
            self.request("POST", f"/repos/{self.repo}/labels", payload)
            return
        if existing.get("color") != color or existing.get("description") != description[:100]:
            self.request("PATCH", path, payload)

    def add_labels(self, number: int, names: list[str]) -> None:
        if not names:
            return
        self.request(
            "POST",
            f"/repos/{self.repo}/issues/{number}/labels",
            {"labels": names},
        )

    def remove_label(self, number: int, name: str) -> None:
        quoted = urllib.parse.quote(name, safe="")
        self.request(
            "DELETE",
            f"/repos/{self.repo}/issues/{number}/labels/{quoted}",
            accept_404=True,
        )

    def get_issue(self, number: int) -> dict:
        payload = self.request("GET", f"/repos/{self.repo}/issues/{number}")
        return _normalize_issue(payload)

    def list_issues(self, state: str = "open", labels: list[str] | None = None, limit: int = 100) -> list[dict]:
        query = {"state": state}
        if labels:
            query["labels"] = ",".join(labels)
        path = f"/repos/{self.repo}/issues?{urllib.parse.urlencode(query)}"
        rows = []
        for item in self.paginate(path, limit=limit):
            if not isinstance(item, dict) or "pull_request" in item:
                continue
            rows.append(_normalize_issue(item))
        return rows

    def comments(self, number: int, limit: int = 300) -> list[dict]:
        path = f"/repos/{self.repo}/issues/{number}/comments"
        rows = []
        for item in self.paginate(path, limit=limit):
            if not isinstance(item, dict):
                continue
            user = item.get("user") or {}
            rows.append(
                {
                    "id": item.get("id"),
                    "body": item.get("body") or "",
                    "user": user.get("login") or "",
                    "created_at": item.get("created_at") or "",
                }
            )
        return rows

    def add_comment(self, number: int, body: str) -> int:
        payload = self.request(
            "POST",
            f"/repos/{self.repo}/issues/{number}/comments",
            {"body": body},
        )
        return int(payload["id"])

    def update_comment(self, comment_id: int, body: str) -> None:
        self.request(
            "PATCH",
            f"/repos/{self.repo}/issues/comments/{comment_id}",
            {"body": body},
        )

    def create_issue(self, title: str, body: str, labels: list[str]) -> int:
        payload = self.request(
            "POST",
            f"/repos/{self.repo}/issues",
            {"title": title, "body": body, "labels": labels},
        )
        return int(payload["number"])

    def timeline(self, number: int, limit: int = 100) -> list[dict]:
        path = f"/repos/{self.repo}/issues/{number}/timeline"
        rows = []
        for item in self.paginate(path, limit=limit):
            if not isinstance(item, dict):
                continue
            label = item.get("label") or {}
            rows.append(
                {
                    "event": item.get("event"),
                    "label": label.get("name") if isinstance(label, dict) else None,
                    "created_at": item.get("created_at"),
                }
            )
        return rows


def _normalize_issue(item: dict) -> dict:
    user = item.get("user") or {}
    labels = []
    for label in item.get("labels") or []:
        if isinstance(label, dict) and label.get("name"):
            labels.append(label["name"])
        elif isinstance(label, str):
            labels.append(label)
    return {
        "number": item["number"],
        "title": item.get("title") or "",
        "body": item.get("body") or "",
        "state": item.get("state") or "open",
        "user": user.get("login") or "",
        "created_at": item.get("created_at") or "",
        "updated_at": item.get("updated_at") or "",
        "labels": labels,
        "is_pull_request": "pull_request" in item,
    }
