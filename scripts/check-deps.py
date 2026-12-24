#!/usr/bin/env python3
"""Check SwiftPM dependency consistency; --outdated / --audit use the network.

Exit codes: 0 ok, 1 mismatch or advisories found, 2 network lookup unknown.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "Package.swift"
RESOLVED = ROOT / "Package.resolved"
OSV_URL = "https://api.osv.dev/v1/query"
TIMEOUT = 20


def normalize_url(url: str) -> str:
    text = url.strip().rstrip("/")
    if text.endswith(".git"):
        text = text[:-4]
    return text.lower()


def package_name(url: str) -> str:
    text = url.strip().rstrip("/")
    if text.endswith(".git"):
        text = text[:-4]
    prefix = "https://github.com/"
    if text.lower().startswith(prefix):
        return "github.com/" + text[len(prefix) :]
    return text


def parse_version(raw: str) -> tuple[int, int, int] | None:
    match = re.match(r"^v?(\d+)\.(\d+)\.(\d+)$", raw.strip())
    if not match:
        return None
    return int(match.group(1)), int(match.group(2)), int(match.group(3))


def parse_manifest() -> dict[str, dict]:
    text = MANIFEST.read_text(encoding="utf-8")
    pattern = re.compile(
        r'\.package\(\s*url:\s*"([^"]+)"\s*,\s*'
        r"(from|exact|upToNextMajor|upToNextMinor):\s*\"([^\"]+)\"",
    )
    deps = {}
    for url, kind, version in pattern.findall(text):
        deps[normalize_url(url)] = {
            "url": url,
            "kind": kind,
            "minimum": version,
            "parsed": parse_version(version),
        }
    return deps


def load_pins() -> list[dict]:
    data = json.loads(RESOLVED.read_text(encoding="utf-8"))
    return [
        {
            "identity": pin.get("identity", ""),
            "location": pin.get("location", ""),
            "version": (pin.get("state") or {}).get("version", ""),
            "revision": (pin.get("state") or {}).get("revision", ""),
        }
        for pin in data.get("pins", [])
    ]


def within_range(current: tuple[int, int, int], minimum: tuple[int, int, int], kind: str) -> bool:
    if current < minimum:
        return False
    if kind == "exact":
        return current == minimum
    if kind == "upToNextMinor":
        return current[:2] == minimum[:2]
    return current[0] == minimum[0]


def check_offline() -> tuple[dict, int]:
    manifest = parse_manifest()
    pins = load_pins()
    by_url = {normalize_url(pin["location"]): pin for pin in pins}
    problems = []
    for url, dep in manifest.items():
        pin = by_url.get(url)
        if pin is None:
            problems.append({"package": dep["url"], "problem": "missing in Package.resolved"})
            continue
        pinned = parse_version(pin["version"])
        if dep["parsed"] is None or pinned is None:
            problems.append({"package": dep["url"], "problem": f"unparseable version {pin['version']!r}"})
        elif not within_range(pinned, dep["parsed"], dep["kind"]):
            problems.append(
                {
                    "package": dep["url"],
                    "problem": f"{pin['version']} outside {dep['kind']}({dep['minimum']})",
                }
            )
    result = {
        "mode": "check",
        "ok": not problems,
        "manifest": len(manifest),
        "resolved": len(pins),
        "problems": problems,
    }
    return result, 0 if not problems else 1


def check_outdated() -> tuple[dict, int]:
    outdated, unknown, checked = [], [], 0
    for pin in load_pins():
        current = parse_version(pin["version"])
        if current is None:
            continue
        try:
            proc = subprocess.run(
                ["git", "ls-remote", "--tags", "--refs", pin["location"]],
                capture_output=True,
                text=True,
                timeout=TIMEOUT,
                check=True,
            )
        except Exception as exc:
            unknown.append({"package": package_name(pin["location"]), "error": str(exc)})
            continue
        tags = []
        for line in proc.stdout.splitlines():
            if "refs/tags/" not in line:
                continue
            raw = line.split("refs/tags/", 1)[1].strip()
            parsed = parse_version(raw)
            if parsed is not None:
                tags.append((parsed, raw))
        if not tags:
            unknown.append({"package": package_name(pin["location"]), "error": "no semver tags"})
            continue
        checked += 1
        latest, latest_raw = max(tags, key=lambda item: item[0])
        if latest > current:
            outdated.append(
                {
                    "package": package_name(pin["location"]),
                    "current": pin["version"],
                    "latest": latest_raw,
                }
            )
    result = {
        "mode": "outdated",
        "ok": not unknown,
        "checked": checked,
        "outdated": outdated,
        "unknown": unknown,
    }
    return result, 2 if unknown else 0


def osv_query(name: str, version: str) -> list[dict]:
    payload = json.dumps(
        {"package": {"ecosystem": "SwiftURL", "name": name}, "version": version}
    ).encode("utf-8")
    request = urllib.request.Request(
        OSV_URL, data=payload, headers={"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return json.loads(response.read().decode("utf-8")).get("vulns", [])


def check_audit() -> tuple[dict, int]:
    findings, unknown, checked = [], [], 0
    for pin in load_pins():
        version = pin["version"]
        if not version:
            continue
        name = package_name(pin["location"])
        try:
            vulns = osv_query(name, version)
        except Exception as exc:
            unknown.append({"package": name, "version": version, "error": str(exc)})
            continue
        checked += 1
        if vulns:
            findings.append(
                {
                    "package": name,
                    "version": version,
                    "vulns": [
                        {"id": item.get("id"), "summary": item.get("summary", "")}
                        for item in vulns
                    ],
                }
            )
    result = {
        "mode": "audit",
        "ok": not findings and not unknown,
        "checked": checked,
        "findings": findings,
        "unknown": unknown,
    }
    if findings:
        return result, 1
    return result, 2 if unknown else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--outdated", action="store_true", help="list outdated dependencies")
    group.add_argument("--audit", action="store_true", help="query OSV for known vulnerabilities")
    args = parser.parse_args()
    if args.outdated:
        result, code = check_outdated()
    elif args.audit:
        result, code = check_audit()
    else:
        result, code = check_offline()
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return code


if __name__ == "__main__":
    raise SystemExit(main())
