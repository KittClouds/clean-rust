"""Unit tests proving Windows Job Object confinement (tree kill, process cap, memory cap)."""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import json
from pathlib import Path
import sys
import tempfile
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_confined_job as confined


PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
STILL_ACTIVE = 259

kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
kernel32.OpenProcess.restype = wintypes.HANDLE
kernel32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
kernel32.GetExitCodeProcess.restype = wintypes.BOOL
kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
kernel32.CloseHandle.restype = wintypes.BOOL


def is_pid_alive(pid: int) -> bool:
    handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not handle:
        return False
    try:
        code = wintypes.DWORD(0)
        if not kernel32.GetExitCodeProcess(handle, ctypes.byref(code)):
            return False
        return code.value == STILL_ACTIVE
    finally:
        kernel32.CloseHandle(handle)


class ConfinedJobTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="e012-job-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()

    def test_normal_command_records_accounting_and_log(self):
        log_path = self.root / "ok.log"
        receipt = confined.run_confined(
            [sys.executable, "-I", "-c", "print('confined-ok')"],
            cwd=self.root,
            timeout_seconds=15,
            max_processes=16,
            max_job_memory_mb=512,
            log_path=log_path,
        )
        self.assertEqual(receipt["exit_code"], 0)
        self.assertFalse(receipt["timed_out"])
        self.assertGreaterEqual(receipt["accounting"]["total_processes"], 1)
        self.assertEqual(receipt["accounting"]["active_processes_after_cleanup"], 0)
        self.assertGreater(receipt["accounting"]["peak_job_memory_bytes"], 0)
        self.assertIn("confined-ok", log_path.read_text(encoding="utf-8"))

    def test_timeout_kills_parent_and_grandchild_process_tree(self):
        pid_file = self.root / "grandchild.pid"
        spawner = self.root / "spawn_tree.py"
        spawner.write_text(
            "import subprocess, sys, time\n"
            f"p = subprocess.Popen([sys.executable, '-I', '-c', 'import time; time.sleep(60)'])\n"
            f"open({str(pid_file)!r}, 'w').write(str(p.pid))\n"
            "time.sleep(60)\n",
            encoding="utf-8",
        )
        receipt = confined.run_confined(
            [sys.executable, "-I", str(spawner)],
            cwd=self.root,
            timeout_seconds=1.5,
            max_processes=16,
            max_job_memory_mb=512,
        )
        self.assertTrue(receipt["timed_out"])
        self.assertEqual(receipt["exit_code"], 124)
        self.assertEqual(receipt["accounting"]["active_processes_after_cleanup"], 0)
        self.assertGreaterEqual(receipt["accounting"]["total_processes"], 2)
        grandchild_pid = int(pid_file.read_text(encoding="utf-8").strip())
        # Give OS a tiny moment if needed; handle should already be terminated.
        time.sleep(0.1)
        self.assertFalse(is_pid_alive(grandchild_pid), f"grandchild PID {grandchild_pid} survived job kill")

    def test_detached_grandchild_killed_even_when_parent_exits_zero(self):
        pid_file = self.root / "orphan.pid"
        spawner = self.root / "spawn_orphan.py"
        spawner.write_text(
            "import subprocess, sys\n"
            "p = subprocess.Popen([sys.executable, '-I', '-c', 'import time; time.sleep(60)'])\n"
            f"open({str(pid_file)!r}, 'w').write(str(p.pid))\n",
            encoding="utf-8",
        )
        receipt = confined.run_confined(
            [sys.executable, "-I", str(spawner)],
            cwd=self.root,
            timeout_seconds=10,
            max_processes=16,
            max_job_memory_mb=512,
        )
        self.assertEqual(receipt["exit_code"], 0)
        self.assertFalse(receipt["timed_out"])
        self.assertEqual(receipt["accounting"]["active_processes_after_cleanup"], 0)
        orphan_pid = int(pid_file.read_text(encoding="utf-8").strip())
        time.sleep(0.1)
        self.assertFalse(is_pid_alive(orphan_pid), f"detached orphan PID {orphan_pid} survived job cleanup")

    def test_active_process_limit_blocks_excess_spawn(self):
        child = self.root / "try_spawn.py"
        child.write_text(
            "import subprocess, sys\n"
            "try:\n"
            "    subprocess.run([sys.executable, '-I', '-c', 'pass'], check=True)\n"
            "except OSError as exc:\n"
            "    print(f'BLOCKED:{exc.winerror}')\n"
            "    raise SystemExit(42)\n"
            "raise SystemExit(0)\n",
            encoding="utf-8",
        )
        log_path = self.root / "proc_cap.log"
        receipt = confined.run_confined(
            [sys.executable, "-I", str(child)],
            cwd=self.root,
            timeout_seconds=10,
            max_processes=1,
            max_job_memory_mb=512,
            log_path=log_path,
        )
        self.assertEqual(receipt["exit_code"], 42)
        self.assertIn("BLOCKED:", log_path.read_text(encoding="utf-8"))

    def test_job_memory_limit_blocks_excess_allocation(self):
        alloc = self.root / "try_alloc.py"
        alloc.write_text(
            "try:\n"
            "    _buf = bytearray(256 * 1024 * 1024)\n"
            "except MemoryError:\n"
            "    print('MEM_BLOCKED')\n"
            "    raise SystemExit(43)\n"
            "raise SystemExit(0)\n",
            encoding="utf-8",
        )
        log_path = self.root / "mem_cap.log"
        receipt = confined.run_confined(
            [sys.executable, "-I", str(alloc)],
            cwd=self.root,
            timeout_seconds=10,
            max_processes=8,
            max_job_memory_mb=64,
            log_path=log_path,
        )
        # Either Python catches MemoryError (exit 43) or OS terminates allocation with non-zero exit.
        self.assertNotEqual(receipt["exit_code"], 0)
        if receipt["exit_code"] == 43:
            self.assertIn("MEM_BLOCKED", log_path.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
