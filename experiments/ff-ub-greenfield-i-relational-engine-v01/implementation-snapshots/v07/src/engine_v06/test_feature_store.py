"""CPU-only synthetic tests for append-only feature-store publication."""
from __future__ import annotations

import sys
import tempfile
import unittest
import importlib.util
from pathlib import Path
from unittest.mock import patch

import numpy as np

_SPEC = importlib.util.spec_from_file_location(
    "native_adapter_v06", Path(__file__).with_name("native_adapter.py"))
if _SPEC is None or _SPEC.loader is None:
    raise ImportError("NATIVE_ADAPTER_V06_SPEC")
native_adapter = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(native_adapter)
FEATURE_DIM = native_adapter.FEATURE_DIM
FeatureStore = native_adapter.FeatureStore


class FakeTokenizer:
    def __call__(self, text: str, **kwargs):
        return {"input_ids": [101, len(text), 102]}


class FakeCuda:
    def is_initialized(self) -> bool:
        return True

    def synchronize(self) -> None:
        return None


class FakeTorch:
    cuda = FakeCuda()


class FeatureStoreTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "features.f32"
        self.runtime = {"tokenizer": FakeTokenizer(), "torch": FakeTorch(), "encoder": object()}
        self.store = FeatureStore(self.runtime, self.path, max_rows=16)

    def tearDown(self) -> None:
        self.store.data.flush()
        self.store.data._mmap.close()
        self.temp.cleanup()

    @staticmethod
    def packets() -> dict[str, dict[str, str]]:
        return {
            f"key-{index}": {"text": f"row {index}", "fact": f"fact {index}",
                             "question": f"question {index}"}
            for index in range(4)
        }

    def test_ids_publish_after_rows_and_next_id_is_read_only(self) -> None:
        packets = self.packets()

        def fake_batch(_tokenizer, _encoder, _packets, _length):
            return np.stack([np.full(FEATURE_DIM, float(i + 1), dtype=np.float32)
                             for i in range(4)])

        with patch.object(native_adapter, "adapter_feature_batch", side_effect=fake_batch):
            feature_ids = self.store.add_packets(packets)
            self.assertEqual(self.store.next_id, 4)
            self.assertEqual(len(self.store.ids), 4)
            self.assertEqual(len(set(feature_ids)), 4)
            for key, feature_id in zip(packets, feature_ids):
                self.assertEqual(float(self.store.data[feature_id, 0]),
                                 float(int(key.rsplit("-", 1)[1]) + 1))
            self.assertEqual(self.store.add_packets(packets), feature_ids)
        self.assertNotIn("torch", sys.modules)

    def test_failed_materialization_does_not_publish_feature_ids(self) -> None:
        with patch.object(native_adapter, "adapter_feature_batch", side_effect=RuntimeError("synthetic stop")):
            with self.assertRaisesRegex(RuntimeError, "synthetic stop"):
                self.store.add_packets(self.packets())
        self.assertEqual(self.store.ids, {})
        self.assertEqual(self.store.next_id, 0)
        self.assertNotIn("torch", sys.modules)


if __name__ == "__main__":
    unittest.main()
