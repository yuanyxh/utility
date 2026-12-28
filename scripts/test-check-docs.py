#!/usr/bin/env python3
"""Regression tests for the human-doc internal-field check."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("check_docs", ROOT / "scripts" / "check-docs.py")
assert SPEC and SPEC.loader
check_docs = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check_docs)


class CheckDocsInternalFieldsTest(unittest.TestCase):
    def test_rejects_internal_field(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "guide.md"
            path.write_text("说明 `input_preview` 与 `cleared_rows`。", encoding="utf-8")
            allowed = check_docs.allowed_snake_identifiers()
            # bypass relative_to(ROOT) by calling regex logic via a fake relative path
            orig = check_docs.ROOT
            check_docs.ROOT = Path(tmp)
            try:
                violations = check_docs.check_internal_fields(path, allowed)
            finally:
                check_docs.ROOT = orig
            self.assertEqual(len(violations), 2)
            self.assertIn("input_preview", violations[0])

    def test_rejects_response_field_list(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "guide.md"
            path.write_text("响应包含 `running`、`done`、`total` 与 `error`。", encoding="utf-8")
            allowed = check_docs.allowed_snake_identifiers()
            orig = check_docs.ROOT
            check_docs.ROOT = Path(tmp)
            try:
                violations = check_docs.check_internal_fields(path, allowed)
            finally:
                check_docs.ROOT = orig
            self.assertEqual(len(violations), 1)
            self.assertIn("response/status field list", violations[0])

    def test_allows_public_identifiers(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "guide.md"
            path.write_text(
                "调用 `service_send`，传 `reply_to`；配置 `mcp.enabled`，引用 `quality_score`；"
                "规则可配置 `allowed_write_prefixes` 与 `has_option`。",
                encoding="utf-8",
            )
            allowed = check_docs.allowed_snake_identifiers()
            orig = check_docs.ROOT
            check_docs.ROOT = Path(tmp)
            try:
                violations = check_docs.check_internal_fields(path, allowed)
            finally:
                check_docs.ROOT = orig
            self.assertEqual(violations, [])


if __name__ == "__main__":
    unittest.main()
