"""CA-2R Stateful Worker ABI & Persistent OS IPC Subprocess Boundary.

Repairs all v01 instrumentation gaps:
- Explicit topology enforcement (`ADJACENT_FACTOR` vs `CUMULATIVE_PRODUCT`).
- Explicit expected predecessor identity & recipient validation.
- Shadow fitting before commit, protected prior commitments (no unauthorized overwrite).
- Donor-owned cumulative bridge composition (`Chat_i = H_i @ Chat_prev`) inside donor worker state.
- Restricted partial-function execution (`PartialCommit`: valid-domain OK, outside-subspace rejected).
- Complete-prefix deep state serialization & cloning (`export_full_state_bytes` / `clone_from_state_bytes`).
- Standalone post-acquisition read-only fork (`PostCommitReadonlyFork`: strips donor & archive access, denies refit/ingest).
- Persistent OS subprocess worker server (`--ipc-worker`).
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import base64
import copy
import hashlib
import json
import math
import pathlib
import subprocess
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

import numpy as np

from ca02r_common import (
    RCOND_FIXED,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    VALID_TOPOLOGIES,
    canonical_json_bytes,
    enforce_below_normal_priority,
    norm_project_sqrt_d,
    query_process_memory,
    ridge_solve_right,
    sha256_bytes,
    svd_solve_right,
    tsvd_solve_right,
)

WIRE_SCHEMA_VERSION = "stagep-wire-v2.1"
VALID_ROLES = {"A", "B"}
VALID_OBS_KINDS = {"direct", "composite", "audit_direct"}


def encode_audit_request_wire(
    request_id: str,
    requester_id: str,
    role: str,
    target_id: str,
    target_version: int,
    slot: int,
    v: np.ndarray,
    authority_seq: int,
    budget_limit: Optional[int] = None,
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "audit_request",
        "request_id": str(request_id),
        "requester_id": str(requester_id),
        "role": str(role),
        "target_id": str(target_id),
        "target_version": int(target_version),
        "slot": int(slot),
        "authority_seq": int(authority_seq),
        "budget_limit": None if budget_limit is None else int(budget_limit),
        "d": int(v.shape[0]),
        "v": np.asarray(v, dtype=np.float64).reshape(-1).tolist(),
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


def encode_observation_wire(
    event_id: str,
    source_id: str,
    role: str,
    target_id: str,
    topology: str,
    generation: int,
    authority_seq: int,
    kind: str,
    X: np.ndarray,
    Y: np.ndarray,
    delivery_time: float,
    noise_declared_sigma: Optional[float],
    noise_model: str = "isotropic_gaussian",
    request_id: Optional[str] = None,
    target_version: Optional[int] = None,
    slot: Optional[int] = None,
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "observation",
        "event_id": str(event_id),
        "source_id": str(source_id),
        "role": str(role),
        "target_id": str(target_id),
        "topology": str(topology),
        "generation": int(generation),
        "authority_seq": int(authority_seq),
        "kind": str(kind),
        "delivery_time": float(delivery_time),
        "d": int(Y.shape[0]),
        "n": int(X.shape[1]),
        "X": X.tolist(),
        "Y": Y.tolist(),
        "noise_declared_sigma": None if noise_declared_sigma is None else float(noise_declared_sigma),
        "noise_model": str(noise_model),
        "request_id": request_id,
        "target_version": target_version,
        "slot": slot,
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


class EvaluatorAuditGate:
    """Independent Evaluator/Oracle side gate validating audit request wire bytes and enforcing monotone authority_seq."""

    def __init__(self) -> None:
        self.seq_by_worker_source: Dict[str, int] = {}
        self.fulfilled_requests: set[str] = set()

    def _next_seq(self, worker_stream_key: str, source_id: str = "ev_aud") -> int:
        k = f"{worker_stream_key}::{source_id}"
        nxt = self.seq_by_worker_source.get(k, 19) + 1
        self.seq_by_worker_source[k] = nxt
        return nxt

    def fulfill_audit_request(
        self,
        req_bytes: bytes,
        worker_stream_key: str,
        true_M: np.ndarray,
        noise_vec: np.ndarray,
        topology: str,
        generation: int,
        sigma: float,
        used_for_target: int,
        event_id: Optional[str] = None,
        source_id: str = "ev_aud",
        delivery_time: float = 0.0,
    ) -> Dict[str, Any]:
        try:
            env = json.loads(req_bytes.decode("utf-8"))
        except Exception:
            return {"ok": False, "code": "REQ_MALFORMED_JSON"}
        req_fields = {"schema_version", "msg_type", "request_id", "role", "target_id", "target_version", "slot", "d", "v", "checksum_sha256"}
        if not isinstance(env, dict) or not req_fields.issubset(env.keys()):
            return {"ok": False, "code": "REQ_MISSING_FIELDS"}
        if env["msg_type"] != "audit_request" or env["schema_version"] != WIRE_SCHEMA_VERSION:
            return {"ok": False, "code": "REQ_BAD_SCHEMA"}
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env["checksum_sha256"] != sha256_bytes(canonical_json_bytes(core)):
            return {"ok": False, "code": "REQ_BAD_CHECKSUM"}
        rid = str(env["request_id"])
        if rid in self.fulfilled_requests:
            return {"ok": False, "code": "REQ_DUPLICATE_ID"}
        blim = env.get("budget_limit")
        if blim is not None and used_for_target >= int(blim):
            return {"ok": False, "code": "REQ_BUDGET_EXCEEDED"}
        try:
            v = np.asarray(env["v"], dtype=np.float64).reshape(-1)
        except Exception:
            return {"ok": False, "code": "REQ_BAD_VECTOR"}
        d = int(true_M.shape[0])
        if v.shape != (d,) or not np.all(np.isfinite(v)) or float(np.linalg.norm(v)) < 1e-12:
            return {"ok": False, "code": "REQ_INVALID_DIRECTION"}
        self.fulfilled_requests.add(rid)
        seq = self._next_seq(worker_stream_key, source_id=source_id)
        y_a = true_M @ v + noise_vec
        eid = event_id or f"resp_{rid}"
        resp_bytes = encode_observation_wire(
            event_id=eid,
            source_id=source_id,
            role=str(env["role"]),
            target_id=str(env["target_id"]),
            topology=topology,
            generation=generation,
            authority_seq=seq,
            kind="audit_direct",
            X=v[:, None],
            Y=y_a[:, None],
            delivery_time=delivery_time,
            noise_declared_sigma=sigma,
            request_id=rid,
            target_version=int(env["target_version"]),
            slot=int(env["slot"]),
        )
        return {
            "ok": True,
            "code": "AUDIT_RESPONSE_GENERATED",
            "request_id": rid,
            "event_id": eid,
            "authority_seq": seq,
            "resp_bytes": resp_bytes,
            "resp_b64": base64.b64encode(resp_bytes).decode("ascii"),
            "bytes": len(resp_bytes),
            "y": y_a,
        }


def encode_bridge_wire(
    bridge_id: str,
    donor_role: str,
    donor_id: str,
    intended_recipient: str,
    topology: str,
    target_id: str,
    bridge_identity_kind: str,
    constituent_factor_id: str,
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
        "intended_recipient": str(intended_recipient),
        "topology": str(topology),
        "target_id": str(target_id),
        "bridge_identity_kind": str(bridge_identity_kind),
        "constituent_factor_id": str(constituent_factor_id),
        "version": int(version),
        "generation": int(generation),
        "dependency_ids": [str(x) for x in dependency_ids],
        "shape": [int(coeff_matrix.shape[0]), int(coeff_matrix.shape[1])],
        "coeff_matrix": coeff_matrix.tolist(),
        "uncertainty_record": uncertainty_record,
        "domain_info": domain_info,
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


class LearnerWorker:
    """Role-local stateful learner with explicit topology contract, shadow fit, and deep cloning."""

    def __init__(self, role: str, d: int, topology: str = TOPOLOGY_ADJACENT, max_generation: int = 0) -> None:
        if role not in VALID_ROLES:
            raise ValueError(f"Invalid role {role}")
        if topology not in VALID_TOPOLOGIES:
            raise ValueError(f"Invalid topology {topology}")
        self.role = role
        self.d = int(d)
        self.topology = topology
        self.max_generation = int(max_generation)
        self.own_factors: Dict[str, Dict[str, Any]] = {}
        self.own_cumulative_maps: Dict[str, np.ndarray] = {}
        self.partial_commits: Dict[str, Dict[str, Any]] = {}
        self.shadow_candidates: Dict[str, Dict[str, Any]] = {}
        self.admitted_observations: Dict[str, Dict[str, Any]] = {}
        self.admitted_bridges: Dict[str, Dict[str, Any]] = {}
        self.seen_event_ids: set[str] = set()
        self.max_authority_seq: Dict[str, int] = {}
        self.max_bridge_version: Dict[str, int] = {}
        self.prior_probes: Dict[str, Dict[str, Any]] = {}
        self.pending_audit_requests: Dict[str, Dict[str, Any]] = {}
        self.fulfilled_request_ids: set[str] = set()
        self.target_audit_counts: Dict[str, int] = {}
        self.authorized_req_ids: List[str] = []
        self.noop_audit_event_ids: List[str] = []
        self.rejected_audit_events: List[Dict[str, Any]] = []
        self.shadow_used_audit_ids: Dict[str, List[str]] = {}
        self.final_candidate_audit_ids: Dict[str, List[str]] = {}
        self.committed_audit_ids: Dict[str, List[str]] = {}
        self.deferred_audit_ids: Dict[str, List[str]] = {}
        self.deferred_reasons: Dict[str, str] = {}
        self.next_req_seq: int = 1
        self.shadow_seq: int = 0
        self.donor_channel_enabled: bool = True
        self.donor_archive_enabled: bool = True
        self.readonly_execution_only: bool = False
        self.counters: Dict[str, int] = {
            "external_obs_bytes_in": 0,
            "audit_obs_bytes_in": 0,
            "audit_req_bytes_out": 0,
            "bridge_bytes_in": 0,
            "bridge_bytes_out": 0,
            "obs_accepted": 0,
            "obs_rejected": 0,
            "obs_noop": 0,
            "audit_reqs_authorized": 0,
            "audit_reqs_rejected": 0,
            "audit_resps_admitted": 0,
            "audit_resps_rejected": 0,
            "audit_used_in_committed_fit": 0,
            "cert_rejected": 0,
            "bridge_accepted": 0,
            "bridge_rejected": 0,
            "shadow_fits": 0,
            "commits_ok": 0,
            "commits_rejected": 0,
            "donor_access_denied": 0,
            "retention_passed": 0,
            "retention_failed": 0,
        }
        self._donor_pull_callback: Optional[Callable[[str], bytes]] = None

    def attach_donor_pull_callback(self, fn: Optional[Callable[[str], bytes]]) -> None:
        self._donor_pull_callback = fn

    def set_donor_channel(self, enabled: bool, archive_enabled: bool = True) -> None:
        self.donor_channel_enabled = bool(enabled)
        self.donor_archive_enabled = bool(archive_enabled)

    def advance_generation(self, new_gen: int) -> None:
        if int(new_gen) < self.max_generation:
            raise ValueError("Cannot regress worker generation")
        self.max_generation = int(new_gen)

    def snapshot_hash(self) -> str:
        """Deterministic hash of ALL numerical state, admitted observations/bridges, and authority state."""
        state = {
            "role": self.role,
            "d": self.d,
            "topology": self.topology,
            "max_generation": self.max_generation,
            "readonly_execution_only": self.readonly_execution_only,
            "own_factors": {
                k: {
                    "coeff_matrix": v["coeff_matrix"].tolist(),
                    "version": v["version"],
                    "dependency_ids": v["dependency_ids"],
                }
                for k, v in sorted(self.own_factors.items())
            },
            "own_cumulative_maps": {k: v.tolist() for k, v in sorted(self.own_cumulative_maps.items())},
            "partial_commits": {
                k: {"coeff_matrix": v["coeff_matrix"].tolist(), "kept_rank": v["kept_rank"]}
                for k, v in sorted(self.partial_commits.items())
            },
            "admitted_observations": sorted(self.admitted_observations.keys()),
            "admitted_bridges": {k: v["checksum_sha256"] for k, v in sorted(self.admitted_bridges.items())},
            "max_authority_seq": self.max_authority_seq,
            "max_bridge_version": self.max_bridge_version,
            "pending_audit_requests": sorted(self.pending_audit_requests.keys()),
            "fulfilled_request_ids": sorted(self.fulfilled_request_ids),
            "target_audit_counts": self.target_audit_counts,
            "shadow_seq": self.shadow_seq,
        }
        return sha256_bytes(canonical_json_bytes(state))

    def export_full_state_bytes(self) -> bytes:
        """Serializes COMPLETE prefix state (zero shared mutable arrays)."""
        payload = {
            "role": self.role,
            "d": self.d,
            "topology": self.topology,
            "max_generation": self.max_generation,
            "own_factors": {
                k: {**v, "coeff_matrix": v["coeff_matrix"].tolist()}
                for k, v in self.own_factors.items()
            },
            "own_cumulative_maps": {k: v.tolist() for k, v in self.own_cumulative_maps.items()},
            "partial_commits": {
                k: {**v, "coeff_matrix": v["coeff_matrix"].tolist(), "U_kept": v["U_kept"].tolist(), "projector": v["projector"].tolist()}
                for k, v in self.partial_commits.items()
            },
            "admitted_observations": {
                k: {**v, "X": v["X"].tolist(), "Y": v["Y"].tolist()}
                for k, v in self.admitted_observations.items()
            },
            "admitted_bridges": {
                k: {**v, "coeff_matrix": v["coeff_matrix"].tolist()}
                for k, v in self.admitted_bridges.items()
            },
            "seen_event_ids": sorted(self.seen_event_ids),
            "max_authority_seq": dict(self.max_authority_seq),
            "max_bridge_version": dict(self.max_bridge_version),
            "prior_probes": {
                k: {**v, "probe_X": v["probe_X"].tolist(), "expected_Y": v["expected_Y"].tolist()}
                for k, v in self.prior_probes.items()
            },
            "pending_audit_requests": {
                k: {**v, "v": v["v"].tolist()} for k, v in self.pending_audit_requests.items()
            },
            "fulfilled_request_ids": sorted(self.fulfilled_request_ids),
            "target_audit_counts": dict(self.target_audit_counts),
            "authorized_req_ids": list(self.authorized_req_ids),
            "noop_audit_event_ids": list(self.noop_audit_event_ids),
            "rejected_audit_events": list(self.rejected_audit_events),
            "shadow_used_audit_ids": dict(self.shadow_used_audit_ids),
            "final_candidate_audit_ids": dict(self.final_candidate_audit_ids),
            "committed_audit_ids": dict(self.committed_audit_ids),
            "deferred_audit_ids": dict(self.deferred_audit_ids),
            "deferred_reasons": dict(self.deferred_reasons),
            "next_req_seq": self.next_req_seq,
            "shadow_seq": self.shadow_seq,
            "donor_channel_enabled": self.donor_channel_enabled,
            "donor_archive_enabled": self.donor_archive_enabled,
            "readonly_execution_only": self.readonly_execution_only,
            "counters": dict(self.counters),
        }
        return canonical_json_bytes(payload)

    @classmethod
    def clone_from_state_bytes(cls, raw: bytes) -> "LearnerWorker":
        p = json.loads(raw.decode("utf-8"))
        w = cls(role=p["role"], d=int(p["d"]), topology=p["topology"], max_generation=int(p["max_generation"]))
        w.own_factors = {
            k: {**v, "coeff_matrix": np.array(v["coeff_matrix"], dtype=np.float64)}
            for k, v in p["own_factors"].items()
        }
        w.own_cumulative_maps = {k: np.array(v, dtype=np.float64) for k, v in p["own_cumulative_maps"].items()}
        w.partial_commits = {
            k: {
                **v,
                "coeff_matrix": np.array(v["coeff_matrix"], dtype=np.float64),
                "U_kept": np.array(v["U_kept"], dtype=np.float64),
                "projector": np.array(v["projector"], dtype=np.float64),
            }
            for k, v in p["partial_commits"].items()
        }
        w.admitted_observations = {
            k: {**v, "X": np.array(v["X"], dtype=np.float64), "Y": np.array(v["Y"], dtype=np.float64)}
            for k, v in p["admitted_observations"].items()
        }
        w.admitted_bridges = {
            k: {**v, "coeff_matrix": np.array(v["coeff_matrix"], dtype=np.float64)}
            for k, v in p["admitted_bridges"].items()
        }
        w.seen_event_ids = set(p["seen_event_ids"])
        w.max_authority_seq = dict(p["max_authority_seq"])
        w.max_bridge_version = dict(p["max_bridge_version"])
        w.prior_probes = {
            k: {**v, "probe_X": np.array(v["probe_X"], dtype=np.float64), "expected_Y": np.array(v["expected_Y"], dtype=np.float64)}
            for k, v in p["prior_probes"].items()
        }
        w.pending_audit_requests = {
            k: {**v, "v": np.array(v["v"], dtype=np.float64)}
            for k, v in p.get("pending_audit_requests", {}).items()
        }
        w.fulfilled_request_ids = set(p.get("fulfilled_request_ids", []))
        w.target_audit_counts = dict(p.get("target_audit_counts", {}))
        w.authorized_req_ids = list(p.get("authorized_req_ids", []))
        w.noop_audit_event_ids = list(p.get("noop_audit_event_ids", []))
        w.rejected_audit_events = list(p.get("rejected_audit_events", []))
        w.shadow_used_audit_ids = dict(p.get("shadow_used_audit_ids", {}))
        w.final_candidate_audit_ids = dict(p.get("final_candidate_audit_ids", {}))
        w.committed_audit_ids = dict(p.get("committed_audit_ids", {}))
        w.deferred_audit_ids = dict(p.get("deferred_audit_ids", {}))
        w.deferred_reasons = dict(p.get("deferred_reasons", {}))
        w.next_req_seq = int(p.get("next_req_seq", 1))
        w.shadow_seq = int(p.get("shadow_seq", 0))
        w.donor_channel_enabled = bool(p["donor_channel_enabled"])
        w.donor_archive_enabled = bool(p["donor_archive_enabled"])
        w.readonly_execution_only = bool(p["readonly_execution_only"])
        w.counters = dict(p["counters"])
        return w

    def authorize_audit_request(
        self,
        request_id: str,
        target_id: str,
        slot: int,
        v: np.ndarray,
        target_version: int = 1,
        budget_limit: Optional[int] = None,
    ) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            self.counters["audit_reqs_rejected"] += 1
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED", "pre_hash": pre_hash, "post_hash": pre_hash}
        rid = str(request_id)
        if rid in self.pending_audit_requests or rid in self.fulfilled_request_ids:
            self.counters["audit_reqs_rejected"] += 1
            return {"ok": False, "code": "DUPLICATE_REQUEST_ID", "pre_hash": pre_hash, "post_hash": pre_hash}
        v_arr = np.asarray(v, dtype=np.float64).reshape(-1)
        if v_arr.shape != (self.d,) or not np.all(np.isfinite(v_arr)) or float(np.linalg.norm(v_arr)) < 1e-12:
            self.counters["audit_reqs_rejected"] += 1
            return {"ok": False, "code": "INVALID_REQUEST_DIRECTION", "pre_hash": pre_hash, "post_hash": pre_hash}
        pending_for_target = sum(1 for pr in self.pending_audit_requests.values() if pr["target_id"] == target_id)
        used_for_target = self.target_audit_counts.get(target_id, 0) + pending_for_target
        if budget_limit is not None and used_for_target >= int(budget_limit):
            self.counters["audit_reqs_rejected"] += 1
            return {"ok": False, "code": "AUDIT_BUDGET_EXCEEDED", "pre_hash": pre_hash, "post_hash": pre_hash}
        seq = self.next_req_seq
        self.next_req_seq += 1
        self.pending_audit_requests[rid] = {
            "request_id": rid,
            "target_id": str(target_id),
            "target_version": int(target_version),
            "slot": int(slot),
            "v": v_arr.copy(),
            "budget_limit": None if budget_limit is None else int(budget_limit),
        }
        req_bytes = encode_audit_request_wire(
            request_id=rid,
            requester_id=f"worker_{self.role}",
            role=self.role,
            target_id=str(target_id),
            target_version=int(target_version),
            slot=int(slot),
            v=v_arr,
            authority_seq=seq,
            budget_limit=budget_limit,
        )
        self.counters["audit_reqs_authorized"] += 1
        self.counters["audit_req_bytes_out"] += len(req_bytes)
        self.authorized_req_ids.append(rid)
        return {
            "ok": True,
            "code": "REQUEST_AUTHORIZED",
            "request_id": rid,
            "req_b64": base64.b64encode(req_bytes).decode("ascii"),
            "bytes": len(req_bytes),
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
        }

    def _reject_obs(self, code: str, pre_hash: str) -> Dict[str, Any]:
        self.counters["obs_rejected"] += 1
        post_hash = self.snapshot_hash()
        return {
            "accepted": False,
            "code": code,
            "pre_hash": pre_hash,
            "post_hash": post_hash,
            "state_unchanged": (pre_hash == post_hash),
        }

    def ingest_observation_bytes(self, raw_bytes: bytes) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            return self._reject_obs("READONLY_EXECUTION_FORK_DENIED", pre_hash)
        if not isinstance(raw_bytes, (bytes, bytearray)):
            return self._reject_obs("MALFORMED_NOT_BYTES", pre_hash)
        try:
            env = json.loads(raw_bytes.decode("utf-8"))
        except Exception:
            return self._reject_obs("MALFORMED_JSON", pre_hash)
        req = {
            "schema_version", "msg_type", "event_id", "source_id", "role", "target_id",
            "topology", "generation", "authority_seq", "kind", "delivery_time",
            "d", "n", "X", "Y", "checksum_sha256",
        }
        if not isinstance(env, dict) or not req.issubset(env.keys()):
            return self._reject_obs("MALFORMED_MISSING_FIELDS", pre_hash)
        if env["msg_type"] != "observation" or env["schema_version"] != WIRE_SCHEMA_VERSION:
            return self._reject_obs("MALFORMED_SCHEMA", pre_hash)
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env["checksum_sha256"] != sha256_bytes(canonical_json_bytes(core)):
            return self._reject_obs("BAD_CHECKSUM", pre_hash)
        if env["topology"] != self.topology:
            return self._reject_obs("TOPOLOGY_MISMATCH", pre_hash)
        if env["role"] != self.role:
            return self._reject_obs("WRONG_ROLE", pre_hash)
        if env["kind"] not in VALID_OBS_KINDS:
            return self._reject_obs("MALFORMED_KIND", pre_hash)
        if int(env["generation"]) > self.max_generation:
            return self._reject_obs("FUTURE_GENERATION_REJECTED", pre_hash)
        eid = str(env["event_id"])
        if eid in self.seen_event_ids:
            return self._reject_obs("DUPLICATE_EVENT_ID", pre_hash)
        src = str(env["source_id"])
        seq = int(env["authority_seq"])
        if seq <= self.max_authority_seq.get(src, -1):
            return self._reject_obs("OBSOLETE_AUTHORITY_SEQ", pre_hash)
        try:
            X = np.asarray(env["X"], dtype=np.float64)
            Y = np.asarray(env["Y"], dtype=np.float64)
        except Exception:
            return self._reject_obs("MALFORMED_ARRAYS", pre_hash)
        if X.ndim != 2 or Y.ndim != 2 or X.shape[0] != self.d or Y.shape[0] != self.d or X.shape[1] != Y.shape[1]:
            return self._reject_obs("DIM_MISMATCH", pre_hash)
        if not (np.all(np.isfinite(X)) and np.all(np.isfinite(Y))):
            return self._reject_obs("NONFINITE_DATA", pre_hash)

        is_audit = (env["kind"] == "audit_direct")
        if is_audit:
            rid = env.get("request_id")
            if rid is None or not isinstance(rid, str):
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("UNSOLICITED_AUDIT_NO_REQUEST_ID", pre_hash)
            if rid in self.fulfilled_request_ids:
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("AUDIT_REQUEST_ALREADY_FULFILLED", pre_hash)
            pending = self.pending_audit_requests.get(rid)
            if pending is None:
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("UNSOLICITED_AUDIT_REJECTED", pre_hash)
            if str(env["target_id"]) != pending["target_id"]:
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("REQUEST_TARGET_MISMATCH", pre_hash)
            if env.get("target_version") is None or int(env["target_version"]) != pending["target_version"]:
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("REQUEST_VERSION_MISMATCH", pre_hash)
            if env.get("slot") is None or int(env["slot"]) != pending["slot"]:
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("REQUEST_SLOT_MISMATCH", pre_hash)
            blim = pending.get("budget_limit")
            used_now = self.target_audit_counts.get(pending["target_id"], 0)
            if blim is not None and used_now >= int(blim):
                self.counters["audit_resps_rejected"] += 1
                return self._reject_obs("AUDIT_BUDGET_EXCEEDED", pre_hash)
            if X.shape[1] > 0:
                if X.shape != (self.d, 1) or float(np.linalg.norm(X[:, 0] - pending["v"])) > 1e-12:
                    self.counters["audit_resps_rejected"] += 1
                    return self._reject_obs("REQUEST_VECTOR_MISMATCH", pre_hash)

        if is_audit:
            self.counters["audit_obs_bytes_in"] += len(raw_bytes)
        else:
            self.counters["external_obs_bytes_in"] += len(raw_bytes)

        if X.shape[1] == 0:
            self.seen_event_ids.add(eid)
            self.max_authority_seq[src] = seq
            if is_audit:
                rid = str(env["request_id"])
                self.pending_audit_requests.pop(rid, None)
                self.fulfilled_request_ids.add(rid)
                self.noop_audit_event_ids.append(eid)
            self.counters["obs_noop"] += 1
            return {
                "accepted": True,
                "noop": True,
                "code": "VALID_NOOP",
                "pre_hash": pre_hash,
                "post_hash": self.snapshot_hash(),
                "numeric_maps_unchanged": (
                    self.own_factors == {} or self.verify_retention()["ok"]
                ),
            }

        self.seen_event_ids.add(eid)
        self.max_authority_seq[src] = seq
        obs_sha = sha256_bytes(canonical_json_bytes({"event_id": eid, "target_id": str(env["target_id"]), "kind": str(env["kind"]), "X": X.tolist(), "Y": Y.tolist()}))
        self.admitted_observations[eid] = {
            "event_id": eid,
            "source_id": src,
            "target_id": str(env["target_id"]),
            "topology": str(env["topology"]),
            "generation": int(env["generation"]),
            "authority_seq": seq,
            "kind": str(env["kind"]),
            "request_id": env.get("request_id"),
            "target_version": env.get("target_version"),
            "slot": env.get("slot"),
            "X": X,
            "Y": Y,
            "obs_sha256": obs_sha,
            "noise_declared_sigma": env.get("noise_declared_sigma"),
            "byte_len": len(raw_bytes),
        }
        self.counters["obs_accepted"] += 1
        if is_audit:
            rid = str(env["request_id"])
            self.pending_audit_requests.pop(rid, None)
            self.fulfilled_request_ids.add(rid)
            self.target_audit_counts[str(env["target_id"])] = self.target_audit_counts.get(str(env["target_id"]), 0) + 1
            self.counters["audit_resps_admitted"] += 1
        return {
            "accepted": True,
            "noop": False,
            "code": "ADMITTED",
            "event_id": eid,
            "obs_sha256": obs_sha,
            "authority_seq": seq,
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
            "byte_len": len(raw_bytes),
        }

    def _reject_bridge(self, code: str, pre_hash: str) -> Dict[str, Any]:
        self.counters["bridge_rejected"] += 1
        post_hash = self.snapshot_hash()
        return {
            "accepted": False,
            "code": code,
            "pre_hash": pre_hash,
            "post_hash": post_hash,
            "state_unchanged": (pre_hash == post_hash),
        }

    def admit_bridge_bytes(self, raw_bytes: bytes, expected_predecessor_target: Optional[str] = None) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only or not self.donor_channel_enabled:
            self.counters["donor_access_denied"] += 1
            return self._reject_bridge("ACCESS_DENIED_DONOR_OFF", pre_hash)
        if not isinstance(raw_bytes, (bytes, bytearray)):
            return self._reject_bridge("MALFORMED_NOT_BYTES", pre_hash)
        try:
            env = json.loads(raw_bytes.decode("utf-8"))
        except Exception:
            return self._reject_bridge("MALFORMED_JSON", pre_hash)
        req = {
            "schema_version", "msg_type", "bridge_id", "donor_role", "donor_id",
            "intended_recipient", "topology", "target_id", "bridge_identity_kind",
            "constituent_factor_id", "version", "generation", "dependency_ids",
            "shape", "coeff_matrix", "uncertainty_record", "domain_info", "checksum_sha256",
        }
        if not isinstance(env, dict) or not req.issubset(env.keys()):
            return self._reject_bridge("MALFORMED_MISSING_FIELDS", pre_hash)
        if env["msg_type"] != "acquired_bridge" or env["schema_version"] != WIRE_SCHEMA_VERSION:
            return self._reject_bridge("MALFORMED_SCHEMA", pre_hash)
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env["checksum_sha256"] != sha256_bytes(canonical_json_bytes(core)):
            return self._reject_bridge("BAD_CHECKSUM", pre_hash)
        if env["topology"] != self.topology:
            return self._reject_bridge("TOPOLOGY_MISMATCH", pre_hash)
        if env["intended_recipient"] != self.role:
            return self._reject_bridge("WRONG_RECIPIENT", pre_hash)
        if env["donor_role"] == self.role:
            return self._reject_bridge("INVALID_SELF_BRIDGE_ROLE", pre_hash)
        # Validate bridge identity kind matches topology contract!
        if self.topology == TOPOLOGY_ADJACENT and env["bridge_identity_kind"] != "standalone_factor":
            return self._reject_bridge("BRIDGE_IDENTITY_MISMATCH", pre_hash)
        if self.topology == TOPOLOGY_CUMULATIVE and env["bridge_identity_kind"] != "cumulative_product":
            return self._reject_bridge("BRIDGE_IDENTITY_MISMATCH", pre_hash)
        tid = str(env["target_id"])
        if expected_predecessor_target is not None and tid != expected_predecessor_target:
            return self._reject_bridge("PREDECESSOR_IDENTITY_MISMATCH", pre_hash)
        if int(env["generation"]) > self.max_generation:
            return self._reject_bridge("FUTURE_GENERATION_REJECTED", pre_hash)
        ver = int(env["version"])
        if ver <= self.max_bridge_version.get(tid, -1):
            return self._reject_bridge("OBSOLETE_OR_DUPLICATE_BRIDGE_VERSION", pre_hash)
        try:
            H = np.asarray(env["coeff_matrix"], dtype=np.float64)
        except Exception:
            return self._reject_bridge("MALFORMED_MATRIX", pre_hash)
        if H.shape != (self.d, self.d) or not np.all(np.isfinite(H)):
            return self._reject_bridge("INVALID_MATRIX_SHAPE_OR_NONFINITE", pre_hash)

        self.counters["bridge_bytes_in"] += len(raw_bytes)
        self.max_bridge_version[tid] = ver
        self.admitted_bridges[tid] = {
            "bridge_id": str(env["bridge_id"]),
            "donor_role": str(env["donor_role"]),
            "donor_id": str(env["donor_id"]),
            "intended_recipient": str(env["intended_recipient"]),
            "topology": str(env["topology"]),
            "target_id": tid,
            "bridge_identity_kind": str(env["bridge_identity_kind"]),
            "constituent_factor_id": str(env["constituent_factor_id"]),
            "version": ver,
            "generation": int(env["generation"]),
            "dependency_ids": list(env["dependency_ids"]),
            "coeff_matrix": H,
            "uncertainty_record": copy.deepcopy(env["uncertainty_record"]),
            "domain_info": copy.deepcopy(env["domain_info"]),
            "checksum_sha256": env["checksum_sha256"],
            "byte_len": len(raw_bytes),
        }
        self.counters["bridge_accepted"] += 1
        return {
            "accepted": True,
            "code": "BRIDGE_ADMITTED",
            "bridge_id": str(env["bridge_id"]),
            "bridge_sha256": env["checksum_sha256"],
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
        if self.readonly_execution_only or not self.donor_channel_enabled or not self.donor_archive_enabled or self._donor_pull_callback is None:
            self.counters["donor_access_denied"] += 1
            return {"ok": False, "code": "ACCESS_DENIED"}
        try:
            raw = self._donor_pull_callback(target_id)
        except PermissionError:
            self.counters["donor_access_denied"] += 1
            return {"ok": False, "code": "ACCESS_DENIED"}
        return self.admit_bridge_bytes(raw)

    def _register_retention_probe(self, target_id: str, coeff: np.ndarray) -> None:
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
            commit = self.own_factors.get(tid)
            if commit is None:
                failures.append(f"missing_{tid}")
                continue
            checked += 1
            actual_Y = commit["coeff_matrix"] @ probe["probe_X"]
            diff = float(np.max(np.abs(actual_Y - probe["expected_Y"])))
            max_diff = max(max_diff, diff)
            actual_hash = sha256_bytes(np.ascontiguousarray(actual_Y).tobytes())
            if diff > 1e-12 or actual_hash != probe["expected_sha256"]:
                failures.append(f"drift_{tid}:{diff}")
        ok = (len(failures) == 0)
        if ok:
            self.counters["retention_passed"] += 1
        else:
            self.counters["retention_failed"] += 1
        return {"ok": ok, "checked_count": checked, "max_abs_diff": max_diff, "failures": failures}

    def shadow_fit_target(
        self,
        target_id: str,
        solver_mode: str = "svd",
        bridge_target_id: Optional[str] = None,
        extra_param: Optional[float] = None,
        apply_norm_projection: bool = False,
        materialize_partial: bool = False,
    ) -> Dict[str, Any]:
        """Fits candidate shadow state from admitted records without modifying committed functions."""
        if self.readonly_execution_only:
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        self.counters["shadow_fits"] += 1
        obs_list = [o for o in self.admitted_observations.values() if o["target_id"] == target_id]
        if not obs_list:
            return {"ok": False, "code": "NO_ADMITTED_SUPPORT"}

        design_blocks: List[np.ndarray] = []
        resp_blocks: List[np.ndarray] = []
        dep_ids: List[str] = [o["event_id"] for o in obs_list]
        bridge_used_id: Optional[str] = None
        bridge_used_sha: Optional[str] = None
        support_blocks_only: List[np.ndarray] = []
        support_y_only: List[np.ndarray] = []
        audit_vs: List[np.ndarray] = []
        audit_ys: List[np.ndarray] = []

        for o in obs_list:
            if o["kind"] == "direct":
                design_blocks.append(o["X"])
                resp_blocks.append(o["Y"])
                support_blocks_only.append(o["X"])
                support_y_only.append(o["Y"])
            elif o["kind"] == "audit_direct":
                design_blocks.append(o["X"])
                resp_blocks.append(o["Y"])
                audit_vs.append(o["X"])
                audit_ys.append(o["Y"])
            elif o["kind"] == "composite":
                if bridge_target_id is None or bridge_target_id not in self.admitted_bridges:
                    return {"ok": False, "code": "MISSING_REQUIRED_BRIDGE"}
                br = self.admitted_bridges[bridge_target_id]
                dep_ids.append(br["bridge_id"])
                bridge_used_id = br["bridge_id"]
                bridge_used_sha = br["checksum_sha256"]
                H_prev = br["coeff_matrix"]
                design_blocks.append(H_prev @ o["X"])
                resp_blocks.append(o["Y"])
                support_blocks_only.append(o["X"])
                support_y_only.append(o["Y"])

        A = np.hstack(design_blocks)
        Y = np.hstack(resp_blocks)

        if solver_mode == "svd":
            B_hat, ok, info = svd_solve_right(A, Y, rcond=RCOND_FIXED)
            kept_rank, U_kept = (self.d, np.eye(self.d)) if ok else (0, np.zeros((self.d, 0)))
        elif solver_mode == "ridge":
            B_hat, ok, info = ridge_solve_right(A, Y, alpha_mult=0.0 if extra_param is None else float(extra_param))
            kept_rank, U_kept = (self.d, np.eye(self.d)) if ok else (0, np.zeros((self.d, 0)))
        elif solver_mode == "tsvd":
            B_hat, kept_rank, U_kept, info = tsvd_solve_right(A, Y, rel_cutoff=1e-12 if extra_param is None else float(extra_param))
            ok = (B_hat is not None and kept_rank == self.d)
            if not ok and materialize_partial and B_hat is not None and kept_rank > 0:
                self.shadow_candidates[target_id] = {
                    "target_id": target_id,
                    "partial": True,
                    "coeff_matrix": B_hat,
                    "kept_rank": kept_rank,
                    "U_kept": U_kept,
                    "projector": U_kept @ U_kept.T,
                    "dependency_ids": sorted(set(dep_ids)),
                    "info": info,
                }
                return {"ok": False, "partial_available": True, "code": "PARTIAL_SCOPE_ONLY", "kept_rank": kept_rank, "info": info}
        else:
            return {"ok": False, "code": f"UNKNOWN_SOLVER_{solver_mode}"}

        if not ok or B_hat is None:
            return {"ok": False, "code": f"FIT_FAILED_{info.get('reason', 'unknown')}", "info": info}

        if apply_norm_projection:
            B_hat = norm_project_sqrt_d(B_hat)
            if B_hat is None:
                return {"ok": False, "code": "NORM_PROJECTION_FAILED"}

        X_sup = np.hstack(support_blocks_only) if support_blocks_only else np.zeros((self.d, 0))
        Y_sup = np.hstack(support_y_only) if support_y_only else np.zeros((self.d, 0))
        V_aud = np.hstack(audit_vs) if audit_vs else np.zeros((self.d, 0))
        Y_aud = np.hstack(audit_ys) if audit_ys else np.zeros((self.d, 0))

        obs_sha_pairs = [(o["event_id"], o.get("obs_sha256", "")) for o in obs_list]
        cand_sha = sha256_bytes(canonical_json_bytes(B_hat.tolist()))
        ev_sha = sha256_bytes(canonical_json_bytes({"obs": obs_sha_pairs, "bridge": [bridge_used_id, bridge_used_sha]}))
        self.shadow_seq += 1
        s_ver = self.shadow_seq
        ordered_dep_ids = [o["event_id"] for o in obs_list] + ([bridge_used_id] if bridge_used_id else [])
        audit_obs_ids = [o["event_id"] for o in obs_list if o["kind"] == "audit_direct"]
        prev_shadow_set = list(self.shadow_used_audit_ids.get(target_id, []))
        for aid in audit_obs_ids:
            if aid not in prev_shadow_set:
                prev_shadow_set.append(aid)
        self.shadow_used_audit_ids[target_id] = prev_shadow_set
        self.final_candidate_audit_ids[target_id] = list(audit_obs_ids)

        self.shadow_candidates[target_id] = {
            "target_id": target_id,
            "partial": False,
            "coeff_matrix": B_hat,
            "candidate_sha256": cand_sha,
            "evidence_sha256": ev_sha,
            "shadow_version": s_ver,
            "dependency_ids": sorted(set(dep_ids)),
            "ordered_evidence_ids": ordered_dep_ids,
            "audit_event_ids": list(audit_obs_ids),
            "obs_event_ids_snapshot": [o["event_id"] for o in obs_list],
            "bridge_used_id": bridge_used_id,
            "bridge_used_sha256": bridge_used_sha,
            "bridge_target_id": bridge_target_id,
            "info": info,
            "A_design": A,
            "X_sup": X_sup,
            "Y_sup": Y_sup,
            "V_aud": V_aud,
            "Y_aud": Y_aud,
        }
        return {
            "ok": True,
            "code": "SHADOW_READY",
            "info": info,
            "shadow_version": s_ver,
            "candidate_sha256": cand_sha,
            "evidence_sha256": ev_sha,
            "ordered_evidence_ids": ordered_dep_ids,
            "audit_event_ids": list(audit_obs_ids),
            "coeff_matrix": B_hat.tolist(),
            "admitted_audit_count": len(audit_vs),
            "audit_Vs": V_aud.tolist(),
            "audit_Ys": Y_aud.tolist(),
            "bridge_used_id": bridge_used_id,
            "bridge_used_sha256": bridge_used_sha,
            "smin_design": float(info.get("smin", 0.0)),
            "cond_design": float(info.get("cond", float("inf"))),
        }

    def commit_shadow(
        self,
        target_id: str,
        uncertainty_record: Optional[Dict[str, Any]] = None,
        allow_overwrite: bool = False,
        allow_partial: bool = False,
        expected_candidate_sha256: Optional[str] = None,
        expected_evidence_sha256: Optional[str] = None,
        expected_shadow_version: Optional[int] = None,
        require_cert_binding: bool = False,
    ) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED", "pre_hash": pre_hash, "post_hash": pre_hash}
        if (not allow_overwrite) and (target_id in self.own_factors):
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "UNAUTHORIZED_OVERWRITE", "pre_hash": pre_hash, "post_hash": pre_hash}
        cand = self.shadow_candidates.get(target_id)
        if cand is None:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "NO_SHADOW_CANDIDATE", "pre_hash": pre_hash, "post_hash": pre_hash}

        if not cand.get("partial"):
            current_obs_ids = [o["event_id"] for o in self.admitted_observations.values() if o["target_id"] == target_id]
            if current_obs_ids != cand.get("obs_event_ids_snapshot"):
                self.counters["commits_rejected"] += 1
                self.counters["cert_rejected"] += 1
                return {"ok": False, "code": "STALE_SHADOW_AGAINST_ADMITTED_OBS", "pre_hash": pre_hash, "post_hash": pre_hash}
            if require_cert_binding and (expected_candidate_sha256 is None or expected_evidence_sha256 is None or expected_shadow_version is None):
                self.counters["commits_rejected"] += 1
                self.counters["cert_rejected"] += 1
                return {"ok": False, "code": "MISSING_CERTIFICATE_BINDING", "pre_hash": pre_hash, "post_hash": pre_hash}
            if expected_shadow_version is not None and int(expected_shadow_version) != int(cand["shadow_version"]):
                self.counters["commits_rejected"] += 1
                self.counters["cert_rejected"] += 1
                return {"ok": False, "code": "STALE_CERTIFICATE_VERSION", "pre_hash": pre_hash, "post_hash": pre_hash}
            if expected_candidate_sha256 is not None and str(expected_candidate_sha256) != str(cand["candidate_sha256"]):
                self.counters["commits_rejected"] += 1
                self.counters["cert_rejected"] += 1
                return {"ok": False, "code": "CERTIFICATE_CANDIDATE_MISMATCH", "pre_hash": pre_hash, "post_hash": pre_hash}
            if expected_evidence_sha256 is not None and str(expected_evidence_sha256) != str(cand["evidence_sha256"]):
                self.counters["commits_rejected"] += 1
                self.counters["cert_rejected"] += 1
                return {"ok": False, "code": "CERTIFICATE_EVIDENCE_MISMATCH", "pre_hash": pre_hash, "post_hash": pre_hash}

        pre_ret = self.verify_retention(exclude_target=target_id if allow_overwrite else None)
        if not pre_ret["ok"]:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "PRIOR_RETENTION_BROKEN", "retention": pre_ret}

        if cand.get("partial"):
            if not allow_partial:
                self.counters["commits_rejected"] += 1
                return {"ok": False, "code": "PARTIAL_NOT_AUTHORIZED"}
            self.partial_commits[target_id] = {
                "target_id": target_id,
                "coeff_matrix": cand["coeff_matrix"].copy(),
                "kept_rank": int(cand["kept_rank"]),
                "U_kept": cand["U_kept"].copy(),
                "projector": cand["projector"].copy(),
                "dependency_ids": list(cand["dependency_ids"]),
            }
            return {"ok": True, "code": "PARTIAL_COMMITTED", "kept_rank": cand["kept_rank"], "post_hash": self.snapshot_hash()}

        ver = (self.own_factors[target_id]["version"] + 1) if target_id in self.own_factors else 1
        self.own_factors[target_id] = {
            "target_id": target_id,
            "role": self.role,
            "topology": self.topology,
            "coeff_matrix": cand["coeff_matrix"].copy(),
            "candidate_sha256": cand["candidate_sha256"],
            "evidence_sha256": cand["evidence_sha256"],
            "version": ver,
            "dependency_ids": list(cand["dependency_ids"]),
            "ordered_evidence_ids": list(cand["ordered_evidence_ids"]),
            "bridge_used_id": cand.get("bridge_used_id"),
            "bridge_used_sha256": cand.get("bridge_used_sha256"),
            "info": copy.deepcopy(cand["info"]),
            "uncertainty_record": copy.deepcopy(uncertainty_record or {"model": "unassigned"}),
            "generation": self.max_generation,
        }
        if self.topology == TOPOLOGY_CUMULATIVE:
            b_tid = cand.get("bridge_target_id")
            if b_tid is None:
                self.own_cumulative_maps[target_id] = cand["coeff_matrix"].copy()
            else:
                prev_br = self.admitted_bridges[b_tid]
                self.own_cumulative_maps[target_id] = (cand["coeff_matrix"] @ prev_br["coeff_matrix"]).astype(np.float64)

        self._register_retention_probe(target_id, cand["coeff_matrix"])
        post_ret = self.verify_retention(exclude_target=target_id if allow_overwrite else None)
        self.committed_audit_ids[target_id] = list(cand.get("audit_event_ids", []))
        self.counters["audit_used_in_committed_fit"] += int(cand["V_aud"].shape[1])
        self.counters["commits_ok"] += 1
        return {
            "ok": True,
            "code": "COMMITTED",
            "version": ver,
            "candidate_sha256": cand["candidate_sha256"],
            "evidence_sha256": cand["evidence_sha256"],
            "ordered_evidence_ids": list(cand["ordered_evidence_ids"]),
            "committed_audit_event_ids": list(cand.get("audit_event_ids", [])),
            "retention": post_ret,
            "bridge_used_id": cand.get("bridge_used_id"),
            "pre_hash": pre_hash,
            "post_hash": self.snapshot_hash(),
        }

    def mark_target_deferred(self, target_id: str, reason: str) -> Dict[str, Any]:
        """Read-only disposition marker recording deferred candidate evidence without committing or dropping."""
        aud_ids = list(self.final_candidate_audit_ids.get(target_id, [
            o["event_id"] for o in self.admitted_observations.values()
            if o["target_id"] == target_id and o["kind"] == "audit_direct"
        ]))
        self.deferred_audit_ids[target_id] = aud_ids
        self.deferred_reasons[target_id] = str(reason)
        return {"ok": True, "target_id": target_id, "deferred_audit_ids": aud_ids, "reason": str(reason)}

    def get_evidence_state(self) -> Dict[str, Any]:
        """Returns exact read-only per-worker unique audit identity sets across all states."""
        admitted_auds = [
            o["event_id"] for o in self.admitted_observations.values()
            if o["kind"] == "audit_direct"
        ]
        used_shadow_union: List[str] = []
        for ids in self.shadow_used_audit_ids.values():
            for i in ids:
                if i not in used_shadow_union:
                    used_shadow_union.append(i)
        used_final_union: List[str] = []
        for ids in self.final_candidate_audit_ids.values():
            for i in ids:
                if i not in used_final_union:
                    used_final_union.append(i)
        committed_union: List[str] = []
        for ids in self.committed_audit_ids.values():
            for i in ids:
                if i not in committed_union:
                    committed_union.append(i)
        deferred_union: List[str] = []
        for ids in self.deferred_audit_ids.values():
            for i in ids:
                if i not in deferred_union:
                    deferred_union.append(i)
        return {
            "authorized_req_ids": list(self.authorized_req_ids),
            "admitted_audit_ids": admitted_auds,
            "noop_audit_event_ids": list(self.noop_audit_event_ids),
            "rejected_obs_count": int(self.counters["obs_rejected"]),
            "audit_resps_rejected": int(self.counters["audit_resps_rejected"]),
            "shadow_used_audit_ids_by_target": dict(self.shadow_used_audit_ids),
            "shadow_used_audit_ids": used_shadow_union,
            "final_candidate_audit_ids_by_target": dict(self.final_candidate_audit_ids),
            "final_candidate_audit_ids": used_final_union,
            "committed_audit_ids_by_target": dict(self.committed_audit_ids),
            "committed_audit_ids": committed_union,
            "deferred_audit_ids_by_target": dict(self.deferred_audit_ids),
            "deferred_audit_ids": deferred_union,
            "deferred_reasons": dict(self.deferred_reasons),
            "candidate_sha256_by_target": {k: v["candidate_sha256"] for k, v in self.shadow_candidates.items() if "candidate_sha256" in v},
            "evidence_sha256_by_target": {k: v["evidence_sha256"] for k, v in self.shadow_candidates.items() if "evidence_sha256" in v},
        }

    def execute_partial_query(self, target_id: str, x: np.ndarray, tol: float = 1e-8) -> Dict[str, Any]:
        """Executes partial commit iff query x lies within identified subspace im(U_kept); rejects outside."""
        pc = self.partial_commits.get(target_id)
        if pc is None:
            return {"ok": False, "code": "NO_PARTIAL_COMMIT"}
        x_vec = np.asarray(x, dtype=np.float64)
        nrm = float(np.linalg.norm(x_vec))
        if nrm <= 1e-15:
            return {"ok": True, "y": np.zeros(self.d, dtype=np.float64).tolist(), "orth_residual_rel": 0.0}
        orth = x_vec - pc["projector"] @ x_vec
        orth_rel = float(np.linalg.norm(orth) / nrm)
        if orth_rel > tol:
            return {"ok": False, "code": "UNSUPPORTED_SUBSPACE_DIRECTION", "orth_residual_rel": orth_rel}
        y = (pc["coeff_matrix"] @ x_vec).astype(np.float64)
        return {"ok": True, "code": "PARTIAL_QUERY_OK", "y": y.tolist(), "orth_residual_rel": orth_rel}

    def export_bridge_bytes(
        self,
        factor_target_id: str,
        intended_recipient: str,
        version: int,
        cumulative_target_id: Optional[str] = None,
    ) -> bytes:
        if factor_target_id not in self.own_factors:
            raise KeyError(f"Donor missing committed factor {factor_target_id}")
        frec = self.own_factors[factor_target_id]
        if self.topology == TOPOLOGY_ADJACENT:
            coeff = frec["coeff_matrix"]
            kind = "standalone_factor"
            btid = factor_target_id
        else:
            if factor_target_id not in self.own_cumulative_maps:
                raise KeyError(f"Donor missing own cumulative composition for {factor_target_id}")
            coeff = self.own_cumulative_maps[factor_target_id]
            kind = "cumulative_product"
            btid = cumulative_target_id or factor_target_id.replace("M", "C", 1)

        raw = encode_bridge_wire(
            bridge_id=f"br_{self.topology[:3]}_{self.role}_{btid}_v{version}",
            donor_role=self.role,
            donor_id=f"worker_{self.role}",
            intended_recipient=intended_recipient,
            topology=self.topology,
            target_id=btid,
            bridge_identity_kind=kind,
            constituent_factor_id=factor_target_id,
            version=int(version),
            generation=int(self.max_generation),
            dependency_ids=list(frec["dependency_ids"]),
            coeff_matrix=coeff,
            uncertainty_record=frec["uncertainty_record"],
            domain_info={"full_domain": True, "d": self.d, "topology": self.topology},
        )
        self.counters["bridge_bytes_out"] += len(raw)
        return raw

    def export_public_read_view(self, target_id: str) -> Dict[str, Any]:
        if target_id not in self.own_factors:
            return {"present": False, "target_id": target_id}
        rec = self.own_factors[target_id]
        out: Dict[str, Any] = {
            "present": True,
            "target_id": target_id,
            "role": self.role,
            "topology": self.topology,
            "coeff_matrix": rec["coeff_matrix"].copy(),
            "coeff_sha256": sha256_bytes(np.ascontiguousarray(rec["coeff_matrix"]).tobytes()),
            "version": rec["version"],
            "dependency_ids": list(rec["dependency_ids"]),
            "bridge_used_id": rec.get("bridge_used_id"),
            "uncertainty_record": copy.deepcopy(rec["uncertainty_record"]),
            "generation": rec["generation"],
        }
        if target_id in self.own_cumulative_maps:
            out["cumulative_coeff_matrix"] = self.own_cumulative_maps[target_id].copy()
        return out

    def create_post_commit_readonly_fork(self, target_id: str) -> "LearnerWorker":
        """Standalone read-only post-acquisition execution fork: keeps only materialized function + probes, zero donor access."""
        if target_id not in self.own_factors:
            raise KeyError(f"Cannot fork before committing {target_id}")
        fork = LearnerWorker(role=self.role, d=self.d, topology=self.topology, max_generation=self.max_generation)
        rec = self.own_factors[target_id]
        fork.own_factors[target_id] = {
            "target_id": target_id,
            "role": self.role,
            "topology": self.topology,
            "coeff_matrix": rec["coeff_matrix"].copy(),
            "version": rec["version"],
            "dependency_ids": list(rec["dependency_ids"]),
            "uncertainty_record": copy.deepcopy(rec["uncertainty_record"]),
            "generation": rec["generation"],
        }
        if target_id in self.prior_probes:
            p = self.prior_probes[target_id]
            fork.prior_probes[target_id] = {
                "probe_X": p["probe_X"].copy(),
                "expected_Y": p["expected_Y"].copy(),
                "expected_sha256": p["expected_sha256"],
            }
        fork.set_donor_channel(False, False)
        fork.readonly_execution_only = True
        return fork

    def execute_readonly_queries(self, target_id: str, Z: np.ndarray) -> Dict[str, Any]:
        if target_id not in self.own_factors:
            return {"ok": False, "code": "MISSING_TARGET"}
        coeff = self.own_factors[target_id]["coeff_matrix"]
        pre_sha = sha256_bytes(np.ascontiguousarray(coeff).tobytes())
        Y_out = (coeff @ Z).astype(np.float64)
        post_sha = sha256_bytes(np.ascontiguousarray(coeff).tobytes())
        return {
            "ok": True,
            "Y_out": Y_out,
            "pre_coeff_sha256": pre_sha,
            "post_coeff_sha256": post_sha,
            "unchanged": (pre_sha == post_sha),
        }


class IpcWorkerSession:
    """Persistent OS subprocess session hosting Evaluator->Learner IPC over stdin/stdout JSON lines."""

    def __init__(self, script_path: pathlib.Path) -> None:
        self.proc = subprocess.Popen(
            [sys.executable, "-B", str(script_path), "--ipc-worker"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
        self.t0 = time.perf_counter()

    def call(self, cmd: Dict[str, Any]) -> Dict[str, Any]:
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(json.dumps(cmd, separators=(",", ":")) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            err = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"IPC worker died: {err}")
        return json.loads(line)

    def close(self) -> Dict[str, Any]:
        resp = self.call({"op": "shutdown"})
        rc = self.proc.wait(timeout=5)
        resp["returncode"] = rc
        resp["wall_s"] = time.perf_counter() - self.t0
        return resp


def _run_ipc_worker_stdio() -> None:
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
            sys.stdout.write(json.dumps({"ok": True, "pid": os.getpid(), "os_peak_wss_bytes": pm["os_peak_wss_bytes"]}) + "\n")
            sys.stdout.flush()
            break
        wid = cmd["worker_id"]
        if op == "init":
            workers[wid] = LearnerWorker(cmd["role"], int(cmd["d"]), cmd["topology"], int(cmd.get("max_gen", 0)))
            resp = {"ok": True, "snapshot_hash": workers[wid].snapshot_hash()}
        elif op == "clone":
            dst_id = cmd["dst_id"]
            raw = workers[wid].export_full_state_bytes()
            workers[dst_id] = LearnerWorker.clone_from_state_bytes(raw)
            resp = {
                "ok": True,
                "src_hash": workers[wid].snapshot_hash(),
                "dst_hash": workers[dst_id].snapshot_hash(),
                "bytes": len(raw),
            }
        elif op == "advance_gen":
            workers[wid].advance_generation(int(cmd["gen"]))
            resp = {"ok": True}
        elif op == "authorize_audit_req":
            resp = workers[wid].authorize_audit_request(
                request_id=cmd["request_id"],
                target_id=cmd["target_id"],
                slot=int(cmd["slot"]),
                v=np.asarray(cmd["v"], dtype=np.float64),
                target_version=int(cmd.get("target_version", 1)),
                budget_limit=cmd.get("budget_limit"),
            )
        elif op == "ingest_obs_b64":
            resp = workers[wid].ingest_observation_bytes(base64.b64decode(cmd["payload_b64"].encode("ascii")))
        elif op == "admit_bridge_b64":
            resp = workers[wid].admit_bridge_bytes(
                base64.b64decode(cmd["payload_b64"].encode("ascii")),
                expected_predecessor_target=cmd.get("expected_predecessor_target"),
            )
        elif op == "remove_bridge":
            resp = workers[wid].remove_bridge(cmd["target_id"])
        elif op == "shadow_fit":
            resp = workers[wid].shadow_fit_target(
                target_id=cmd["target_id"],
                solver_mode=cmd.get("solver_mode", "svd"),
                bridge_target_id=cmd.get("bridge_target_id"),
                extra_param=cmd.get("extra_param"),
                apply_norm_projection=bool(cmd.get("apply_norm_projection", False)),
                materialize_partial=bool(cmd.get("materialize_partial", False)),
            )
        elif op == "commit_shadow":
            resp = workers[wid].commit_shadow(
                target_id=cmd["target_id"],
                uncertainty_record=cmd.get("uncertainty_record"),
                allow_overwrite=bool(cmd.get("allow_overwrite", False)),
                allow_partial=bool(cmd.get("allow_partial", False)),
                expected_candidate_sha256=cmd.get("expected_candidate_sha256"),
                expected_evidence_sha256=cmd.get("expected_evidence_sha256"),
                expected_shadow_version=cmd.get("expected_shadow_version"),
                require_cert_binding=bool(cmd.get("require_cert_binding", False)),
            )
        elif op == "read_admitted_audits":
            tid = cmd["target_id"]
            auds = [
                {
                    "event_id": o["event_id"],
                    "request_id": o.get("request_id"),
                    "slot": o.get("slot"),
                    "authority_seq": o["authority_seq"],
                    "obs_sha256": o.get("obs_sha256"),
                    "v": o["X"][:, 0].tolist(),
                    "y": o["Y"][:, 0].tolist(),
                }
                for o in workers[wid].admitted_observations.values()
                if o["target_id"] == tid and o["kind"] == "audit_direct"
            ]
            resp = {"ok": True, "audits": auds, "counters": workers[wid].counters}
        elif op == "mark_target_deferred":
            resp = workers[wid].mark_target_deferred(cmd["target_id"], cmd["reason"])
        elif op == "read_evidence_state":
            resp = {"ok": True, "state": workers[wid].get_evidence_state(), "counters": workers[wid].counters}
        elif op == "export_bridge_b64":
            raw = workers[wid].export_bridge_bytes(
                factor_target_id=cmd["factor_target_id"],
                intended_recipient=cmd["intended_recipient"],
                version=int(cmd["version"]),
                cumulative_target_id=cmd.get("cumulative_target_id"),
            )
            resp = {"ok": True, "payload_b64": base64.b64encode(raw).decode("ascii"), "bytes": len(raw)}
        elif op == "set_donor_channel":
            workers[wid].set_donor_channel(bool(cmd["enabled"]), bool(cmd.get("archive_enabled", True)))
            resp = {"ok": True}
        elif op == "create_readonly_fork":
            workers[cmd["dst_id"]] = workers[wid].create_post_commit_readonly_fork(cmd["target_id"])
            resp = {"ok": True, "snapshot_hash": workers[cmd["dst_id"]].snapshot_hash()}
        elif op == "readonly_query":
            Z = np.asarray(cmd["Z"], dtype=np.float64)
            qres = workers[wid].execute_readonly_queries(cmd["target_id"], Z)
            if qres.get("ok"):
                qres["Y_out"] = qres["Y_out"].tolist()
            resp = qres
        elif op == "read_view":
            v = workers[wid].export_public_read_view(cmd["target_id"])
            if v.get("present"):
                v["coeff_matrix"] = v["coeff_matrix"].tolist()
                if "cumulative_coeff_matrix" in v:
                    v["cumulative_coeff_matrix"] = v["cumulative_coeff_matrix"].tolist()
            resp = {"ok": True, "view": v, "counters": workers[wid].counters, "retention": workers[wid].verify_retention()}
        elif op == "drop":
            workers.pop(wid, None)
            resp = {"ok": True}
        else:
            resp = {"ok": False, "code": f"UNKNOWN_OP_{op}"}
        sys.stdout.write(json.dumps(resp, separators=(",", ":")) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    if "--ipc-worker" in sys.argv:
        _run_ipc_worker_stdio()
