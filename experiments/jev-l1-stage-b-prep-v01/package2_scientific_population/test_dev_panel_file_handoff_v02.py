"""Check the panel filename handoff without loading Torch or constructing a panel."""

import ast
import re
import tempfile
import unittest
from pathlib import Path
from types import CodeType


PACKAGE = Path(__file__).resolve().parent
PREDICTOR = PACKAGE.parent / "package3_executable_instrument/run_stage_b_native_v01.py"
PANEL_TEXT_FILENAME = re.compile(r"dev-panel-[a-z-]*texts[a-z-]*-v01\.jsonl")


def filename_guard(source_path: Path, function_name: str) -> CodeType:
    """Compile only the directory guard, before any model or feature work."""
    source = ast.parse(source_path.read_bytes(), filename=str(source_path))
    function = next(
        node
        for node in source.body
        if isinstance(node, ast.FunctionDef) and node.name == function_name
    )
    guard = next(
        node
        for node in function.body
        if isinstance(node, ast.For)
        and isinstance(node.iter, ast.Call)
        and isinstance(node.iter.func, ast.Attribute)
        and node.iter.func.attr == "rglob"
    )
    return compile(ast.Module(body=[guard], type_ignores=[]), str(source_path), "exec")


class DevPanelFilenameHandoffTests(unittest.TestCase):
    def test_panel_text_passes_both_guards_and_scoring_targets_are_refused(self):
        generator = PACKAGE / "generator-dev-v02/src/main.rs"
        extractor = PACKAGE / "extract_stage_b_dev_features_v02.py"
        generator_names = PANEL_TEXT_FILENAME.findall(generator.read_text(encoding="utf-8"))
        extractor_name, = PANEL_TEXT_FILENAME.findall(extractor.read_text(encoding="utf-8"))
        self.assertEqual(generator_names, [extractor_name, extractor_name])

        guards = (
            filename_guard(extractor, "extract_and_seal"),
            filename_guard(PREDICTOR, "verify_target_free_dev_inputs"),
        )
        with tempfile.TemporaryDirectory() as scratch:
            panel = Path(scratch)
            (panel / extractor_name).write_text('{"text":"fixture"}\n', encoding="utf-8")
            for guard in guards:
                exec(guard, {"dev_manifest_dir": panel})

            nested = panel / "nested"
            nested.mkdir()
            (nested / "dev-panel-targets-v01.jsonl").touch()
            for guard in guards:
                with self.assertRaisesRegex(RuntimeError, "^EARLY_TARGET_ACCESS:"):
                    exec(guard, {"dev_manifest_dir": panel})


if __name__ == "__main__":
    unittest.main()
