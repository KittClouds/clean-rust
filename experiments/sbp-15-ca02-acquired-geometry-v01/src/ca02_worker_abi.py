"""CA-2 Stage 0 Stateful Worker / Evaluator Boundary & Serialized Wire ABI.

Strictly isolated from ground-truth targets or Evaluator RNG streams:
- ObservationWire and AcquiredBridgeWire serialize/deserialize via canonical JSON bytes + SHA-256 checksum.
- LearnerWorker holds only committed acquired coefficients, admitted observations, admitted bridges,
  and its own retention probes (never target truth or another learner's un-transmitted internals).
- Also supports running as an isolated child OS process (--ipc-worker) over stdin/stdout JSON lines.
"""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import copy
import hashlib
import json
import math
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

import numpy as np

from ca02_common import (
    RCOND_FIXED,
    canonical_json_bytes,
    enforce_below_normal_priority,
    norm_project_sqrt_d,
    query_process_memory,
    ridge_solve_right,
    sha256_bytes,
    svd_solve_right,
    tsvd_solve_right,
)

WIRE_SCHEMA_VERSION = "ca02-wire-v1.0"
VALID_ROLES = {"A", "B"}
VALID_OBS_KINDS = {"direct", "composite", "audit_direct"}


def encode_observation_wire(
    event_id: str,
    source_id: str,
    role: str,
    target_id: str,
    generation: int,
    authority_seq: int,
    kind: str,
    X: np.ndarray,
    Y: np.ndarray,
    delivery_time: float,
    noise_declared_sigma: Optional[float],
    noise_model: str = "isotropic_gaussian",
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "observation",
        "event_id": str(event_id),
        "source_id": str(source_id),
        "role": str(role),
        "target_id": str(target_id),
        "generation": int(generation),
        "authority_seq": int(authority_seq),
        "kind": str(kind),
        "delivery_time": float(delivery_time),
        "d": int(Y.shape[0]),
        "n": int(X.shape[1]),
        "x_rows": int(X.shape[0]),
        "X": X.tolist(),
        "Y": Y.tolist(),
        "noise_declared_sigma": None if noise_declared_sigma is None else float(noise_declared_sigma),
        "noise_model": str(noise_model),
    }
    envelope = dict(core)
    envelope["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(envelope)


def encode_bridge_wire(
    bridge_id: str,
    donor_role: str,
    donor_id: str,
    target_id: str,
    version: int,
    generation: int,
    dependency_ids: List[str],
    coeff_matrix: np.ndarray,
    uncertainty_record: Dict[str, Any],
    domain_info: Dict[str, Any],
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "acquired_bridge",
        "bridge_id": str(bridge_id),
        "donor_role": str(donor_role),
        "donor_id": str(donor_id),
        "target_id": str(target_id),
        "version": int(version),
        "generation": int(generation),
        "dependency_ids": [str(x) for x in dependency_ids],
        "shape": [int(coeff_matrix.shape[0]), int(coeff_matrix.shape[1])],
        "coeff_matrix": coeff_matrix.tolist(),
        "uncertainty_record": uncertainty_record,
        "domain_info": domain_info,
    }
    envelope = dict(core)
    envelope["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(envelope)


class LearnerWorker:
    """Stateful learner worker (Role A or Role B) communicating exclusively via wire bytes."""

    def __init__(self, role: str, d: int, max_generation: int = 0) -> None:
        if role not in VALID_ROLES:
            raise ValueError(f"Invalid role: {role}")
        self.role = role
        self.d = int(d)
        self.max_generation = int(max_generation)
        self.public_norm_guarantee = math.sqrt(float(self.d))
        self.own_commits: Dict[str, Dict[str, Any]] = {}
        self.admitted_observations: Dict[str, Dict[str, Any]] = {}
        self.admitted_bridges: Dict[str, Dict[str, Any]] = {}
        self.seen_event_ids: set[str] = set()
        self.max_authority_seq_by_source: Dict[str, int] = {}
        self.max_bridge_version_by_target: Dict[str, int] = {}
        self.prior_probes: Dict[str, Dict[str, Any]] = {}
        self.donor_channel_enabled: bool = True
        self.donor_archive_enabled: bool = True
        self.counters: Dict[str, int] = {
            "bytes_in": 0,
            "bytes_out": 0,
            "obs_accepted": 0,
            "obs_rejected": 0,
            "obs_noop": 0,
            "bridge_accepted": 0,
            "bridge_rejected": 0,
            "fits_committed": 0,
            "fits_rejected": 0,
            "donor_access_denied": 0,
            "retention_checks_passed": 0,
            "retention_checks_failed": 0,
        }
        self._donor_pull_callback: Optional[Callable[[str], bytes]] = None

    def attach_donor_pull_callback(self, fn: Optional[Callable[[str], bytes]]) -> None:
        self._donor_pull_callback = fn

    def set_donor_channel(self, enabled: bool, archive_enabled: bool = True) -> None:
        self.donor_channel_enabled = bool(enabled)
        self.donor_archive_enabled = bool(archive_enabled)

    def advance_generation(self, new_gen: int) -> None:
        if new_gen < self.max_generation:
            raise ValueError("Cannot regress worker generation")
        self.max_generation = int(new_gen)

    def snapshot_hash(self) -> str:
        state = {
            "role": self.role,
            "d": self.d,
            "max_generation": self.max_generation,
            "own_commits": {
                k: {
                    "coeff_matrix": v["coeff_matrix"].tolist(),
                    "status": v["status"],
                    "dependency_ids": v["dependency_ids"],
                }
                for k, v in sorted(self.own_commits.items())
            },
            "admitted_observations": sorted(self.admitted_observations.keys()),
            "admitted_bridges": {
                k: v["checksum_sha256"] for k, v in sorted(self.admitted_bridges.items())
            },
            "max_authority_seq_by_source": self.max_authority_seq_by_source,
            "max_bridge_version_by_target": self.max_bridge_version_by_target,
        }
        return sha256_bytes(canonical_json_bytes(state))

    def _reject_obs(self, code: str, pre_hash: str) -> Dict[str, Any]:
        self.counters["obs_rejected"] += 1
        return {
            "accepted": False,
            "code": code,
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
            "state_unchanged": (pre_hash == self.snapshot_hash()),
        }

    def ingest_observation_bytes(self, raw_bytes: bytes) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if not isinstance(raw_bytes, (bytes, bytearray)):
            return self._reject_obs("MALFORMED_NOT_BYTES", pre_hash)
        self.counters["bytes_in"] += len(raw_bytes)
        try:
            env = json.loads(raw_bytes.decode("utf-8"))
        except Exception:
            return self._reject_obs("MALFORMED_JSON", pre_hash)
        required = {
            "schema_version",
            "msg_type",
            "event_id",
            "source_id",
            "role",
            "target_id",
            "generation",
            "authority_seq",
            "kind",
            "delivery_time",
            "d",
            "n",
            "x_rows",
            "X",
            "Y",
            "checksum_sha256",
        }
        if not isinstance(env, dict) or not required.issubset(env.keys()):
            return self._reject_obs("MALFORMED_MISSING_FIELDS", pre_hash)
        if env["msg_type"] != "observation" or env["schema_version"] != WIRE_SCHEMA_VERSION:
            return self._reject_obs("MALFORMED_SCHEMA", pre_hash)
        claimed_sum = env["checksum_sha256"]
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        actual_sum = sha256_bytes(canonical_json_bytes(core))
        if claimed_sum != actual_sum:
            return self._reject_obs("BAD_CHECKSUM", pre_hash)
        if env["role"] != self.role:
            return self._reject_obs("WRONG_ROLE", pre_hash)
        if env["kind"] not in VALID_OBS_KINDS:
            return self._reject_obs("MALFORMED_KIND", pre_hash)
        if int(env["generation"]) > self.max_generation:
            return self._reject_obs("FUTURE_GENERATION_REJECTED", pre_hash)
        event_id = str(env["event_id"])
        if event_id in self.seen_event_ids:
            return self._reject_obs("DUPLICATE_EVENT_ID", pre_hash)
        src = str(env["source_id"])
        seq = int(env["authority_seq"])
        prev_seq = self.max_authority_seq_by_source.get(src, -1)
        if seq <= prev_seq:
            return self._reject_obs("OBSOLETE_AUTHORITY_SEQ", pre_hash)
        try:
            X = np.asarray(env["X"], dtype=np.float64)
            Y = np.asarray(env["Y"], dtype=np.float64)
        except Exception:
            return self._reject_obs("MALFORMED_ARRAYS", pre_hash)
        if X.ndim != 2 or Y.ndim != 2 or Y.shape[0] != self.d or X.shape[0] != self.d:
            return self._reject_obs("DIM_MISMATCH", pre_hash)
        if X.shape[1] != Y.shape[1]:
            return self._reject_obs("COL_COUNT_MISMATCH", pre_hash)
        if not (np.all(np.isfinite(X)) and np.all(np.isfinite(Y))):
            return self._reject_obs("NONFINITE_DATA", pre_hash)
        if X.shape[1] == 0:
            # Valid empty/noop envelope advances sequence without altering numerical maps
            self.seen_event_ids.add(event_id)
            self.max_authority_seq_by_source[src] = seq
            self.counters["obs_noop"] += 1
            return {
                "accepted": True,
                "noop": True,
                "code": "VALID_NOOP",
                "pre_hash": pre_hash,
                "post_hash": self.snapshot_hash(),
                "numeric_maps_unchanged": True,
            }
        self.seen_event_ids.add(event_id)
        self.max_authority_seq_by_source[src] = seq
        self.admitted_observations[event_id] = {
            "event_id": event_id,
            "source_id": src,
            "target_id": str(env["target_id"]),
            "generation": int(env["generation"]),
            "authority_seq": seq,
            "kind": str(env["kind"]),
            "X": X,
            "Y": Y,
            "noise_declared_sigma": env.get("noise_declared_sigma"),
            "noise_model": env.get("noise_model", "isotropic_gaussian"),
            "byte_len": len(raw_bytes),
        }
        self.counters["obs_accepted"] += 1
        return {
            "accepted": True,
            "noop": False,
            "code": "ADMITTED",
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
            "byte_len": len(raw_bytes),
        }

    def _reject_bridge(self, code: str, pre_hash: str) -> Dict[str, Any]:
        self.counters["bridge_rejected"] += 1
        return {
            "accepted": False,
            "code": code,
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
            "state_unchanged": (pre_hash == self.snapshot_hash()),
        }

    def admit_bridge_bytes(self, raw_bytes: bytes) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if not self.donor_channel_enabled:
            self.counters["donor_access_denied"] += 1
            return self._reject_bridge("ACCESS_DENIED_DONOR_OFF", pre_hash)
        if not isinstance(raw_bytes, (bytes, bytearray)):
            return self._reject_bridge("MALFORMED_NOT_BYTES", pre_hash)
        self.counters["bytes_in"] += len(raw_bytes)
        try:
            env = json.loads(raw_bytes.decode("utf-8"))
        except Exception:
            return self._reject_bridge("MALFORMED_JSON", pre_hash)
        required = {
            "schema_version",
            "msg_type",
            "bridge_id",
            "donor_role",
            "donor_id",
            "target_id",
            "version",
            "generation",
            "dependency_ids",
            "shape",
            "coeff_matrix",
            "uncertainty_record",
            "domain_info",
            "checksum_sha256",
        }
        if not isinstance(env, dict) or not required.issubset(env.keys()):
            return self._reject_bridge("MALFORMED_MISSING_FIELDS", pre_hash)
        if env["msg_type"] != "acquired_bridge" or env["schema_version"] != WIRE_SCHEMA_VERSION:
            return self._reject_bridge("MALFORMED_SCHEMA", pre_hash)
        claimed_sum = env["checksum_sha256"]
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if claimed_sum != sha256_bytes(canonical_json_bytes(core)):
            return self._reject_bridge("BAD_CHECKSUM", pre_hash)
        if env["donor_role"] == self.role:
            return self._reject_bridge("INVALID_SELF_BRIDGE_ROLE", pre_hash)
        if int(env["generation"]) > self.max_generation:
            return self._reject_bridge("FUTURE_GENERATION_REJECTED", pre_hash)
        target_id = str(env["target_id"])
        ver = int(env["version"])
        prev_ver = self.max_bridge_version_by_target.get(target_id, -1)
        if ver <= prev_ver:
            return self._reject_bridge("OBSOLETE_OR_DUPLICATE_BRIDGE_VERSION", pre_hash)
        try:
            H = np.asarray(env["coeff_matrix"], dtype=np.float64)
        except Exception:
            return self._reject_bridge("MALFORMED_MATRIX", pre_hash)
        if H.shape != (self.d, self.d) or not np.all(np.isfinite(H)):
            return self._reject_bridge("INVALID_MATRIX_SHAPE_OR_NONFINITE", pre_hash)
        self.max_bridge_version_by_target[target_id] = ver
        self.admitted_bridges[target_id] = {
            "bridge_id": str(env["bridge_id"]),
            "donor_role": str(env["donor_role"]),
            "donor_id": str(env["donor_id"]),
            "target_id": target_id,
            "version": ver,
            "generation": int(env["generation"]),
            "dependency_ids": list(env["dependency_ids"]),
            "coeff_matrix": H,
            "uncertainty_record": copy.deepcopy(env["uncertainty_record"]),
            "domain_info": copy.deepcopy(env["domain_info"]),
            "checksum_sha256": claimed_sum,
            "byte_len": len(raw_bytes),
        }
        self.counters["bridge_accepted"] += 1
        return {
            "accepted": True,
            "code": "BRIDGE_ADMITTED",
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
            "byte_len": len(raw_bytes),
        }

    def remove_bridge(self, target_id: str) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        existed = target_id in self.admitted_bridges
        if existed:
            del self.admitted_bridges[target_id]
        return {"removed": existed, "pre_hash": pre_hash, "post_hash": self.snapshot_hash()}

    def request_donor_bridge_pull(self, target_id: str) -> Dict[str, Any]:
        if not self.donor_channel_enabled or not self.donor_archive_enabled or self._donor_pull_callback is None:
            self.counters["donor_access_denied"] += 1
            return {"ok": False, "code": "ACCESS_DENIED"}
        try:
            raw = self._donor_pull_callback(target_id)
        except PermissionError:
            self.counters["donor_access_denied"] += 1
            return {"ok": False, "code": "ACCESS_DENIED"}
        return self.admit_bridge_bytes(raw)

    def _register_retention_probe(self, target_id: str, coeff: np.ndarray) -> None:
        """Stores a deterministic probe output hash on own newly committed function."""
        rng = np.random.Generator(np.random.PCG64(int.from_bytes(
            hashlib.sha256(f"ret_{self.role}_{target_id}".encode("utf-8")).digest()[:8], "big"
        )))
        probe_X = rng.standard_normal((self.d, 8))
        expected_Y = coeff @ probe_X
        self.prior_probes[target_id] = {
            "probe_X": probe_X,
            "expected_Y": expected_Y,
            "expected_sha256": sha256_bytes(np.ascontiguousarray(expected_Y).tobytes()),
        }

    def verify_retention(self, exclude_target: Optional[str] = None) -> Dict[str, Any]:
        checked = 0
        max_diff = 0.0
        failures: List[str] = []
        for tid, probe in sorted(self.prior_probes.items()):
            if tid == exclude_target:
                continue
            commit = self.own_commits.get(tid)
            if commit is None:
                failures.append(f"missing_prior_{tid}")
                continue
            checked += 1
            actual_Y = commit["coeff_matrix"] @ probe["probe_X"]
            diff = float(np.max(np.abs(actual_Y - probe["expected_Y"])))
            max_diff = max(max_diff, diff)
            actual_hash = sha256_bytes(np.ascontiguousarray(actual_Y).tobytes())
            if diff > 1e-12 or actual_hash != probe["expected_sha256"]:
                failures.append(f"retention_drift_{tid}:diff={diff}")
        ok = (len(failures) == 0)
        if ok:
            self.counters["retention_checks_passed"] += 1
        else:
            self.counters["retention_checks_failed"] += 1
        return {"ok": ok, "checked_count": checked, "max_abs_diff": max_diff, "failures": failures}

    def fit_target(
        self,
        target_id: str,
        solver_mode: str = "svd",
        bridge_target_id: Optional[str] = None,
        extra_param: Optional[float] = None,
        apply_norm_projection: bool = False,
        uncertainty_record: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        """Fits target_id strictly from admitted observations and (if composite) admitted bridge."""
        pre_hash = self.snapshot_hash()
        pre_ret = self.verify_retention(exclude_target=target_id)
        if not pre_ret["ok"]:
            self.counters["fits_rejected"] += 1
            return {"ok": False, "code": "PRIOR_RETENTION_BROKEN", "retention": pre_ret}

        obs_list = [o for o in self.admitted_observations.values() if o["target_id"] == target_id]
        if not obs_list:
            self.counters["fits_rejected"] += 1
            return {
                "ok": False,
                "code": "NO_ADMITTED_SUPPORT",
                "pre_hash": pre_hash,
                "post_hash": self.snapshot_hash(),
            }
        # Assemble design A and responses Y solely from admitted observations & admitted bridge
        design_blocks: List[np.ndarray] = []
        resp_blocks: List[np.ndarray] = []
        dep_ids: List[str] = [o["event_id"] for o in obs_list]
        for o in obs_list:
            if o["kind"] in ("direct", "audit_direct"):
                design_blocks.append(o["X"])
                resp_blocks.append(o["Y"])
            elif o["kind"] == "composite":
                if bridge_target_id is None or bridge_target_id not in self.admitted_bridges:
                    self.counters["fits_rejected"] += 1
                    return {
                        "ok": False,
                        "code": "MISSING_REQUIRED_BRIDGE",
                        "pre_hash": pre_hash,
                        "post_hash": self.snapshot_hash(),
                    }
                bridge = self.admitted_bridges[bridge_target_id]
                dep_ids.append(bridge["bridge_id"])
                H_prev = bridge["coeff_matrix"]
                design_blocks.append(H_prev @ o["X"])
                resp_blocks.append(o["Y"])
        A = np.hstack(design_blocks)
        Y = np.hstack(resp_blocks)

        if solver_mode == "svd":
            B_hat, ok, info = svd_solve_right(A, Y, rcond=RCOND_FIXED)
        elif solver_mode == "ridge":
            alpha_mult = 0.0 if extra_param is None else float(extra_param)
            B_hat, ok, info = ridge_solve_right(A, Y, alpha_mult=alpha_mult)
        elif solver_mode == "tsvd":
            rel_cut = 1e-12 if extra_param is None else float(extra_param)
            B_hat, rank_kept, _, info = tsvd_solve_right(A, Y, rel_cutoff=rel_cut)
            ok = (B_hat is not None and rank_kept == self.d)
            if B_hat is not None and rank_kept < self.d:
                info["partial_only"] = True
        else:
            self.counters["fits_rejected"] += 1
            return {"ok": False, "code": f"UNKNOWN_SOLVER_{solver_mode}"}

        if not ok or B_hat is None:
            self.counters["fits_rejected"] += 1
            return {
                "ok": False,
                "code": f"FIT_FAILED_{info.get('reason', 'unknown')}",
                "info": info,
                "pre_hash": pre_hash,
                "post_hash": self.snapshot_hash(),
            }

        if apply_norm_projection:
            B_hat = norm_project_sqrt_d(B_hat)
            if B_hat is None:
                self.counters["fits_rejected"] += 1
                return {"ok": False, "code": "NORM_PROJECTION_FAILED"}

        self.own_commits[target_id] = {
            "target_id": target_id,
            "role": self.role,
            "coeff_matrix": B_hat.copy(),
            "status": "committed",
            "dependency_ids": sorted(set(dep_ids)),
            "solver_info": info,
            "uncertainty_record": copy.deepcopy(uncertainty_record or {"model": "unmeasured"}),
            "generation": self.max_generation,
        }
        self._register_retention_probe(target_id, B_hat)
        post_ret = self.verify_retention(exclude_target=target_id)
        self.counters["fits_committed"] += 1
        return {
            "ok": True,
            "code": "COMMITTED",
            "info": info,
            "retention": post_ret,
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
        }

    def export_bridge_bytes(
        self,
        target_id: str,
        version: int,
        bridge_id: Optional[str] = None,
    ) -> bytes:
        if target_id not in self.own_commits:
            raise KeyError(f"Donor has no committed map for {target_id}")
        rec = self.own_commits[target_id]
        raw = encode_bridge_wire(
            bridge_id=bridge_id or f"br_{self.role}_{target_id}_v{version}",
            donor_role=self.role,
            donor_id=f"worker_{self.role}",
            target_id=target_id,
            version=int(version),
            generation=int(self.max_generation),
            dependency_ids=list(rec["dependency_ids"]),
            coeff_matrix=rec["coeff_matrix"],
            uncertainty_record=rec["uncertainty_record"],
            domain_info={"full_rank": True, "d": self.d},
        )
        self.counters["bytes_out"] += len(raw)
        return raw

    def export_public_read_view(self, target_id: str) -> Dict[str, Any]:
        """Read-only copy for Evaluator probes (no writable handle or hidden state)."""
        if target_id not in self.own_commits:
            return {"present": False, "target_id": target_id}
        rec = self.own_commits[target_id]
        return {
            "present": True,
            "target_id": target_id,
            "role": self.role,
            "coeff_matrix": rec["coeff_matrix"].copy(),
            "status": rec["status"],
            "dependency_ids": list(rec["dependency_ids"]),
            "solver_info": copy.deepcopy(rec["solver_info"]),
            "generation": rec["generation"],
        }


def run_ipc_worker_stdio() -> None:
    """Isolated OS child process entrypoint executing LearnerWorker commands over stdin/stdout JSON lines."""
    enforce_below_normal_priority()
    workers: Dict[str, LearnerWorker] = {}
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        cmd = json.loads(line)
        op = cmd["op"]
        if op == "shutdown":
            pm = query_process_memory()
            resp = {"ok": True, "pid": os.getpid(), "os_peak_wss_bytes": pm["os_peak_wss_bytes"]}
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()
            break
        wid = cmd["worker_id"]
        if op == "init":
            workers[wid] = LearnerWorker(role=cmd["role"], d=int(cmd["d"]), max_generation=int(cmd.get("max_gen", 0)))
            resp = {"ok": True, "snapshot_hash": workers[wid].snapshot_hash()}
        elif op == "ingest_obs_b64":
            import base64
            raw = base64.b64decode(cmd["payload_b64"].encode("ascii"))
            resp = workers[wid].ingest_observation_bytes(raw)
        elif op == "admit_bridge_b64":
            import base64
            raw = base64.b64decode(cmd["payload_b64"].encode("ascii"))
            resp = workers[wid].admit_bridge_bytes(raw)
        elif op == "advance_gen":
            workers[wid].advance_generation(int(cmd["gen"]))
            resp = {"ok": True, "max_gen": workers[wid].max_generation}
        elif op == "set_donor_channel":
            workers[wid].set_donor_channel(bool(cmd["enabled"]), bool(cmd.get("archive_enabled", True)))
            resp = {"ok": True}
        elif op == "request_donor_pull":
            resp = workers[wid].request_donor_bridge_pull(str(cmd["target_id"]))
        elif op == "fit_target":
            resp = workers[wid].fit_target(
                target_id=str(cmd["target_id"]),
                solver_mode=str(cmd.get("solver_mode", "svd")),
                bridge_target_id=cmd.get("bridge_target_id"),
            )
        elif op == "export_bridge_b64":
            import base64
            raw = workers[wid].export_bridge_bytes(str(cmd["target_id"]), int(cmd.get("version", 1)))
            resp = {"ok": True, "payload_b64": base64.b64encode(raw).decode("ascii"), "bytes": len(raw)}
        elif op == "read_view":
            view = workers[wid].export_public_read_view(str(cmd["target_id"]))
            if view.get("present"):
                view["coeff_matrix"] = view["coeff_matrix"].tolist()
            resp = {"ok": True, "view": view, "counters": workers[wid].counters, "retention": workers[wid].verify_retention()}
        else:
            resp = {"ok": False, "code": f"UNKNOWN_OP_{op}"}
        sys.stdout.write(json.dumps(resp) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    if "--ipc-worker" in sys.argv:
        run_ipc_worker_stdio()
