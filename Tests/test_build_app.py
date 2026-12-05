import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("build_app", Path(__file__).parents[1] / "tools" / "build_app.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class KeyFileTests(unittest.TestCase):
    def test_reads_only_enabled_keys_without_executing_shell(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / ".env"
            marker = Path(directory) / "executed"
            path.write_text(f"OPENAI_API_KEY='sk-example'\nCONTEXT_DEV_API_KEY=ctx-example\nRUNWARE_API_KEY=unused\nUNRELATED=$(touch {marker})\n")
            self.assertEqual(module.read_keys(path), {"OPENAI_API_KEY": "sk-example", "CONTEXT_DEV_API_KEY": "ctx-example"})
            self.assertFalse(marker.exists())

    def test_refuses_placeholder_or_missing_values(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / ".env"
            path.write_text("OPENAI_API_KEY=$(MISSING)\nCONTEXT_DEV_API_KEY=ctx-example\n")
            with self.assertRaises(ValueError):
                module.read_keys(path)
            path.write_text("OPENAI_API_KEY=sk-example\n")
            with self.assertRaises(ValueError):
                module.read_keys(path)

    def test_seed_keeps_complete_lines_and_rejects_keys(self):
        keys = {"OPENAI_API_KEY": "sk-example"}
        data = b'{"url":"https://example.com/a"}\n{"partial":'
        self.assertEqual(module.seed_bytes(data, keys), b'{"url":"https://example.com/a"}\n')
        with self.assertRaises(ValueError):
            module.seed_bytes(b'{"secret":"sk-example"}\n', keys)
        with self.assertRaises(ValueError):
            module.seed_bytes(b'broken\n{}\n', keys)

    def test_redacts_both_keys_from_build_output(self):
        self.assertEqual(module.redact("a sk-example b ctx-example", {"OPENAI_API_KEY": "sk-example", "CONTEXT_DEV_API_KEY": "ctx-example"}), "a [REDACTED] b [REDACTED]")


if __name__ == "__main__":
    unittest.main()
