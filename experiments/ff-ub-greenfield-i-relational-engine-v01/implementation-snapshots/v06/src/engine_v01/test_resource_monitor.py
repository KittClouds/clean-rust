"""CPU-only smoke tests for the Windows process resource monitor."""
from __future__ import annotations

import unittest
import sys

from resource_monitor import ProcessMonitor, _memory_counters


class ResourceMonitorTests(unittest.TestCase):
    def test_typed_process_memory_query_returns_consistent_values(self) -> None:
        current, peak = _memory_counters()
        self.assertGreater(current, 0)
        self.assertGreaterEqual(peak, current)

    def test_monitor_samples_and_closes_without_cuda(self) -> None:
        self.assertNotIn("torch", sys.modules)
        monitor = ProcessMonitor(working_set_limit_bytes=1 << 40, cpu_limit_seconds=30.0,
                                interval_seconds=0.01)
        monitor.start()
        result = monitor.stop()
        self.assertEqual(result["status"], "PASS")
        self.assertGreaterEqual(result["sample_count"], 2)
        self.assertEqual(result["monitored_process_count"], 1)
        self.assertEqual(result["live_child_processes"], 0)


if __name__ == "__main__":
    unittest.main()
