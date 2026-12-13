#!/usr/bin/env python3
"""Read the headless subscription quota meters.

Each provider's meter endpoint, the credential field it needs, and the
window the number covers:

| Provider     | Endpoint                                     | Credential  | Window                |
|--------------|----------------------------------------------|-------------|-----------------------|
| minimax     | https://api.minimax.io/v1/token_plan/remains | apiKey      | 5h interval, week     |
| ollama      | https://ollama.com/api/balance               | apiKey      | session, week         |
| opencode-go | https://opencode.ai/inference/go/v1/usage    | apiKey      | rolling, week, month  |
| kimi        | https://api.kimi.com/coding/v1/usages       | accessToken | week, 5h window       |

Credentials come from the 9Router connection table, so nothing is copied
into this file. A value is read into the process, passed straight to the
request, and never printed.

ChatGPT Pro and Claude Max have no headless meter. Read those two from the
vendor console and record them as console reads.

Run: python3 docs/model-routing/probe-usage.py
"""

from __future__ import annotations

import json
import os
import sqlite3
import urllib.error
import urllib.request

DB = os.path.expanduser("~/.9router/db/data.sqlite")

PROVIDERS = {
    "minimax": ("apiKey", "https://api.minimax.io/v1/token_plan/remains", {}),
    "ollama": ("apiKey", "https://ollama.com/api/balance", {}),
    "opencode-go": (
        "apiKey",
        "https://opencode.ai/inference/go/v1/usage",
        {"x-opencode-session": "usage-probe"},
    ),
    "kimi": ("accessToken", "https://api.kimi.com/coding/v1/usages", {}),
}


def credential(provider: str, field: str) -> list[str]:
    if not os.path.exists(DB):
        return []
    con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    try:
        rows = con.execute(
            "select data from providerConnections"
            " where provider=? and isActive=1 order by priority",
            (provider,),
        ).fetchall()
    finally:
        con.close()
    secrets = []
    for (data,) in rows:
        value = json.loads(data).get(field)
        if value:
            secrets.append(value)
    return secrets


def get(url: str, headers: dict[str, str]) -> tuple[int | None, str]:
    headers.setdefault("User-Agent", "opencode/1.4.0")
    try:
        request = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(request, timeout=25) as response:
            return response.status, response.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read()[:400].decode(errors="replace")
    except Exception as error:  # noqa: BLE001 - a probe must not abort the run
        return None, str(error)[:200]


def report_minimax(status: int | None, body: str, label: str) -> None:
    if status != 200:
        print(f"{label} {status} {body}")
        return
    for entry in json.loads(body).get("model_remains", []):
        if entry.get("model_name") != "general":
            continue
        print(
            f"{label} general"
            f" interval {entry.get('current_interval_remaining_percent')}%"
            f" weekly {entry.get('current_weekly_remaining_percent')}%"
            f" interval_status {entry.get('current_interval_status')}"
            f" weekly_status {entry.get('current_weekly_status')}"
        )


def report_ollama(status: int | None, body: str, label: str) -> None:
    if status != 200:
        print(f"{label} {status} {body}")
        return
    included = json.loads(body).get("included", {})
    session = included.get("session", {})
    weekly = included.get("weekly", {})
    print(
        f"{label} session {session.get('remaining_percent')}%"
        f" weekly {weekly.get('remaining_percent')}%"
    )


def report_opencode_go(status: int | None, body: str, label: str) -> None:
    if status != 200:
        print(f"{label} {status} {body}")
        return
    usage = json.loads(body).get("usage", {})
    for window in ("rolling", "weekly", "monthly"):
        meter = usage.get(window, {})
        print(
            f"{label} {window} {meter.get('percent')}%"
            f" status {meter.get('status')}"
            f" resets {meter.get('resetsAt')}"
        )


def report_kimi(status: int | None, body: str, label: str) -> None:
    if status != 200:
        print(f"{label} {status} {body}")
        return
    payload = json.loads(body)
    usage = payload.get("usage", {})
    print(
        f"{label} week limit {usage.get('limit')} used {usage.get('used')}"
        f" remaining {usage.get('remaining')}"
    )
    for entry in payload.get("limits", []):
        window = entry.get("window", {})
        detail = entry.get("detail", {})
        if window.get("duration") == 300:
            print(
                f"{label} 5h window limit {detail.get('limit')}"
                f" used {detail.get('used')}"
                f" remaining {detail.get('remaining')}"
            )


REPORTERS = {
    "minimax": report_minimax,
    "ollama": report_ollama,
    "opencode-go": report_opencode_go,
    "kimi": report_kimi,
}


def main() -> None:
    for provider, (field, url, extra) in PROVIDERS.items():
        secrets = credential(provider, field)
        if not secrets:
            print(f"{provider} no {field} in the 9Router connection table")
            continue
        for index, secret in enumerate(secrets):
            status, body = get(url, {"Authorization": f"Bearer {secret}", **extra})
            label = provider if len(secrets) == 1 else f"{provider}#{index + 1}"
            REPORTERS[provider](status, body, label)


if __name__ == "__main__":
    main()
