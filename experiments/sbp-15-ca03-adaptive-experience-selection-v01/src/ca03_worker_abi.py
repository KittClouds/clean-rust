"""CA-3 Stateful Learner Worker ABI & Persistent OS IPC Subprocess Boundary.

Implements:
- Repaired monotonic authority sequence per source stream & strict request/response admission
  (`ExperienceRequest`, `ExperienceResponse`, non-noop design admission, candidate/evidence SHA-256 commit binding).
- `ExperienceBasis` versioned object: acquired address bases, canonical GF(2) span validation,
  basis transfer wire encoding/admission, basis invalidation/removal, and donor-off selector queries.
- Complete two-role state serialization/cloning and persistent stdio JSON-lines OS subprocess worker (`--ipc-worker`).
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "NUMEXPR_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import base64
import copy
import json
import pathlib
import subprocess
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

import numpy as np

from ca03_common import (
    RCOND_FIXED,
    TOPOLOGY_ADDRESS_BASIS,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    VALID_TOPOLOGIES,
    canonical_json_bytes,
    enforce_below_normal_priority,
    gf2_inv,
    gf2_rank_int_list,
    query_process_memory,
    sha256_bytes,
    svd_solve_right,
    vec_to_int_gf2,
)

WIRE_SCHEMA_VERSION = "ca03-wire-v1.0"
VALID_ROLES = {"A", "B"}
VALID_OBS_KINDS = {"direct", "composite", "audit_direct", "gf2_map"}


def encode_experience_request_wire(
    request_id: str,
    requester_id: str,
    role: str,
    target_id: str,
    target_version: int,
    slot: int,
    query_payload: List[Any],
    query_kind: str,
    authority_seq: int,
    budget_limit: Optional[int] = None,
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "experience_request",
        "request_id": str(request_id),
        "requester_id": str(requester_id),
        "role": str(role),
        "target_id": str(target_id),
        "target_version": int(target_version),
        "slot": int(slot),
        "query_kind": str(query_kind),
        "authority_seq": int(authority_seq),
        "budget_limit": None if budget_limit is None else int(budget_limit),
        "query_payload": query_payload,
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
    request_id: Optional[str] = None,
    target_version: Optional[int] = None,
    slot: Optional[int] = None,
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "experience_response",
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
        "request_id": request_id,
        "target_version": target_version,
        "slot": slot,
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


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
        "msg_type": "bridge",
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
        "dependency_ids": list(dependency_ids),
        "d": int(coeff_matrix.shape[0]),
        "coeff_matrix": coeff_matrix.tolist(),
        "uncertainty_record": uncertainty_record,
        "domain_info": domain_info,
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


def encode_experience_basis_wire(
    basis_id: str,
    owner_role: str,
    intended_recipient: str,
    version: int,
    generation: int,
    d: int,
    addresses: List[int],
    canonical_vectors: np.ndarray,
    encoding_mode: str,
    mapping_epoch: int,
    provenance: Dict[str, Any],
) -> bytes:
    core = {
        "schema_version": WIRE_SCHEMA_VERSION,
        "msg_type": "experience_basis",
        "basis_id": str(basis_id),
        "owner_role": str(owner_role),
        "intended_recipient": str(intended_recipient),
        "version": int(version),
        "generation": int(generation),
        "d": int(d),
        "addresses": [int(a) for a in addresses],
        "canonical_vectors": np.asarray(canonical_vectors, dtype=np.uint8).tolist(),
        "encoding_mode": str(encoding_mode),
        "mapping_epoch": int(mapping_epoch),
        "provenance": provenance,
    }
    env = dict(core)
    env["checksum_sha256"] = sha256_bytes(canonical_json_bytes(core))
    return canonical_json_bytes(env)


class EvaluatorExperienceGate:
    """Strictly exogenous Evaluator oracle enforcing request checksums, budgets, and monotone authority sequences."""

    def __init__(self) -> None:
        self.seq_by_worker_source: Dict[str, int] = {}
        self.fulfilled_requests: set[str] = set()

    def _next_seq(self, worker_stream_key: str, source_id: str = "ev_aud") -> int:
        k = f"{worker_stream_key}::{source_id}"
        nxt = self.seq_by_worker_source.get(k, 19) + 1
        self.seq_by_worker_source[k] = nxt
        return nxt

    def fulfill_continuous_audit(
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
        if env.get("msg_type") != "experience_request" or env.get("schema_version") != WIRE_SCHEMA_VERSION:
            return {"ok": False, "code": "REQ_BAD_SCHEMA"}
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env.get("checksum_sha256") != sha256_bytes(canonical_json_bytes(core)):
            return {"ok": False, "code": "REQ_BAD_CHECKSUM"}
        rid = str(env["request_id"])
        if rid in self.fulfilled_requests:
            return {"ok": False, "code": "REQ_DUPLICATE_ID"}
        blim = env.get("budget_limit")
        if blim is not None and used_for_target >= int(blim):
            return {"ok": False, "code": "REQ_BUDGET_EXCEEDED"}
        v = np.asarray(env["query_payload"], dtype=np.float64).reshape(-1)
        d = int(true_M.shape[0])
        if v.shape != (d,) or not np.all(np.isfinite(v)) or float(np.linalg.norm(v)) < 1e-12:
            return {"ok": False, "code": "REQ_INVALID_DIRECTION"}
        self.fulfilled_requests.add(rid)
        seq = self._next_seq(worker_stream_key, source_id=source_id)
        y_a = true_M @ v + noise_vec
        eid = event_id or f"resp_{rid}"
        resp_bytes = encode_observation_wire(
            event_id=eid, source_id=source_id, role=str(env["role"]),
            target_id=str(env["target_id"]), topology=topology, generation=generation,
            authority_seq=seq, kind="audit_direct", X=v[:, None], Y=y_a[:, None],
            delivery_time=delivery_time, noise_declared_sigma=sigma,
            request_id=rid, target_version=int(env["target_version"]), slot=int(env["slot"]),
        )
        return {
            "ok": True, "code": "AUDIT_RESPONSE_GENERATED", "request_id": rid,
            "event_id": eid, "authority_seq": seq, "resp_bytes": resp_bytes,
            "resp_b64": base64.b64encode(resp_bytes).decode("ascii"), "bytes": len(resp_bytes),
        }


class LearnerWorker:
    """Role-local stateful learner with CA-3 ExperienceRequest/Response admission and ExperienceBasis state."""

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
        self.own_gf2_maps: Dict[str, Dict[str, Any]] = {}
        self.experience_bases: Dict[str, Dict[str, Any]] = {}
        self.admitted_bases: Dict[str, Dict[str, Any]] = {}
        self.shadow_candidates: Dict[str, Dict[str, Any]] = {}
        self.admitted_observations: Dict[str, Dict[str, Any]] = {}
        self.admitted_bridges: Dict[str, Dict[str, Any]] = {}
        self.seen_event_ids: set[str] = set()
        self.max_authority_seq: Dict[str, int] = {}
        self.max_bridge_version: Dict[str, int] = {}
        self.max_basis_version: Dict[str, int] = {}
        self.prior_probes: Dict[str, Dict[str, Any]] = {}
        self.pending_requests: Dict[str, Dict[str, Any]] = {}
        self.fulfilled_request_ids: set[str] = set()
        self.target_audit_counts: Dict[str, int] = {}
        self.next_req_seq: int = 1
        self.shadow_seq: int = 0
        self.donor_channel_enabled: bool = True
        self.donor_archive_enabled: bool = True
        self.readonly_execution_only: bool = False
        self.counters: Dict[str, int] = {
            "external_obs_bytes_in": 0, "audit_obs_bytes_in": 0, "audit_req_bytes_out": 0,
            "bridge_bytes_in": 0, "bridge_bytes_out": 0, "basis_bytes_in": 0, "basis_bytes_out": 0,
            "obs_accepted": 0, "obs_rejected": 0, "obs_noop": 0,
            "reqs_authorized": 0, "reqs_rejected": 0, "audits_admitted": 0, "audits_rejected": 0,
            "audits_used_in_fit": 0, "cert_rejected": 0, "bridge_accepted": 0, "bridge_rejected": 0,
            "basis_committed": 0, "basis_admitted": 0, "basis_rejected": 0,
            "shadow_fits": 0, "commits_ok": 0, "commits_rejected": 0,
            "donor_access_denied": 0, "retention_passed": 0, "retention_failed": 0,
        }

    def set_donor_channel(self, enabled: bool, archive_enabled: bool = True) -> None:
        self.donor_channel_enabled = bool(enabled)
        self.donor_archive_enabled = bool(archive_enabled)

    def advance_generation(self, new_gen: int) -> None:
        if int(new_gen) < self.max_generation:
            raise ValueError("Cannot regress worker generation")
        self.max_generation = int(new_gen)

    def snapshot_hash(self) -> str:
        state = {
            "role": self.role, "d": self.d, "topology": self.topology, "max_generation": self.max_generation,
            "readonly_execution_only": self.readonly_execution_only,
            "own_factors": {k: {"coeff_matrix": v["coeff_matrix"].tolist(), "version": v["version"]} for k, v in sorted(self.own_factors.items())},
            "own_gf2_maps": {k: {"W": v["W"].tolist(), "version": v["version"]} for k, v in sorted(self.own_gf2_maps.items())},
            "experience_bases": {k: {"basis_sha256": v["basis_sha256"], "version": v["version"]} for k, v in sorted(self.experience_bases.items())},
            "admitted_bases": {k: {"basis_sha256": v["checksum_sha256"], "version": v["version"]} for k, v in sorted(self.admitted_bases.items())},
            "admitted_observations": sorted(self.admitted_observations.keys()),
            "admitted_bridges": {k: v["checksum_sha256"] for k, v in sorted(self.admitted_bridges.items())},
            "max_authority_seq": self.max_authority_seq,
            "pending_requests": sorted(self.pending_requests.keys()),
            "fulfilled_request_ids": sorted(self.fulfilled_request_ids),
            "shadow_seq": self.shadow_seq,
        }
        return sha256_bytes(canonical_json_bytes(state))

    def export_full_state_bytes(self) -> bytes:
        payload = {
            "role": self.role, "d": self.d, "topology": self.topology, "max_generation": self.max_generation,
            "own_factors": {k: {**v, "coeff_matrix": v["coeff_matrix"].tolist()} for k, v in self.own_factors.items()},
            "own_gf2_maps": {k: {**v, "W": v["W"].tolist(), "W_inv": None if v["W_inv"] is None else v["W_inv"].tolist()} for k, v in self.own_gf2_maps.items()},
            "experience_bases": {k: {**v, "canonical_vectors": v["canonical_vectors"].tolist()} for k, v in self.experience_bases.items()},
            "admitted_bases": {k: {**v, "canonical_vectors": v["canonical_vectors"].tolist()} for k, v in self.admitted_bases.items()},
            "admitted_observations": {k: {**v, "X": v["X"].tolist(), "Y": v["Y"].tolist()} for k, v in self.admitted_observations.items()},
            "admitted_bridges": {k: {**v, "coeff_matrix": v["coeff_matrix"].tolist()} for k, v in self.admitted_bridges.items()},
            "seen_event_ids": sorted(self.seen_event_ids),
            "max_authority_seq": dict(self.max_authority_seq),
            "max_bridge_version": dict(self.max_bridge_version),
            "max_basis_version": dict(self.max_basis_version),
            "prior_probes": {k: {**v, "probe_X": v["probe_X"].tolist(), "expected_Y": v["expected_Y"].tolist()} for k, v in self.prior_probes.items()},
            "pending_requests": dict(self.pending_requests),
            "fulfilled_request_ids": sorted(self.fulfilled_request_ids),
            "target_audit_counts": dict(self.target_audit_counts),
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
        w.own_factors = {k: {**v, "coeff_matrix": np.array(v["coeff_matrix"], dtype=np.float64)} for k, v in p["own_factors"].items()}
        w.own_gf2_maps = {k: {**v, "W": np.array(v["W"], dtype=np.uint8), "W_inv": None if v["W_inv"] is None else np.array(v["W_inv"], dtype=np.uint8)} for k, v in p["own_gf2_maps"].items()}
        w.experience_bases = {k: {**v, "canonical_vectors": np.array(v["canonical_vectors"], dtype=np.uint8)} for k, v in p["experience_bases"].items()}
        w.admitted_bases = {k: {**v, "canonical_vectors": np.array(v["canonical_vectors"], dtype=np.uint8)} for k, v in p["admitted_bases"].items()}
        w.admitted_observations = {k: {**v, "X": np.array(v["X"], dtype=np.float64), "Y": np.array(v["Y"], dtype=np.float64)} for k, v in p["admitted_observations"].items()}
        w.admitted_bridges = {k: {**v, "coeff_matrix": np.array(v["coeff_matrix"], dtype=np.float64)} for k, v in p["admitted_bridges"].items()}
        w.seen_event_ids = set(p["seen_event_ids"])
        w.max_authority_seq = dict(p["max_authority_seq"])
        w.max_bridge_version = dict(p["max_bridge_version"])
        w.max_basis_version = dict(p.get("max_basis_version", {}))
        w.prior_probes = {k: {**v, "probe_X": np.array(v["probe_X"], dtype=np.float64), "expected_Y": np.array(v["expected_Y"], dtype=np.float64)} for k, v in p["prior_probes"].items()}
        w.pending_requests = dict(p.get("pending_requests", {}))
        w.fulfilled_request_ids = set(p.get("fulfilled_request_ids", []))
        w.target_audit_counts = dict(p.get("target_audit_counts", {}))
        w.next_req_seq = int(p.get("next_req_seq", 1))
        w.shadow_seq = int(p.get("shadow_seq", 0))
        w.donor_channel_enabled = bool(p["donor_channel_enabled"])
        w.donor_archive_enabled = bool(p["donor_archive_enabled"])
        w.readonly_execution_only = bool(p["readonly_execution_only"])
        w.counters = dict(p["counters"])
        return w

    def authorize_audit_request(
        self, request_id: str, target_id: str, slot: int, v: np.ndarray,
        target_version: int = 1, budget_limit: Optional[int] = None,
    ) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            self.counters["reqs_rejected"] += 1
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED", "pre_hash": pre_hash, "post_hash": pre_hash}
        rid = str(request_id)
        if rid in self.pending_requests or rid in self.fulfilled_request_ids:
            self.counters["reqs_rejected"] += 1
            return {"ok": False, "code": "DUPLICATE_REQUEST_ID", "pre_hash": pre_hash, "post_hash": pre_hash}
        v_arr = np.asarray(v, dtype=np.float64).reshape(-1)
        if v_arr.shape != (self.d,) or not np.all(np.isfinite(v_arr)) or float(np.linalg.norm(v_arr)) < 1e-12:
            self.counters["reqs_rejected"] += 1
            return {"ok": False, "code": "INVALID_REQUEST_DIRECTION", "pre_hash": pre_hash, "post_hash": pre_hash}
        pend_n = sum(1 for pr in self.pending_requests.values() if pr["target_id"] == target_id)
        if budget_limit is not None and (self.target_audit_counts.get(target_id, 0) + pend_n) >= int(budget_limit):
            self.counters["reqs_rejected"] += 1
            return {"ok": False, "code": "AUDIT_BUDGET_EXCEEDED", "pre_hash": pre_hash, "post_hash": pre_hash}
        seq = self.next_req_seq
        self.next_req_seq += 1
        self.pending_requests[rid] = {
            "request_id": rid, "target_id": str(target_id), "target_version": int(target_version),
            "slot": int(slot), "v": v_arr.tolist(), "budget_limit": None if budget_limit is None else int(budget_limit),
        }
        req_bytes = encode_experience_request_wire(
            rid, f"worker_{self.role}", self.role, str(target_id), int(target_version), int(slot),
            v_arr.tolist(), "audit_direction", seq, budget_limit,
        )
        self.counters["reqs_authorized"] += 1
        self.counters["audit_req_bytes_out"] += len(req_bytes)
        return {"ok": True, "code": "REQUEST_AUTHORIZED", "request_id": rid, "req_b64": base64.b64encode(req_bytes).decode("ascii"), "bytes": len(req_bytes)}

    def _reject_obs(self, code: str, pre_hash: str) -> Dict[str, Any]:
        self.counters["obs_rejected"] += 1
        return {"accepted": False, "code": code, "pre_hash": pre_hash, "post_hash": self.snapshot_hash()}

    def ingest_observation_bytes(self, raw_bytes: bytes) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            return self._reject_obs("READONLY_EXECUTION_FORK_DENIED", pre_hash)
        try:
            env = json.loads(raw_bytes.decode("utf-8"))
        except Exception:
            return self._reject_obs("MALFORMED_JSON", pre_hash)
        if env.get("msg_type") != "experience_response" or env.get("schema_version") != WIRE_SCHEMA_VERSION:
            return self._reject_obs("MALFORMED_SCHEMA", pre_hash)
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env.get("checksum_sha256") != sha256_bytes(canonical_json_bytes(core)):
            return self._reject_obs("BAD_CHECKSUM", pre_hash)
        if env["topology"] != self.topology:
            return self._reject_obs("TOPOLOGY_MISMATCH", pre_hash)
        if env["role"] != self.role:
            return self._reject_obs("WRONG_ROLE", pre_hash)
        if int(env["generation"]) > self.max_generation:
            return self._reject_obs("FUTURE_GENERATION_REJECTED", pre_hash)
        eid = str(env["event_id"])
        if eid in self.seen_event_ids:
            return self._reject_obs("DUPLICATE_EVENT_ID", pre_hash)
        src = str(env["source_id"])
        seq = int(env["authority_seq"])
        if seq <= self.max_authority_seq.get(src, -1):
            return self._reject_obs("OBSOLETE_AUTHORITY_SEQ", pre_hash)
        X = np.asarray(env["X"], dtype=np.float64)
        Y = np.asarray(env["Y"], dtype=np.float64)
        if X.ndim != 2 or Y.ndim != 2 or X.shape[0] != self.d or Y.shape[0] != self.d or X.shape[1] != Y.shape[1]:
            return self._reject_obs("DIM_MISMATCH", pre_hash)
        if not (np.all(np.isfinite(X)) and np.all(np.isfinite(Y))):
            return self._reject_obs("NONFINITE_DATA", pre_hash)

        is_audit = (env["kind"] == "audit_direct")
        if is_audit:
            rid = env.get("request_id")
            if rid is None or rid not in self.pending_requests:
                self.counters["audits_rejected"] += 1
                return self._reject_obs("UNSOLICITED_AUDIT_REJECTED", pre_hash)
            pending = self.pending_requests[rid]
            if str(env["target_id"]) != pending["target_id"] or int(env.get("target_version", -1)) != pending["target_version"] or int(env.get("slot", -1)) != pending["slot"]:
                self.counters["audits_rejected"] += 1
                return self._reject_obs("REQUEST_METADATA_MISMATCH", pre_hash)
            if X.shape[1] > 0 and (X.shape != (self.d, 1) or float(np.linalg.norm(X[:, 0] - np.asarray(pending["v"]))) > 1e-12):
                self.counters["audits_rejected"] += 1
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
                self.pending_requests.pop(rid, None)
                self.fulfilled_request_ids.add(rid)
            self.counters["obs_noop"] += 1
            return {"accepted": True, "noop": True, "code": "VALID_NOOP", "pre_hash": pre_hash, "post_hash": self.snapshot_hash()}

        self.seen_event_ids.add(eid)
        self.max_authority_seq[src] = seq
        obs_sha = sha256_bytes(canonical_json_bytes({"event_id": eid, "target_id": str(env["target_id"]), "X": X.tolist(), "Y": Y.tolist()}))
        self.admitted_observations[eid] = {
            "event_id": eid, "source_id": src, "target_id": str(env["target_id"]),
            "topology": str(env["topology"]), "generation": int(env["generation"]), "authority_seq": seq,
            "kind": str(env["kind"]), "request_id": env.get("request_id"),
            "target_version": env.get("target_version"), "slot": env.get("slot"),
            "X": X, "Y": Y, "obs_sha256": obs_sha, "byte_len": len(raw_bytes),
        }
        self.counters["obs_accepted"] += 1
        if is_audit:
            rid = str(env["request_id"])
            self.pending_requests.pop(rid, None)
            self.fulfilled_request_ids.add(rid)
            self.target_audit_counts[str(env["target_id"])] = self.target_audit_counts.get(str(env["target_id"]), 0) + 1
            self.counters["audits_admitted"] += 1
        return {"accepted": True, "noop": False, "code": "ADMITTED", "event_id": eid, "obs_sha256": obs_sha, "byte_len": len(raw_bytes)}

    def admit_bridge_bytes(self, raw_bytes: bytes, expected_predecessor_target: Optional[str] = None) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            self.counters["bridge_rejected"] += 1
            return {"accepted": False, "code": "READONLY_EXECUTION_FORK_DENIED", "pre_hash": pre_hash, "post_hash": pre_hash}
        env = json.loads(raw_bytes.decode("utf-8"))
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env.get("checksum_sha256") != sha256_bytes(canonical_json_bytes(core)):
            self.counters["bridge_rejected"] += 1
            return {"accepted": False, "code": "BAD_CHECKSUM"}
        if env["intended_recipient"] != self.role:
            self.counters["bridge_rejected"] += 1
            return {"accepted": False, "code": "WRONG_RECIPIENT"}
        tid = str(env["target_id"])
        if expected_predecessor_target is not None and tid != expected_predecessor_target:
            self.counters["bridge_rejected"] += 1
            return {"accepted": False, "code": "WRONG_PREDECESSOR_TARGET"}
        ver = int(env["version"])
        if ver <= self.max_bridge_version.get(tid, 0):
            self.counters["bridge_rejected"] += 1
            return {"accepted": False, "code": "STALE_BRIDGE_VERSION"}
        self.max_bridge_version[tid] = ver
        self.admitted_bridges[tid] = {
            "bridge_id": str(env["bridge_id"]), "target_id": tid, "version": ver,
            "coeff_matrix": np.asarray(env["coeff_matrix"], dtype=np.float64),
            "checksum_sha256": str(env["checksum_sha256"]),
        }
        self.counters["bridge_bytes_in"] += len(raw_bytes)
        self.counters["bridge_accepted"] += 1
        return {"accepted": True, "code": "BRIDGE_ADMITTED", "bridge_id": str(env["bridge_id"]), "bytes": len(raw_bytes)}

    def verify_retention(self, exclude_target: Optional[str] = None) -> Dict[str, Any]:
        max_diff = 0.0
        for tid, rec in self.own_factors.items():
            if exclude_target == tid or tid not in self.prior_probes:
                continue
            p = self.prior_probes[tid]
            y_cur = rec["coeff_matrix"] @ p["probe_X"]
            max_diff = max(max_diff, float(np.max(np.abs(y_cur - p["expected_Y"]))))
        ok = (max_diff <= 1e-12)
        self.counters["retention_passed" if ok else "retention_failed"] += 1
        return {"ok": ok, "max_abs_diff": max_diff}

    def shadow_fit_target(self, target_id: str, bridge_target_id: Optional[str] = None) -> Dict[str, Any]:
        if self.readonly_execution_only:
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        self.counters["shadow_fits"] += 1
        obs_list = [o for o in self.admitted_observations.values() if o["target_id"] == target_id]
        if not obs_list:
            return {"ok": False, "code": "NO_ADMITTED_SUPPORT"}
        design_blocks, resp_blocks, audit_vs, audit_ys = [], [], [], []
        bridge_used_id, bridge_used_sha = None, None
        dep_ids = [o["event_id"] for o in obs_list]
        for o in obs_list:
            if o["kind"] in ("direct", "audit_direct"):
                design_blocks.append(o["X"])
                resp_blocks.append(o["Y"])
                if o["kind"] == "audit_direct":
                    audit_vs.append(o["X"])
                    audit_ys.append(o["Y"])
            elif o["kind"] == "composite":
                if bridge_target_id is None or bridge_target_id not in self.admitted_bridges:
                    return {"ok": False, "code": "MISSING_REQUIRED_BRIDGE"}
                br = self.admitted_bridges[bridge_target_id]
                bridge_used_id, bridge_used_sha = br["bridge_id"], br["checksum_sha256"]
                dep_ids.append(bridge_used_id)
                design_blocks.append(br["coeff_matrix"] @ o["X"])
                resp_blocks.append(o["Y"])
        A = np.hstack(design_blocks)
        Y = np.hstack(resp_blocks)
        B_hat, ok, info = svd_solve_right(A, Y, rcond=RCOND_FIXED)
        if not ok or B_hat is None:
            return {"ok": False, "code": f"FIT_FAILED_{info.get('reason', 'unknown')}", "info": info}
        V_aud = np.hstack(audit_vs) if audit_vs else np.zeros((self.d, 0))
        Y_aud = np.hstack(audit_ys) if audit_ys else np.zeros((self.d, 0))
        obs_pairs = [(o["event_id"], o["obs_sha256"]) for o in obs_list]
        cand_sha = sha256_bytes(canonical_json_bytes(B_hat.tolist()))
        ev_sha = sha256_bytes(canonical_json_bytes({"obs": obs_pairs, "bridge": [bridge_used_id, bridge_used_sha]}))
        self.shadow_seq += 1
        s_ver = self.shadow_seq
        self.shadow_candidates[target_id] = {
            "target_id": target_id, "coeff_matrix": B_hat, "candidate_sha256": cand_sha,
            "evidence_sha256": ev_sha, "shadow_version": s_ver,
            "dependency_ids": sorted(set(dep_ids)), "obs_event_ids_snapshot": [o["event_id"] for o in obs_list],
            "bridge_used_id": bridge_used_id, "bridge_used_sha256": bridge_used_sha,
            "info": info, "V_aud": V_aud, "Y_aud": Y_aud,
        }
        return {
            "ok": True, "code": "SHADOW_READY", "shadow_version": s_ver,
            "candidate_sha256": cand_sha, "evidence_sha256": ev_sha,
            "coeff_matrix": B_hat.tolist(), "admitted_audit_count": len(audit_vs),
            "audit_Vs": V_aud.tolist(), "audit_Ys": Y_aud.tolist(), "info": info,
        }

    def commit_shadow(
        self, target_id: str, uncertainty_record: Optional[Dict[str, Any]] = None,
        allow_overwrite: bool = False, expected_candidate_sha256: Optional[str] = None,
        expected_evidence_sha256: Optional[str] = None, expected_shadow_version: Optional[int] = None,
        require_cert_binding: bool = True,
    ) -> Dict[str, Any]:
        pre_hash = self.snapshot_hash()
        if self.readonly_execution_only:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        if (not allow_overwrite) and (target_id in self.own_factors):
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "UNAUTHORIZED_OVERWRITE"}
        cand = self.shadow_candidates.get(target_id)
        if cand is None:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "NO_SHADOW_CANDIDATE"}
        cur_ids = [o["event_id"] for o in self.admitted_observations.values() if o["target_id"] == target_id]
        if cur_ids != cand["obs_event_ids_snapshot"]:
            self.counters["commits_rejected"] += 1
            self.counters["cert_rejected"] += 1
            return {"ok": False, "code": "STALE_SHADOW_AGAINST_ADMITTED_OBS"}
        if require_cert_binding and (expected_candidate_sha256 is None or expected_evidence_sha256 is None or expected_shadow_version is None):
            self.counters["commits_rejected"] += 1
            self.counters["cert_rejected"] += 1
            return {"ok": False, "code": "MISSING_CERTIFICATE_BINDING"}
        if expected_shadow_version is not None and int(expected_shadow_version) != int(cand["shadow_version"]):
            self.counters["commits_rejected"] += 1
            self.counters["cert_rejected"] += 1
            return {"ok": False, "code": "STALE_CERTIFICATE_VERSION"}
        if expected_candidate_sha256 is not None and str(expected_candidate_sha256) != cand["candidate_sha256"]:
            self.counters["commits_rejected"] += 1
            self.counters["cert_rejected"] += 1
            return {"ok": False, "code": "CERTIFICATE_CANDIDATE_MISMATCH"}
        if expected_evidence_sha256 is not None and str(expected_evidence_sha256) != cand["evidence_sha256"]:
            self.counters["commits_rejected"] += 1
            self.counters["cert_rejected"] += 1
            return {"ok": False, "code": "CERTIFICATE_EVIDENCE_MISMATCH"}

        pre_ret = self.verify_retention(exclude_target=target_id if allow_overwrite else None)
        if not pre_ret["ok"]:
            self.counters["commits_rejected"] += 1
            return {"ok": False, "code": "PRIOR_RETENTION_BROKEN"}
        ver = (self.own_factors[target_id]["version"] + 1) if target_id in self.own_factors else 1
        self.own_factors[target_id] = {
            "target_id": target_id, "role": self.role, "topology": self.topology,
            "coeff_matrix": cand["coeff_matrix"].copy(), "candidate_sha256": cand["candidate_sha256"],
            "evidence_sha256": cand["evidence_sha256"], "version": ver,
            "dependency_ids": list(cand["dependency_ids"]),
            "uncertainty_record": copy.deepcopy(uncertainty_record or {"model": "bound"}),
            "generation": self.max_generation,
        }
        probe_X = np.eye(self.d, dtype=np.float64)
        exp_Y = cand["coeff_matrix"] @ probe_X
        self.prior_probes[target_id] = {"probe_X": probe_X, "expected_Y": exp_Y, "expected_sha256": sha256_bytes(exp_Y.tobytes())}
        post_ret = self.verify_retention(exclude_target=target_id if allow_overwrite else None)
        self.counters["audits_used_in_fit"] += int(cand["V_aud"].shape[1])
        self.counters["commits_ok"] += 1
        return {"ok": True, "code": "COMMITTED", "version": ver, "retention": post_ret, "post_hash": self.snapshot_hash()}

    # --- ExperienceBasis ABI for discrete GF(2) address selection & Stage E reciprocal tests ---

    def commit_experience_basis(
        self, basis_id: str, addresses: List[int], canonical_vectors: np.ndarray,
        version: int = 1, encoding_mode: str = "canonical", mapping_epoch: int = 0,
        provenance: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        if self.readonly_execution_only:
            self.counters["basis_rejected"] += 1
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        V = np.asarray(canonical_vectors, dtype=np.uint8) & 1
        if V.shape[0] != self.d or V.shape[1] < self.d:
            self.counters["basis_rejected"] += 1
            return {"ok": False, "code": "BASIS_INSUFFICIENT_COLUMNS"}
        rk = gf2_rank_int_list([vec_to_int_gf2(V[:, c]) for c in range(V.shape[1])])
        if rk < self.d:
            self.counters["basis_rejected"] += 1
            return {"ok": False, "code": "BASIS_RANK_DEFICIENT", "rank": rk}
        b_sha = sha256_bytes(canonical_json_bytes({"addresses": [int(a) for a in addresses], "V": V.tolist(), "mode": encoding_mode, "epoch": mapping_epoch}))
        self.experience_bases[basis_id] = {
            "basis_id": basis_id, "version": int(version), "d": self.d,
            "addresses": [int(a) for a in addresses], "canonical_vectors": V.copy(),
            "encoding_mode": encoding_mode, "mapping_epoch": int(mapping_epoch),
            "basis_sha256": b_sha, "provenance": provenance or {},
        }
        self.counters["basis_committed"] += 1
        return {"ok": True, "code": "BASIS_COMMITTED", "basis_sha256": b_sha, "rank": rk}

    def export_experience_basis_bytes(self, basis_id: str, intended_recipient: str) -> bytes:
        b = self.experience_bases[basis_id]
        raw = encode_experience_basis_wire(
            basis_id=b["basis_id"], owner_role=self.role, intended_recipient=intended_recipient,
            version=b["version"], generation=self.max_generation, d=self.d,
            addresses=b["addresses"], canonical_vectors=b["canonical_vectors"],
            encoding_mode=b["encoding_mode"], mapping_epoch=b["mapping_epoch"],
            provenance=b["provenance"],
        )
        self.counters["basis_bytes_out"] += len(raw)
        return raw

    def admit_experience_basis_bytes(self, raw_bytes: bytes) -> Dict[str, Any]:
        if self.readonly_execution_only:
            self.counters["basis_rejected"] += 1
            return {"accepted": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        env = json.loads(raw_bytes.decode("utf-8"))
        core = {k: v for k, v in env.items() if k != "checksum_sha256"}
        if env.get("checksum_sha256") != sha256_bytes(canonical_json_bytes(core)):
            self.counters["basis_rejected"] += 1
            return {"accepted": False, "code": "BAD_BASIS_CHECKSUM"}
        if env["intended_recipient"] != self.role or int(env["d"]) != self.d:
            self.counters["basis_rejected"] += 1
            return {"accepted": False, "code": "BASIS_RECIPIENT_OR_DIM_MISMATCH"}
        bid = str(env["basis_id"])
        ver = int(env["version"])
        if ver <= self.max_basis_version.get(bid, 0):
            self.counters["basis_rejected"] += 1
            return {"accepted": False, "code": "STALE_BASIS_VERSION"}
        V = np.asarray(env["canonical_vectors"], dtype=np.uint8) & 1
        rk = gf2_rank_int_list([vec_to_int_gf2(V[:, c]) for c in range(V.shape[1])])
        if rk < self.d:
            self.counters["basis_rejected"] += 1
            return {"accepted": False, "code": "ADMITTED_BASIS_RANK_DEFICIENT", "rank": rk}
        self.max_basis_version[bid] = ver
        self.admitted_bases[bid] = {
            "basis_id": bid, "version": ver, "addresses": [int(a) for a in env["addresses"]],
            "canonical_vectors": V, "encoding_mode": env["encoding_mode"],
            "mapping_epoch": int(env["mapping_epoch"]), "checksum_sha256": str(env["checksum_sha256"]),
        }
        self.counters["basis_bytes_in"] += len(raw_bytes)
        self.counters["basis_admitted"] += 1
        return {"accepted": True, "code": "BASIS_ADMITTED", "basis_id": bid, "bytes": len(raw_bytes)}

    def commit_gf2_map(self, target_id: str, W_hat: np.ndarray, version: int = 1) -> Dict[str, Any]:
        if self.readonly_execution_only:
            return {"ok": False, "code": "READONLY_EXECUTION_FORK_DENIED"}
        W_u8 = (np.asarray(W_hat, dtype=np.uint8) & 1).copy()
        W_inv = gf2_inv(W_u8)
        self.own_gf2_maps[target_id] = {"target_id": target_id, "W": W_u8, "W_inv": W_inv, "invertible": (W_inv is not None), "version": int(version)}
        self.counters["commits_ok"] += 1
        return {"ok": True, "invertible": (W_inv is not None)}

    def select_address_outside_hyperplane(self, basis_id: str, h_vec: np.ndarray, use_admitted: bool = True) -> Optional[int]:
        store = self.admitted_bases if use_admitted else self.experience_bases
        b = store.get(basis_id)
        if b is None:
            return None
        V = b["canonical_vectors"]
        h = (np.asarray(h_vec, dtype=np.uint8) & 1).reshape(-1)
        for col, addr in enumerate(b["addresses"]):
            if int((h @ V[:, col]) & 1) == 1:
                return int(addr)
        return None

    def export_public_read_view(self, target_id: str) -> Dict[str, Any]:
        if target_id not in self.own_factors:
            return {"present": False, "target_id": target_id}
        rec = self.own_factors[target_id]
        return {"present": True, "target_id": target_id, "coeff_matrix": rec["coeff_matrix"].copy(), "version": rec["version"]}

    def create_readonly_selector_fork(self, basis_id: str) -> "LearnerWorker":
        """Read-only standalone selector fork retaining ONLY committed/admitted selector basis, zero donor channel."""
        fork = LearnerWorker(self.role, self.d, self.topology, self.max_generation)
        if basis_id in self.experience_bases:
            b = self.experience_bases[basis_id]
            fork.experience_bases[basis_id] = {**b, "canonical_vectors": b["canonical_vectors"].copy(), "addresses": list(b["addresses"])}
        if basis_id in self.admitted_bases:
            b = self.admitted_bases[basis_id]
            fork.admitted_bases[basis_id] = {**b, "canonical_vectors": b["canonical_vectors"].copy(), "addresses": list(b["addresses"])}
        fork.set_donor_channel(False, False)
        fork.readonly_execution_only = True
        return fork

    def export_bridge_bytes(self, factor_target_id: str, intended_recipient: str, version: int) -> bytes:
        frec = self.own_factors[factor_target_id]
        raw = encode_bridge_wire(
            bridge_id=f"br_{self.topology[:3]}_{self.role}_{factor_target_id}_v{version}",
            donor_role=self.role, donor_id=f"worker_{self.role}", intended_recipient=intended_recipient,
            topology=self.topology, target_id=factor_target_id, bridge_identity_kind="standalone_factor",
            constituent_factor_id=factor_target_id, version=int(version), generation=int(self.max_generation),
            dependency_ids=list(frec["dependency_ids"]), coeff_matrix=frec["coeff_matrix"],
            uncertainty_record=frec["uncertainty_record"], domain_info={"full_domain": True, "d": self.d},
        )
        self.counters["bridge_bytes_out"] += len(raw)
        return raw


class IpcWorkerSession:
    """Persistent OS subprocess session hosting CA-3 Evaluator->Learner IPC over stdin/stdout JSON lines."""

    def __init__(self, script_path: pathlib.Path) -> None:
        self.proc = subprocess.Popen(
            [sys.executable, "-B", str(script_path), "--ipc-worker"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1,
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
            dst = cmd["dst_id"]
            raw = workers[wid].export_full_state_bytes()
            workers[dst] = LearnerWorker.clone_from_state_bytes(raw)
            resp = {"ok": True, "src_hash": workers[wid].snapshot_hash(), "dst_hash": workers[dst].snapshot_hash(), "bytes": len(raw)}
        elif op == "authorize_audit_req":
            resp = workers[wid].authorize_audit_request(
                cmd["request_id"], cmd["target_id"], int(cmd["slot"]),
                np.asarray(cmd["v"], dtype=np.float64), int(cmd.get("target_version", 1)), cmd.get("budget_limit"),
            )
        elif op == "ingest_obs_b64":
            resp = workers[wid].ingest_observation_bytes(base64.b64decode(cmd["payload_b64"].encode("ascii")))
        elif op == "export_bridge_b64":
            raw = workers[wid].export_bridge_bytes(cmd["factor_target_id"], cmd["intended_recipient"], int(cmd["version"]))
            resp = {"ok": True, "payload_b64": base64.b64encode(raw).decode("ascii"), "bytes": len(raw)}
        elif op == "admit_bridge_b64":
            resp = workers[wid].admit_bridge_bytes(base64.b64decode(cmd["payload_b64"].encode("ascii")), cmd.get("expected_predecessor_target"))
        elif op == "shadow_fit":
            resp = workers[wid].shadow_fit_target(cmd["target_id"], cmd.get("bridge_target_id"))
        elif op == "commit_shadow":
            resp = workers[wid].commit_shadow(
                cmd["target_id"], cmd.get("uncertainty_record"), bool(cmd.get("allow_overwrite", False)),
                cmd.get("expected_candidate_sha256"), cmd.get("expected_evidence_sha256"),
                cmd.get("expected_shadow_version"), bool(cmd.get("require_cert_binding", True)),
            )
        elif op == "read_view":
            v = workers[wid].export_public_read_view(cmd["target_id"])
            if v.get("present"):
                v["coeff_matrix"] = v["coeff_matrix"].tolist()
            resp = {"ok": True, "view": v, "counters": workers[wid].counters, "retention": workers[wid].verify_retention()}
        elif op == "read_admitted_audits":
            tid = cmd["target_id"]
            auds = [{"event_id": o["event_id"], "v": o["X"][:, 0].tolist(), "y": o["Y"][:, 0].tolist()} for o in workers[wid].admitted_observations.values() if o["target_id"] == tid and o["kind"] == "audit_direct"]
            resp = {"ok": True, "audits": auds}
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
