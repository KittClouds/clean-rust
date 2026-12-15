from pathlib import Path
import runpy

import numpy as np


RUNNER = Path(__file__).resolve().parents[1] / "src" / "run_ia01_fit_memory_safe_v03.py"
copy_final_layer_slice = runpy.run_path(str(RUNNER))["copy_final_layer_slice"]


def test_final_layer_slice_matches_all_layer_copy_exactly() -> None:
    layers, tokens, width = 25, 31, 7
    values = np.arange(layers * tokens * width, dtype=np.float32).reshape(
        layers, tokens, width
    )

    for start, end in ((0, 1), (2, 19), (tokens - 1, tokens)):
        legacy = np.array(values[:, start:end, :], copy=True)[-1]
        optimized = copy_final_layer_slice(values, start, end)
        assert optimized.shape == legacy.shape
        assert optimized.dtype == legacy.dtype
        assert np.array_equal(optimized, legacy)
