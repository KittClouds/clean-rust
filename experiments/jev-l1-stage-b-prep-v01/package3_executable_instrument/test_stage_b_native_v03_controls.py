"""Exercise v03 controls with benign local files and CPU-only test children."""

from datetime import datetime, timedelta, timezone
import json
import multiprocessing
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest

import run_stage_b_native_v03 as launch
import stage_b_controls_v03 as controls
from stage_b_job_v03 import child_environment, read_platform_helper, run_job
from stage_b_worker_v03 import cap_gpu, score


DIGEST = "3" * 64
EVENT = "sha256:" + DIGEST


def hold_lock(path, ready, release):
    with controls.flight_lock(path):
        ready.set()
        release.wait(10)


class NativeControlsTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name).resolve()
        self.journal = self.root / "journal.json"

    def test_grant_requires_correct_scope_exact_code_and_pinned_bytes(self):
        program = self.root / "worker.py"
        program.write_text("# synthetic fixture\n", encoding="utf-8")
        grant_path = self.root / "grant.json"
        phase = "BuildDevPanel"
        sids = dict(zip(controls.PHASES, ("builder", "worker", "worker", "scorer")))
        grant = {
            "schema": controls.GRANT_SCHEMAS[phase], "status": "AUTHORIZED",
            "phase": controls.PHASE_LABELS[phase], "flight_id": "fixture", "actor_sid": "builder",
            "library_event": EVENT,
            "expires_utc": (datetime.now(timezone.utc) + timedelta(minutes=10)).isoformat(),
            "admitted_code_sha256s": {"worker.py": controls.sha_file(program)},
        }
        policy = {
            "schema": "jev-l1-stage-b-custody-policy-v03", "flight_root": str(self.root),
            "flight_id": "fixture", "actor_sids": sids, "grants": {},
        }

        def pin():
            grant_path.write_text(json.dumps(grant), encoding="utf-8")
            policy["grants"][phase] = {
                "path": str(grant_path), "sha256": controls.sha_file(grant_path), "library_event": EVENT,
            }

        def verify(sid="builder"):
            return controls.verified_grant(policy, phase, sid, {"worker.py": program})

        pin()
        self.assertEqual(verify()[1], grant)
        with self.assertRaisesRegex(RuntimeError, "Wrong Windows principal"):
            verify("worker")
        grant_path.write_text("{}", encoding="utf-8")
        with self.assertRaisesRegex(RuntimeError, "document drift"):
            verify()
        grant["phase"] = "PREDICT_ONLY"
        pin()
        with self.assertRaisesRegex(RuntimeError, "scope or authority mismatch"):
            verify()
        grant["phase"] = controls.PHASE_LABELS[phase]
        grant["admitted_code_sha256s"] = {}
        pin()
        with self.assertRaisesRegex(RuntimeError, "Incomplete code"):
            verify()

    def test_incomplete_reservation_survives_restart_and_stops_retry(self):
        with controls.flight_lock(self.root):
            controls.reserve(self.journal, "fixture", DIGEST, controls.PHASES[0], DIGEST, allow_initialize=True)
        with controls.flight_lock(self.root):
            with self.assertRaisesRegex(RuntimeError, "requires custody reconciliation"):
                controls.reserve(self.journal, "fixture", DIGEST, controls.PHASES[0], DIGEST, allow_initialize=True)

    def test_only_one_launcher_can_hold_the_flight(self):
        ready, release = multiprocessing.Event(), multiprocessing.Event()
        child = multiprocessing.Process(target=hold_lock, args=(self.root, ready, release))
        child.start()
        try:
            self.assertTrue(ready.wait(10))
            with self.assertRaisesRegex(RuntimeError, "STAGE_B_FLIGHT_BUSY"):
                with controls.flight_lock(self.root):
                    self.fail("Flight lock was acquired by two launchers")
        finally:
            release.set()
            child.join(10)
            if child.is_alive():
                child.terminate()
                child.join()
        self.assertEqual(child.exitcode, 0)

    def test_accounting_shares_caps_and_refuses_changed_flight_binding(self):
        build, first_cpu, _ = controls.reserve(self.journal, "fixture", DIGEST, controls.PHASES[0], DIGEST, allow_initialize=True)
        dev = self.root / "dev"
        dev.mkdir()
        (dev / "fixture.txt").write_bytes(b"fixture")
        report = dict(exit_code=0, stop=None, cpu_ms=23, wall_ms=30)
        self.assertTrue(controls.finish(self.journal, build, report, (dev,)))
        with self.assertRaisesRegex(RuntimeError, "journal identity mismatch"):
            controls.reserve(self.journal, "fixture", "5" * 64, controls.PHASES[1], DIGEST)
        stage, remaining_cpu, remaining_gpu = controls.reserve(
            self.journal, "fixture", DIGEST, controls.PHASES[1], DIGEST
        )
        self.assertEqual(remaining_cpu, first_cpu - 23)
        self.assertEqual(remaining_gpu, controls.GPU_LIMIT_MS)
        report["wall_ms"] = 17
        self.assertTrue(controls.finish(self.journal, stage, report, (dev,)))
        predict, _, remaining_gpu = controls.reserve(self.journal, "fixture", DIGEST, controls.PHASES[2], DIGEST)
        self.assertEqual(remaining_gpu, controls.GPU_LIMIT_MS - 17)
        self.assertEqual(predict["output_bytes"][str(dev)], 7)

    def test_canary_requires_os_denial_against_existing_file(self):
        canary = self.root / "canary.bin"
        with self.assertRaisesRegex(RuntimeError, "inconclusive"):
            controls.require_custody_denial(canary)
        canary.write_bytes(b"synthetic canary")
        controls.require_custody_canary(canary, controls.sha_file(canary))
        with self.assertRaisesRegex(RuntimeError, "can open"):
            controls.require_custody_denial(canary)

        sid = "*" + controls.current_process_sid()
        icacls = str(Path(os.environ["SystemRoot"]) / "System32/icacls.exe")
        subprocess.run([icacls, str(canary), "/deny", sid + ":(RD)"], capture_output=True, check=True)
        try:
            self.assertEqual(controls.require_custody_denial(canary), "OS_ACL_ACCESS_DENIED")
        finally:
            subprocess.run([icacls, str(canary), "/remove:d", sid], capture_output=True, check=True)

    def test_cuda_budget_sets_exact_fraction_and_refuses_low_headroom(self):
        fractions = []
        torch = SimpleNamespace(cuda=SimpleNamespace(
            is_available=lambda: True,
            mem_get_info=lambda _: (8704 << 20, 12 << 30),
            get_device_name=lambda _: "NVIDIA GeForce RTX 3080",
            set_per_process_memory_fraction=lambda fraction, device: fractions.append((fraction, device)),
        ))
        cap_gpu(torch)
        self.assertEqual(fractions, [(2 / 3, 0)])
        torch.cuda.mem_get_info = lambda _: ((8704 << 20) - 1, 12 << 30)
        with self.assertRaisesRegex(RuntimeError, "INSUFFICIENT_VRAM"):
            cap_gpu(torch)
        self.assertEqual(len(fractions), 1)

    def test_scoring_receipt_carries_original_grant_digest(self):
        target = self.root / "synthetic-target.txt"
        target.write_bytes(b"fixture")
        analyzer = SimpleNamespace(
            verify_prediction_seal=lambda _: ({"seal_root_sha256": "seal", "join_table_sha256": "join"}, None, None),
            analyze_sealed_predictions=lambda _seal, _target, _sha, out: out.write_text("{}", encoding="utf-8"),
            independent_replay_verify=lambda *_: {"status": "TEST"},
        )
        grant = dict(library_event=EVENT, prediction_seal_root_sha256="seal", join_table_sha256="join",
                     target_join_sha256=controls.sha_file(target))
        score(analyzer, self.root, self.root / "synthetic-seal.json", target, grant, DIGEST)
        receipt = controls.strict_json((self.root / "analysis-v01/score-phase-receipt-v03.json").read_bytes())
        self.assertEqual(receipt["scoring_grant_sha256"], DIGEST)
        self.assertEqual(receipt["library_event"], EVENT)

    def test_job_collects_real_os_accounting_and_cleans_up_on_timeout(self):
        helper = read_platform_helper(launch.JOB_HELPER)
        python = Path(sys.executable).resolve()
        env = child_environment(python, self.root, False)
        for name, script, timeout, stop in (
            ("ok", "print('fixture')", 5000, None),
            ("timeout", "import time; time.sleep(30)", 350, "WALL_BUDGET"),
            (
                "descendant",
                "import subprocess, sys; subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(30)'])",
                5000, "LIVE_DESCENDANTS_AT_PHASE_EXIT",
            ),
        ):
            folder = self.root / name
            folder.mkdir()
            result = run_job(helper, [python, "-I", "-B", "-c", script], folder, env, 5000, timeout)
            self.assertEqual(result["stop"], stop)
            self.assertEqual(result["active_at_exit"], 0)
            self.assertGreaterEqual(result["processes"], 1)
            if stop is None:
                self.assertEqual(result["exit_code"], 0)
                self.assertIn("fixture", (folder / "child.log").read_text())
            if name == "descendant":
                self.assertGreaterEqual(result["processes"], 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
