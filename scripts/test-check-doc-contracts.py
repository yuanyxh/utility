#!/usr/bin/env python3
"""Regression tests for documentation count contracts."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "check-doc-contracts.py"


def _load_module():
    spec = importlib.util.spec_from_file_location("check_doc_contracts", SCRIPT)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load check-doc-contracts.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class DocContractTests(unittest.TestCase):
    def test_repository_docs_match_contracts(self) -> None:
        module = _load_module()
        self.assertEqual(module.check_docs(ROOT), [])

    def test_stale_prompt_and_group_counts_report_line(self) -> None:
        module = _load_module()
        expected = {
            "prompts": 25,
            "groups": 6,
            "contracts": 17,
            "generators": 8,
            "schema": 10,
            "channels": 8,
        }
        text = "# Fixture\n\n旧文档：24 个提示词、5 个分组。\n"
        violations = module.scan_text("README.zh.md", text, expected)
        self.assertIn(
            "README.zh.md:3: prompts count 24 != contract 25", violations
        )
        self.assertIn(
            "README.zh.md:3: groups count 5 != contract 6", violations
        )

    def test_stale_counts_in_temp_tree_fail(self) -> None:
        module = _load_module()
        expected, problems = module.load_expected(ROOT)
        self.assertEqual(problems, [])
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            doc = root / "README.md"
            doc.write_text("24 prompts in 5 groups, 16 contracts, 7 generators\n", encoding="utf-8")
            violations = module.check_docs(
                root, expected=expected, files=("README.md",)
            )
        self.assertTrue(any(v.startswith("README.md:1:") for v in violations))
        joined = "\n".join(violations)
        for kind in ("prompts", "groups", "contracts", "generators"):
            self.assertIn(kind, joined)

    def test_missing_managed_doc_fails(self) -> None:
        module = _load_module()
        expected, _ = module.load_expected(ROOT)
        with tempfile.TemporaryDirectory() as tmp:
            violations = module.check_docs(
                Path(tmp), expected=expected, files=("README.md",)
            )
        self.assertIn("README.md: missing managed doc", violations)


if __name__ == "__main__":
    unittest.main()
