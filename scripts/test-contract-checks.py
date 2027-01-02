#!/usr/bin/env python3
"""Regression tests for observability contract tamper detection."""

from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any, Callable

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

import contract_checks as checks  # noqa: E402

SRC = ROOT / "Sources" / "Gateway"


class ObservabilityTamperTests(unittest.TestCase):
    def _check(
        self, mutate: Callable[[dict[str, Any], dict[str, Any]], None]
    ) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)
            for path in SRC.glob("*.json"):
                shutil.copy(path, target / path.name)
            observability = json.loads(
                (target / "observability.json").read_text(encoding="utf-8")
            )
            conventions = json.loads(
                (target / "conventions.json").read_text(encoding="utf-8")
            )
            mutate(observability, conventions)
            (target / "observability.json").write_text(
                json.dumps(observability), encoding="utf-8"
            )
            (target / "conventions.json").write_text(
                json.dumps(conventions), encoding="utf-8"
            )
            return checks.check_observability(
                target / "observability.json",
                target / "conventions.json",
                target / "memory.json",
                target / "proxy.json",
                target / "quality.json",
                target / "graph-protocol.json",
                target / "summarize.json",
            )

    def test_controlled_event_forbidden_field(self) -> None:
        def mutate(observability: dict[str, Any], _conventions: dict[str, Any]) -> None:
            observability["events"]["token_proxy"]["first_request_body"][
                "required_fields"
            ].append("content")

        problems = self._check(mutate)
        self.assertTrue(
            any("forbidden field outside controlled_fields" in p for p in problems)
        )

    def test_missing_conventions_logging_event(self) -> None:
        def mutate(_observability: dict[str, Any], conventions: dict[str, Any]) -> None:
            conventions["logging"]["fields"].pop("error_log")

        problems = self._check(mutate)
        self.assertTrue(any("conventions_logging_events" in p for p in problems))

    def test_ghost_events_channel(self) -> None:
        def mutate(observability: dict[str, Any], _conventions: dict[str, Any]) -> None:
            observability["events"]["ghost"] = {"ghost_event": {}}

        problems = self._check(mutate)
        self.assertTrue(any("events channels differ" in p for p in problems))

    def test_duplicate_channel_event(self) -> None:
        def mutate(observability: dict[str, Any], _conventions: dict[str, Any]) -> None:
            observability["channels"]["quality"]["events"].append("quality_score")

        problems = self._check(mutate)
        self.assertTrue(any("duplicate events" in p for p in problems))

    def test_legacy_field_drift(self) -> None:
        def mutate(_observability: dict[str, Any], conventions: dict[str, Any]) -> None:
            conventions["logging"]["fields"]["tool_call"].append("bogus")

        problems = self._check(mutate)
        self.assertTrue(any("tool_call differs" in p for p in problems))


class PromptGroupTamperTests(unittest.TestCase):
    def _prompts_dir(self) -> Path:
        return checks.SIBLING_REPO / "src" / "agent_gateway" / "prompts"

    def _check(self, mutate: Callable[[dict[str, Any]], None]) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            contract = json.loads((SRC / "prompts.json").read_text(encoding="utf-8"))
            mutate(contract)
            path = Path(tmp) / "prompts.json"
            path.write_text(json.dumps(contract), encoding="utf-8")
            return checks.check_prompts(path, self._prompts_dir())

    def test_missing_group_metadata(self) -> None:
        def mutate(contract: dict[str, Any]) -> None:
            contract.pop("group_metadata", None)

        problems = self._check(mutate)
        self.assertTrue(any("group_metadata missing" in p for p in problems))

    def test_runtime_drift_against_generated_groups(self) -> None:
        def mutate(contract: dict[str, Any]) -> None:
            contract["group_metadata"][0]["runtime"] = "gateway"

        problems = self._check(mutate)
        self.assertTrue(any("order/runtime" in p for p in problems))

    def test_missing_contract_groups_list(self) -> None:
        def mutate(contract: dict[str, Any]) -> None:
            contract.pop("groups", None)

        problems = self._check(mutate)
        self.assertTrue(any("groups missing or not list" in p for p in problems))

    def test_duplicate_generated_group_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            groups = Path(tmp) / "PromptGroups.generated.swift"
            line = '        PromptGroup(id: "translation", order: 10, runtime: .swift),'
            groups.write_text(f"{line}\n{line}\n", encoding="utf-8")
            problems = checks.check_prompts(
                SRC / "prompts.json", self._prompts_dir(), groups_path=groups
            )
        self.assertTrue(any("duplicate group translation" in p for p in problems))


class GraphLanguageContractTests(unittest.TestCase):
    def _check(
        self,
        mutate: Callable[[dict[str, Any], dict[str, Any]], None],
    ) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)
            contract = json.loads((SRC / "graph.json").read_text(encoding="utf-8"))
            protocol = json.loads(
                (SRC / "graph-protocol.json").read_text(encoding="utf-8")
            )
            mutate(contract, protocol)
            (target / "graph.json").write_text(
                json.dumps(contract), encoding="utf-8"
            )
            (target / "graph-protocol.json").write_text(
                json.dumps(protocol), encoding="utf-8"
            )
            return checks.check_graph(target / "graph.json")

    def test_current_contract_passes(self) -> None:
        problems = self._check(lambda _contract, _protocol: None)
        self.assertEqual(problems, [])

    def test_missing_languages(self) -> None:
        def mutate(contract: dict[str, Any], _protocol: dict[str, Any]) -> None:
            contract.pop("languages", None)

        problems = self._check(mutate)
        self.assertTrue(any("languages missing" in p for p in problems))

    def test_duplicate_languages(self) -> None:
        def mutate(contract: dict[str, Any], _protocol: dict[str, Any]) -> None:
            contract["languages"].append(contract["languages"][0])

        problems = self._check(mutate)
        self.assertTrue(any("duplicates" in p for p in problems))

    def test_gateway_builtin_drift(self) -> None:
        if not (
            checks.SIBLING_REPO
            / "src/agent_gateway/services/graph/constants.py"
        ).is_file():
            self.skipTest("sibling gateway repo unavailable")

        def mutate(contract: dict[str, Any], _protocol: dict[str, Any]) -> None:
            contract["languages"] = ["python"]
            for key, value in contract["extensions"].items():
                if value != "python":
                    contract["extensions"][key] = "python"

        problems = self._check(mutate)
        self.assertTrue(any("gateway builtin" in p for p in problems))

    def test_protocol_languages_drift(self) -> None:
        def mutate(_contract: dict[str, Any], protocol: dict[str, Any]) -> None:
            protocol["engine"]["languages"].append("rust")

        problems = self._check(mutate)
        self.assertTrue(any("engine.languages" in p for p in problems))


if __name__ == "__main__":
    unittest.main()
