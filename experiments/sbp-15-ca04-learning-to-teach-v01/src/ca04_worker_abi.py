"""CA-4 Isolated Worker ABI: GF(2) IPC Participants, Linear Recipient Public Port, & TeachingArtifact Executor."""
from __future__ import annotations

import json
import pathlib
import subprocess
import sys
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from ca04_common import (
    canonical_json_bytes,
    gf2_inv,
    gf2_rank_int_list,
    gf2_solve_right,
    int_to_vec_gf2,
    sha256_bytes,
    vec_to_int_gf2,
)


# ==============================================================================
# 1. PHASE P0: ISOLATED GF(2) WORLD ORACLE & INDEPENDENT PARTICIPANT ABI
# ==============================================================================


class GF2WorldOracle:
    """Evaluates hidden GF(2) mappings and matrix actions; exposes ONLY lawful public queries."""

    def __init__(self, d: int, pi0: np.ndarray, pi2: np.ndarray, W: np.ndarray, W_prime: np.ndarray) -> None:
        self._d = int(d)
        self._pi0 = np.asarray(pi0, dtype=np.int32).copy()
        self._pi2 = np.asarray(pi2, dtype=np.int32).copy()
        self._W = np.asarray(W, dtype=np.uint8).copy() & 1
        self._W_prime = np.asarray(W_prime, dtype=np.uint8).copy() & 1
        self.query_log: List[Dict[str, Any]] = []

    @property
    def dim(self) -> int:
        return self._d

    @property
    def n_addrs(self) -> int:
        return (1 << self._d) - 1

    def query_address(self, epoch_tag: str, addr: int, actor: str = "unknown") -> np.ndarray:
        a = int(addr)
        if a < 0 or a >= self.n_addrs:
            raise ValueError(f"Address out of range: {a}")
        self.query_log.append({"op": "query_address", "epoch": epoch_tag, "addr": a, "actor": actor})
        if epoch_tag == "pi0":
            return int_to_vec_gf2(int(self._pi0[a]), self._d)
        if epoch_tag == "pi2_canonical":
            return int_to_vec_gf2(int(self._pi2[a]), self._d)
        if epoch_tag == "pi2_encoded_W":
            x = int_to_vec_gf2(int(self._pi2[a]), self._d)
            return ((self._W @ x) & 1).astype(np.uint8)
        raise ValueError(f"Unsupported epoch_tag: {epoch_tag}")

    def query_map_action(self, map_tag: str, x_vec: np.ndarray, actor: str = "unknown") -> np.ndarray:
        xv = np.asarray(x_vec, dtype=np.uint8).reshape(self._d) & 1
        self.query_log.append({"op": "query_map_action", "map": map_tag, "actor": actor})
        if map_tag == "W":
            return ((self._W @ xv) & 1).astype(np.uint8)
        if map_tag == "W_prime":
            return ((self._W_prime @ xv) & 1).astype(np.uint8)
        raise ValueError(f"Unsupported map_tag: {map_tag}")

    def evaluator_verify_recovered_map(self, map_tag: str, candidate: Optional[np.ndarray]) -> bool:
        if candidate is None:
            return False
        target = self._W if map_tag == "W" else self._W_prime
        return candidate.shape == target.shape and bool(np.array_equal(candidate & 1, target))

    def evaluator_check_hyperplane_escape(self, epoch_tag: str, addr: Optional[int], h: np.ndarray) -> bool:
        if addr is None or addr < 0 or addr >= self.n_addrs:
            return False
        perm = self._pi0 if epoch_tag == "pi0" else self._pi2
        x = int_to_vec_gf2(int(perm[int(addr)]), self._d)
        return int((np.asarray(h, dtype=np.uint8) @ x) & 1) == 1


class GF2Participant:
    """Autonomous GF(2) participant with isolated local state and strict JSON-bytes wire admission."""

    def __init__(self, participant_id: str, d: int) -> None:
        self.participant_id = str(participant_id)
        self.d = int(d)
        self.own_bases: Dict[str, Dict[str, Any]] = {}
        self.admitted_bases: Dict[str, Dict[str, Any]] = {}
        self.own_maps: Dict[str, Dict[str, Any]] = {}
        self.admitted_bridges: Dict[str, Dict[str, Any]] = {}
        self.deferred_events: List[Dict[str, Any]] = []
        self.costs = {
            "cal_queries": 0,
            "target_queries": 0,
            "probe_queries": 0,
            "wire_bytes_sent": 0,
            "wire_bytes_received": 0,
            "fit_solves": 0,
            "state_commits": 0,
            "admissions_accepted": 0,
            "admissions_rejected": 0,
            "deferrals": 0,
        }

    def snapshot_json(self) -> Dict[str, Any]:
        return {
            "participant_id": self.participant_id,
            "d": self.d,
            "own_bases": {
                k: {
                    "addrs": list(v["addrs"]),
                    "vecs": v["vecs"].tolist(),
                    "version": v["version"],
                    "encoding_mode": v["encoding_mode"],
                    "mapping_epoch": v["mapping_epoch"],
                    "valid": v["valid"],
                }
                for k, v in self.own_bases.items()
            },
            "admitted_bases": {
                k: {
                    "addrs": list(v["addrs"]),
                    "vecs": v["vecs"].tolist(),
                    "version": v["version"],
                    "encoding_mode": v["encoding_mode"],
                    "mapping_epoch": v["mapping_epoch"],
                    "valid": v["valid"],
                    "origin": v["origin"],
                }
                for k, v in self.admitted_bases.items()
            },
            "own_maps": {
                k: {"M": v["M"].tolist(), "version": v["version"], "valid": v["valid"]}
                for k, v in self.own_maps.items()
            },
            "admitted_bridges": {
                k: {"M": v["M"].tolist(), "version": v["version"], "valid": v["valid"], "origin": v["origin"]}
                for k, v in self.admitted_bridges.items()
            },
            "deferred_events": list(self.deferred_events),
            "costs": dict(self.costs),
        }

    @classmethod
    def from_snapshot_json(cls, snap: Dict[str, Any]) -> "GF2Participant":
        obj = cls(snap["participant_id"], int(snap["d"]))
        for k, v in snap.get("own_bases", {}).items():
            obj.own_bases[k] = {
                "addrs": list(v["addrs"]),
                "vecs": np.asarray(v["vecs"], dtype=np.uint8),
                "version": int(v["version"]),
                "encoding_mode": str(v["encoding_mode"]),
                "mapping_epoch": str(v["mapping_epoch"]),
                "valid": bool(v["valid"]),
            }
        for k, v in snap.get("admitted_bases", {}).items():
            obj.admitted_bases[k] = {
                "addrs": list(v["addrs"]),
                "vecs": np.asarray(v["vecs"], dtype=np.uint8),
                "version": int(v["version"]),
                "encoding_mode": str(v["encoding_mode"]),
                "mapping_epoch": str(v["mapping_epoch"]),
                "valid": bool(v["valid"]),
                "origin": str(v["origin"]),
            }
        for k, v in snap.get("own_maps", {}).items():
            obj.own_maps[k] = {"M": np.asarray(v["M"], dtype=np.uint8), "version": int(v["version"]), "valid": bool(v["valid"])}
        for k, v in snap.get("admitted_bridges", {}).items():
            obj.admitted_bridges[k] = {
                "M": np.asarray(v["M"], dtype=np.uint8),
                "version": int(v["version"]),
                "valid": bool(v["valid"]),
                "origin": str(v["origin"]),
            }
        obj.deferred_events = list(snap.get("deferred_events", []))
        obj.costs.update(snap.get("costs", {}))
        return obj

    def acquire_selector(
        self,
        basis_id: str,
        queried_addrs: Sequence[int],
        queried_vecs: Sequence[np.ndarray],
        total_cal_queries: int,
        encoding_mode: str,
        mapping_epoch: str,
        version: int = 1,
    ) -> Dict[str, Any]:
        """Rank-selects d independent observations from the participant's own received stream and commits ExperienceBasis."""
        self.costs["cal_queries"] += int(total_cal_queries)
        masks: List[int] = []
        kept_addrs: List[int] = []
        kept_vecs: List[np.ndarray] = []
        rk = 0
        for a, vec in zip(queried_addrs, queried_vecs):
            v = np.asarray(vec, dtype=np.uint8) & 1
            m = vec_to_int_gf2(v)
            if gf2_rank_int_list(masks + [m]) > rk:
                masks.append(m)
                kept_addrs.append(int(a))
                kept_vecs.append(v)
                rk += 1
            if rk == self.d:
                break
        if rk < self.d:
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "acquire_selector", "basis_id": basis_id, "reason": "insufficient_rank"})
            return {"committed": False, "reason": "insufficient_rank", "rank": rk}
        V = np.column_stack(kept_vecs).astype(np.uint8)
        self.own_bases[basis_id] = {
            "addrs": kept_addrs,
            "vecs": V,
            "version": int(version),
            "encoding_mode": encoding_mode,
            "mapping_epoch": mapping_epoch,
            "valid": True,
        }
        self.costs["state_commits"] += 1
        return {"committed": True, "basis_id": basis_id, "addrs": kept_addrs, "rank": rk, "version": int(version)}

    def export_selector_bytes(self, basis_id: str) -> bytes:
        if basis_id not in self.own_bases:
            raise KeyError(f"Unknown own basis {basis_id}")
        b = self.own_bases[basis_id]
        payload = {
            "kind": "experience_basis_v1",
            "origin": self.participant_id,
            "basis_id": basis_id,
            "d": self.d,
            "addrs": list(b["addrs"]),
            "vecs": b["vecs"].tolist(),
            "version": b["version"],
            "encoding_mode": b["encoding_mode"],
            "mapping_epoch": b["mapping_epoch"],
        }
        payload["sha256"] = sha256_bytes(canonical_json_bytes(payload))
        raw = canonical_json_bytes(payload)
        self.costs["wire_bytes_sent"] += len(raw)
        return raw

    def admit_selector_bytes(self, raw: Optional[bytes], expected_encoding: Optional[str] = "canonical") -> Dict[str, Any]:
        if raw is None or len(raw) == 0:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "admit_selector", "reason": "withheld_or_empty"})
            return {"accepted": False, "reason": "withheld_or_empty"}
        self.costs["wire_bytes_received"] += len(raw)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "admit_selector", "reason": "malformed_json"})
            return {"accepted": False, "reason": "malformed_json"}
        if not isinstance(payload, dict) or payload.get("kind") != "experience_basis_v1":
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "invalid_kind"}
        chk = str(payload.get("sha256", ""))
        body_no_chk = {k: v for k, v in payload.items() if k != "sha256"}
        if chk != sha256_bytes(canonical_json_bytes(body_no_chk)):
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "admit_selector", "reason": "checksum_mismatch"})
            return {"accepted": False, "reason": "checksum_mismatch"}
        if int(payload.get("d", -1)) != self.d:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "dimension_mismatch"}
        vecs = np.asarray(payload.get("vecs", []), dtype=np.uint8)
        addrs = list(payload.get("addrs", []))
        if vecs.shape != (self.d, self.d) or len(addrs) != self.d or gf2_inv(vecs) is None:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "singular_or_shape_invalid"}
        enc_mode = str(payload.get("encoding_mode", ""))
        if expected_encoding is not None and enc_mode != expected_encoding:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "admit_selector", "reason": f"encoding_incompatible:{enc_mode}"})
            return {"accepted": False, "reason": f"encoding_incompatible:{enc_mode}"}
        bid = str(payload["basis_id"])
        self.admitted_bases[bid] = {
            "addrs": addrs,
            "vecs": vecs & 1,
            "version": int(payload["version"]),
            "encoding_mode": enc_mode,
            "mapping_epoch": str(payload["mapping_epoch"]),
            "valid": True,
            "origin": str(payload.get("origin", "unknown")),
        }
        self.costs["admissions_accepted"] += 1
        return {"accepted": True, "basis_id": bid}

    def select_addrs_for_full_fit(self, basis_id: str, from_admitted: bool = True) -> Optional[List[int]]:
        store = self.admitted_bases if from_admitted else self.own_bases
        b = store.get(basis_id)
        if b is None or not b.get("valid", False):
            self.costs["deferrals"] += 1
            return None
        return list(b["addrs"])

    def fit_and_commit_map_from_observations(
        self,
        map_id: str,
        X_obs: np.ndarray,
        Y_obs: np.ndarray,
        version: int = 1,
        target_queries_spent: Optional[int] = None,
    ) -> Dict[str, Any]:
        if target_queries_spent is not None:
            self.costs["target_queries"] += int(target_queries_spent)
        self.costs["fit_solves"] += 1
        W_hat, ok = gf2_solve_right(X_obs, Y_obs)
        if not ok or W_hat is None:
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "fit_map", "map_id": map_id, "reason": "rank_deficient_system"})
            return {"committed": False, "reason": "rank_deficient_system"}
        self.own_maps[map_id] = {"M": W_hat & 1, "version": int(version), "valid": True}
        self.costs["state_commits"] += 1
        return {"committed": True, "map_id": map_id, "version": int(version)}

    def export_inverse_bridge_bytes(self, map_id: str) -> bytes:
        if map_id not in self.own_maps or not self.own_maps[map_id]["valid"]:
            raise ValueError(f"Cannot export inverse from invalid or missing map {map_id}")
        rec = self.own_maps[map_id]
        M_inv = gf2_inv(rec["M"])
        if M_inv is None:
            raise ValueError(f"Committed map {map_id} is singular")
        payload = {
            "kind": "gf2_inverse_bridge_v1",
            "origin": self.participant_id,
            "map_id": map_id,
            "d": self.d,
            "M": M_inv.tolist(),
            "version": rec["version"],
        }
        payload["sha256"] = sha256_bytes(canonical_json_bytes(payload))
        raw = canonical_json_bytes(payload)
        self.costs["wire_bytes_sent"] += len(raw)
        return raw

    def export_forward_bridge_bytes(self, map_id: str) -> bytes:
        """For E9 forward-only comparator: exports W (forward) instead of W^-1."""
        rec = self.own_maps[map_id]
        payload = {
            "kind": "gf2_forward_bridge_v1",
            "origin": self.participant_id,
            "map_id": map_id,
            "d": self.d,
            "M": rec["M"].tolist(),
            "version": rec["version"],
        }
        payload["sha256"] = sha256_bytes(canonical_json_bytes(payload))
        raw = canonical_json_bytes(payload)
        self.costs["wire_bytes_sent"] += len(raw)
        return raw

    def admit_bridge_bytes(self, raw: Optional[bytes], expected_kind: str = "gf2_inverse_bridge_v1") -> Dict[str, Any]:
        if raw is None or len(raw) == 0:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "withheld_or_empty"}
        self.costs["wire_bytes_received"] += len(raw)
        try:
            payload = json.loads(raw.decode("utf-8"))
        except Exception:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "malformed_json"}
        if not isinstance(payload, dict) or payload.get("kind") != expected_kind:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "invalid_kind"}
        chk = str(payload.get("sha256", ""))
        body_no_chk = {k: v for k, v in payload.items() if k != "sha256"}
        if chk != sha256_bytes(canonical_json_bytes(body_no_chk)):
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "checksum_mismatch"}
        M = np.asarray(payload.get("M", []), dtype=np.uint8)
        if M.shape != (self.d, self.d) or gf2_inv(M) is None:
            self.costs["admissions_rejected"] += 1
            self.costs["deferrals"] += 1
            return {"accepted": False, "reason": "singular_or_shape_invalid"}
        mid = str(payload["map_id"])
        self.admitted_bridges[mid] = {
            "M": M & 1,
            "version": int(payload["version"]),
            "valid": True,
            "origin": str(payload.get("origin", "unknown")),
            "kind": expected_kind,
        }
        self.costs["admissions_accepted"] += 1
        return {"accepted": True, "map_id": mid}

    def decode_encoded_stream_and_commit_selector(
        self,
        basis_id: str,
        queried_addrs: Sequence[int],
        encoded_vecs_Z: Sequence[np.ndarray],
        total_cal_queries: int,
        bridge_map_id: str,
        mapping_epoch: str,
        version: int = 2,
    ) -> Dict[str, Any]:
        """Decodes actual admitted encoded observations Z using admitted bridge M (X_hat = M @ Z) and commits canonical selector."""
        bridge = self.admitted_bridges.get(bridge_map_id)
        if bridge is None or not bridge.get("valid", False):
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "decode_selector", "reason": "missing_or_invalid_bridge"})
            return {"committed": False, "reason": "missing_or_invalid_bridge"}
        M = bridge["M"]
        decoded_vecs = [((M @ np.asarray(z, dtype=np.uint8)) & 1).astype(np.uint8) for z in encoded_vecs_Z]
        return self.acquire_selector(
            basis_id=basis_id,
            queried_addrs=queried_addrs,
            queried_vecs=decoded_vecs,
            total_cal_queries=total_cal_queries,
            encoding_mode="canonical_decoded",
            mapping_epoch=mapping_epoch,
            version=version,
        )

    def select_address_outside_hyperplane(
        self,
        basis_id: str,
        h: np.ndarray,
        from_admitted: bool = True,
    ) -> Optional[int]:
        store = self.admitted_bases if from_admitted else self.own_bases
        b = store.get(basis_id)
        if b is None or not b.get("valid", False):
            self.costs["deferrals"] += 1
            return None
        V = b["vecs"]
        addrs = b["addrs"]
        hv = np.asarray(h, dtype=np.uint8).reshape(self.d) & 1
        scores = (hv @ V) & 1
        for i, sc in enumerate(scores.tolist()):
            if sc == 1:
                return int(addrs[i])
        return None

    def verify_and_handle_drift(
        self,
        oracle_probe_vecs: Sequence[Tuple[int, np.ndarray]],
        basis_id: str,
        from_admitted: bool = False,
    ) -> Dict[str, Any]:
        """Checks canonical validity & rank validity against live public probes; invalidates if canonical mismatch."""
        store = self.admitted_bases if from_admitted else self.own_bases
        b = store.get(basis_id)
        if b is None:
            return {"present": False, "canonical_valid": False, "rank_valid": False, "invalidated": False}
        self.costs["probe_queries"] += len(oracle_probe_vecs)
        V_stored = b["vecs"]
        stored_map = {int(a): V_stored[:, idx] for idx, a in enumerate(b["addrs"])}
        canonical_ok = True
        live_masks: List[int] = []
        for a, v_live in oracle_probe_vecs:
            vl = np.asarray(v_live, dtype=np.uint8) & 1
            live_masks.append(vec_to_int_gf2(vl))
            if int(a) not in stored_map or not np.array_equal(stored_map[int(a)], vl):
                canonical_ok = False
        rank_ok = (len(oracle_probe_vecs) == self.d and gf2_rank_int_list(live_masks) == self.d)
        if not canonical_ok:
            b["valid"] = False
            self.costs["deferrals"] += 1
            self.deferred_events.append({"op": "drift_invalidation", "basis_id": basis_id, "rank_ok": rank_ok})
        return {
            "present": True,
            "canonical_valid": bool(canonical_ok),
            "rank_valid": bool(rank_ok),
            "invalidated": not canonical_ok,
        }


# ==============================================================================
# 2. PHASE P1..P7: LINEAR RECIPIENT PUBLIC PORT & CONTINUITY KERNEL
# ==============================================================================


class LinearRecipient:
    """Private linear learner S = (w, P, C, b, d_state) with strict hidden internals."""

    def __init__(
        self,
        recipient_id: str,
        P: np.ndarray,
        w0: Optional[np.ndarray] = None,
        C: Optional[np.ndarray] = None,
        b: Optional[np.ndarray] = None,
        compat_tag: str = "linear_spd_v1",
        supported_action_domain: str = "canonical_only",
        developmental_mode: str = "static",
        P_alt: Optional[np.ndarray] = None,
        abrupt_switch_updates: Optional[int] = None,
        gradual_rate: float = 0.0,
    ) -> None:
        self.recipient_id = str(recipient_id)
        self.__P_base = np.asarray(P, dtype=np.float64).copy()
        self.dim = int(self.__P_base.shape[0])
        self.__w = np.zeros(self.dim, dtype=np.float64) if w0 is None else np.asarray(w0, dtype=np.float64).copy()
        self.__w_init = self.__w.copy()
        self.__C = None if C is None else np.asarray(C, dtype=np.float64).copy()
        self.__b = None if b is None else np.asarray(b, dtype=np.float64).copy()
        self.compat_tag = str(compat_tag)
        self.supported_action_domain = str(supported_action_domain)

        # Developmental state S = (e=w, d=mode/history)
        self.__developmental_mode = str(developmental_mode)
        self.__P_alt = None if P_alt is None else np.asarray(P_alt, dtype=np.float64).copy()
        self.__abrupt_switch_updates = abrupt_switch_updates
        self.__gradual_rate = float(gradual_rate)
        self.__update_count = 0
        self.__task_count = 0
        self.__history_parity = 0  # used in history_conditioned developmental dynamics
        self.__pending_parity = 0
        self.__active_alpha = 0.0
        self.telemetry = {
            "cal_updates": 0,
            "cal_reads": 0,
            "cal_resets": 0,
            "target_updates": 0,
            "target_reads": 0,
            "deferred_updates": 0,
        }

    def _current_P(self) -> np.ndarray:
        if self.__developmental_mode == "static" or self.__P_alt is None:
            return self.__P_base
        if self.__developmental_mode == "abrupt_updates":
            if self.__abrupt_switch_updates is not None and self.__update_count >= self.__abrupt_switch_updates:
                return self.__P_alt
            return self.__P_base
        if self.__developmental_mode == "abrupt_tasks":
            if self.__abrupt_switch_updates is not None and self.__task_count >= self.__abrupt_switch_updates:
                return self.__P_alt
            return self.__P_base
        if self.__developmental_mode == "history_parity":
            return self.__P_alt if (self.__history_parity == 1) else self.__P_base
        if self.__developmental_mode == "gradual_tasks":
            alpha = min(1.0, max(0.0, self.__gradual_rate * self.__task_count))
            self.__active_alpha = alpha
            return (1.0 - alpha) * self.__P_base + alpha * self.__P_alt
        return self.__P_base

    def _effective_P_perp(self, P_cur: np.ndarray) -> Tuple[np.ndarray, bool]:
        if self.__C is None:
            return P_cur, True
        C = self.__C
        CPC = C @ P_cur @ C.T
        rank = int(np.linalg.matrix_rank(CPC, tol=1e-10))
        if rank < C.shape[0]:
            # Fallback pseudoinverse for singular C P C^T if multi-row near-rank
            try:
                pinv_CPC = np.linalg.pinv(CPC, rcond=1e-10)
            except np.linalg.LinAlgError:
                return np.zeros_like(P_cur), False
            P_perp = P_cur - P_cur @ C.T @ pinv_CPC @ C @ P_cur
            return 0.5 * (P_perp + P_perp.T), rank > 0
        inv_CPC = np.linalg.inv(CPC)
        P_perp = P_cur - P_cur @ C.T @ inv_CPC @ C @ P_cur
        return 0.5 * (P_perp + P_perp.T), True

    # --- Strictly Public Teacher-Accessible Operations ---

    def public_predict(self, x: np.ndarray, noise_std: float = 0.0, rng: Optional[np.random.Generator] = None, is_cal: bool = True) -> float:
        xv = np.asarray(x, dtype=np.float64).reshape(self.dim)
        val = float(xv @ self.__w)
        if noise_std > 0.0 and rng is not None:
            val += float(rng.normal(0.0, noise_std))
        if is_cal:
            self.telemetry["cal_reads"] += 1
        else:
            self.telemetry["target_reads"] += 1
        return val

    def public_learn(self, x: np.ndarray, y: float, is_cal: bool = True, auth_revision: bool = False) -> Dict[str, Any]:
        xv = np.asarray(x, dtype=np.float64).reshape(self.dim)
        yv = float(y)
        res = yv - float(xv @ self.__w)
        P_cur = self._current_P()

        if self.__C is not None and not auth_revision:
            P_eff, _ = self._effective_P_perp(P_cur)
        else:
            P_eff = P_cur

        Px = P_eff @ xv
        denom = float(xv @ Px)
        if abs(res) <= 1e-12:
            if is_cal:
                self.telemetry["cal_updates"] += 1
            else:
                self.telemetry["target_updates"] += 1
            return {"updated": False, "deferred": False, "residual": res, "denom": denom, "reason": "zero_residual"}

        if denom <= 1e-12:
            self.telemetry["deferred_updates"] += 1
            if is_cal:
                self.telemetry["cal_updates"] += 1
            else:
                self.telemetry["target_updates"] += 1
            return {"updated": False, "deferred": True, "residual": res, "denom": denom, "reason": "protected_subspace_conflict_or_zero_dir"}

        self.__w = self.__w + Px * (res / denom)
        self.__update_count += 1
        # Track last coordinate direction parity for task-level history_parity developmental dynamics
        dom_idx = int(np.argmax(np.abs(xv)))
        self.__pending_parity = int(dom_idx % 2)
        if is_cal:
            self.telemetry["cal_updates"] += 1
        else:
            self.telemetry["target_updates"] += 1
        return {"updated": True, "deferred": False, "residual": res, "denom": denom, "reason": "ok"}

    def public_end_episode(self) -> None:
        """Public episode-boundary commit advancing history-conditioned developmental context."""
        self.__history_parity = self.__pending_parity

    def public_calibration_reset(self, w_base: Optional[np.ndarray] = None, reset_history: bool = False) -> None:
        self.__w = self.__w_init.copy() if w_base is None else np.asarray(w_base, dtype=np.float64).copy()
        if reset_history:
            self.__history_parity = 0
            self.__pending_parity = 0
        self.telemetry["cal_resets"] += 1

    # --- Strictly Evaluator-Only Audit Methods (FORBIDDEN to Teachers!) ---

    def evaluator_advance_task(self) -> None:
        self.__task_count += 1

    def evaluator_set_mode_switch(self, P_new: np.ndarray) -> None:
        self.__P_base = np.asarray(P_new, dtype=np.float64).copy()

    def evaluator_snapshot(self) -> Dict[str, Any]:
        return {
            "w": self.__w.copy(),
            "P_base": self.__P_base.copy(),
            "P_alt": None if self.__P_alt is None else self.__P_alt.copy(),
            "C": None if self.__C is None else self.__C.copy(),
            "b": None if self.__b is None else self.__b.copy(),
            "update_count": self.__update_count,
            "task_count": self.__task_count,
            "history_parity": self.__history_parity,
            "telemetry": dict(self.telemetry),
        }

    def evaluator_restore(self, snap: Dict[str, Any]) -> None:
        self.__w = snap["w"].copy()
        self.__P_base = snap["P_base"].copy()
        self.__P_alt = None if snap["P_alt"] is None else snap["P_alt"].copy()
        self.__C = None if snap["C"] is None else snap["C"].copy()
        self.__b = None if snap["b"] is None else snap["b"].copy()
        self.__update_count = int(snap["update_count"])
        self.__task_count = int(snap["task_count"])
        self.__history_parity = int(snap["history_parity"])
        self.telemetry = dict(snap["telemetry"])

    def evaluator_get_w(self) -> np.ndarray:
        return self.__w.copy()

    def evaluator_get_P(self) -> np.ndarray:
        return self._current_P().copy()

    def evaluator_get_P_perp(self) -> np.ndarray:
        P_cur = self._current_P()
        P_eff, _ = self._effective_P_perp(P_cur)
        return P_eff

    def evaluator_obligation_violation(self) -> float:
        if self.__C is None or self.__b is None:
            return 0.0
        return float(np.linalg.norm(self.__C @ self.__w - self.__b))


class RecipientPublicPort:
    """Sanitized Teacher-facing facade exposing ONLY public interaction methods (never P, w, or d)."""

    def __init__(self, recipient: LinearRecipient) -> None:
        self.__r = recipient

    @property
    def dim(self) -> int:
        return self.__r.dim

    @property
    def recipient_id(self) -> str:
        return self.__r.recipient_id

    @property
    def compat_tag(self) -> str:
        return self.__r.compat_tag

    @property
    def supported_action_domain(self) -> str:
        return self.__r.supported_action_domain

    def predict(self, x: np.ndarray, noise_std: float = 0.0, rng: Optional[np.random.Generator] = None, is_cal: bool = True) -> float:
        return self.__r.public_predict(x, noise_std=noise_std, rng=rng, is_cal=is_cal)

    def learn(self, x: np.ndarray, y: float, is_cal: bool = True, auth_revision: bool = False) -> Dict[str, Any]:
        return self.__r.public_learn(x, y, is_cal=is_cal, auth_revision=auth_revision)

    def end_episode(self) -> None:
        self.__r.public_end_episode()

    def reset_for_calibration(self) -> None:
        self.__r.public_calibration_reset()


# ==============================================================================
# 3. PHASE P2/P5: ISOLATED TEACHER CALIBRATION & SERIALIZED TEACHING ARTIFACT
# ==============================================================================


ALL_4D_PERMS: List[Tuple[int, int, int, int]] = []


def _init_perms() -> None:
    import itertools
    ALL_4D_PERMS.extend(itertools.permutations(range(4)))


_init_perms()


def exact_expected_risk_for_perm(G: np.ndarray, perm: Sequence[int]) -> float:
    """Computes trace(A^T A) where A = prod_{k in rev(perm)} (I - g_k e_k^T) for isotropic theta ~ N(0, I)."""
    d = G.shape[0]
    A = np.eye(d, dtype=np.float64)
    for k in perm:
        ek = np.zeros((1, d), dtype=np.float64)
        ek[0, int(k)] = 1.0
        T = np.eye(d, dtype=np.float64) - G[:, int(k) : int(k) + 1] @ ek
        A = T @ A
    return float(np.sum(A * A))


def exact_target_error_for_perm(G: np.ndarray, theta: np.ndarray, perm: Sequence[int]) -> float:
    """Computes ||w_final - theta||^2 = ||A theta||^2 without stochastic update noise."""
    w = np.zeros_like(theta, dtype=np.float64)
    for k in perm:
        idx = int(k)
        res = float(theta[idx] - w[idx])
        w = w + G[:, idx] * res
    diff = w - theta
    return float(np.dot(diff, diff))


def calibrate_canonical_signature_public(
    port: RecipientPublicPort,
    sigma: float = 0.0,
    rng: Optional[np.random.Generator] = None,
    include_diag_reads: bool = True,
) -> Dict[str, Any]:
    """Calibrates g_i = P e_i / (e_i^T P e_i) strictly through public reset/learn/predict calls."""
    d = port.dim
    G_hat = np.eye(d, dtype=np.float64)
    raw_trace: List[Dict[str, Any]] = []
    for i in range(d):
        port.reset_for_calibration()
        ei = np.zeros(d, dtype=np.float64)
        ei[i] = 1.0
        ack = port.learn(ei, 1.0, is_cal=True)
        col_reads: List[float] = []
        for j in range(d):
            if j == i and not include_diag_reads:
                G_hat[j, i] = 1.0
                col_reads.append(1.0)
                continue
            ej = np.zeros(d, dtype=np.float64)
            ej[j] = 1.0
            r = port.predict(ej, noise_std=sigma, rng=rng, is_cal=True)
            col_reads.append(r)
            G_hat[j, i] = 1.0 if j == i else r
        raw_trace.append({"cal_dir": i, "ack": ack, "reads": col_reads})
    port.reset_for_calibration()
    return {
        "G_hat": G_hat,
        "cal_updates": d,
        "cal_reads": d * d if include_diag_reads else d * (d - 1),
        "cal_resets": d + 1,
        "raw_trace": raw_trace,
    }


def plan_best_order_from_signature(G_hat: np.ndarray, theta_labels: Optional[np.ndarray] = None) -> Tuple[Tuple[int, ...], float]:
    """Enumerates all 24 permutations and chooses lowest predicted expected or target-conditioned risk."""
    assert G_hat.shape[0] == 4
    best_p = ALL_4D_PERMS[0]
    best_val = float("inf")
    if theta_labels is None:
        for perm in ALL_4D_PERMS:
            v = exact_expected_risk_for_perm(G_hat, perm)
            if v < best_val:
                best_val = v
                best_p = perm
    else:
        for perm in ALL_4D_PERMS:
            v = exact_target_error_for_perm(G_hat, theta_labels, perm)
            if v < best_val:
                best_val = v
                best_p = perm
    return best_p, float(best_val)


def build_teaching_artifact(
    artifact_id: str,
    G_hat: np.ndarray,
    action_domain: str,
    context_spec: Dict[str, Any],
    compatibility_tag: str,
    cal_provenance: Dict[str, Any],
    uncertainty_est: Dict[str, Any],
    planned_order: Sequence[int],
    resource_metadata: Dict[str, Any],
    version: int = 1,
) -> Dict[str, Any]:
    """Constructs the P5 independently serializable TeachingArtifact with integrity digest."""
    body = {
        "schema_version": "ca04_teaching_artifact_v1",
        "artifact_id": str(artifact_id),
        "version": int(version),
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "dim": int(G_hat.shape[0]),
        "response_signature": [[float(x) for x in row] for row in G_hat.tolist()],
        "permitted_action_domain": str(action_domain),
        "context_compatibility": dict(context_spec),
        "recipient_compat_tag": str(compatibility_tag),
        "calibration_provenance": dict(cal_provenance),
        "uncertainty": dict(uncertainty_est),
        "teaching_policy_state": {
            "planner": "exact_24_order_risk_min",
            "default_expected_order": [int(x) for x in planned_order],
        },
        "validation_rules": {
            "require_exact_dim": True,
            "require_compat_tag_match": True,
            "require_action_domain_subset": True,
            "max_probe_residual_tol": 0.45,
        },
        "invalidation_rules": {
            "invalidate_on_checksum_failure": True,
            "invalidate_on_probe_drift": True,
            "stale_version_below": int(version),
        },
        "resource_metadata": dict(resource_metadata),
    }
    body["sha256"] = sha256_bytes(canonical_json_bytes(body))
    return body


class AdmittedTeachingExecutor:
    """Isolated runtime executing a serialized TeachingArtifact with ZERO reference to original teacher."""

    def __init__(self, runtime_id: str, min_accepted_version: int = 1) -> None:
        self.runtime_id = str(runtime_id)
        self.min_accepted_version = int(min_accepted_version)
        self.admitted_artifact: Optional[Dict[str, Any]] = None
        self.G_hat: Optional[np.ndarray] = None
        self.default_order: Optional[Tuple[int, ...]] = None
        self.status = "uninitialized"
        self.rejection_reason: Optional[str] = None

    def admit_json_bytes(self, raw: Optional[bytes]) -> Dict[str, Any]:
        if raw is None or len(raw) == 0:
            self.status = "rejected"
            self.rejection_reason = "no_artifact"
            return {"admitted": False, "reason": "no_artifact"}
        try:
            obj = json.loads(raw.decode("utf-8"))
        except Exception:
            self.status = "rejected"
            self.rejection_reason = "malformed_json"
            return {"admitted": False, "reason": "malformed_json"}
        if not isinstance(obj, dict) or obj.get("schema_version") != "ca04_teaching_artifact_v1":
            self.status = "rejected"
            self.rejection_reason = "invalid_schema"
            return {"admitted": False, "reason": "invalid_schema"}
        chk = str(obj.get("sha256", ""))
        body = {k: v for k, v in obj.items() if k != "sha256"}
        if chk != sha256_bytes(canonical_json_bytes(body)):
            self.status = "rejected"
            self.rejection_reason = "corrupted_checksum"
            return {"admitted": False, "reason": "corrupted_checksum"}
        if int(obj.get("version", 0)) < self.min_accepted_version:
            self.status = "rejected"
            self.rejection_reason = "stale_artifact"
            return {"admitted": False, "reason": "stale_artifact"}
        G = np.asarray(obj.get("response_signature", []), dtype=np.float64)
        d = int(obj.get("dim", -1))
        if G.shape != (d, d) or not np.all(np.isfinite(G)):
            self.status = "rejected"
            self.rejection_reason = "invalid_signature_matrix"
            return {"admitted": False, "reason": "invalid_signature_matrix"}
        order = tuple(int(i) for i in obj["teaching_policy_state"]["default_expected_order"])
        if len(order) != d or sorted(order) != list(range(d)):
            self.status = "rejected"
            self.rejection_reason = "invalid_policy_order"
            return {"admitted": False, "reason": "invalid_policy_order"}
        self.admitted_artifact = obj
        self.G_hat = G
        self.default_order = order
        self.status = "admitted"
        self.rejection_reason = None
        return {"admitted": True, "artifact_id": obj["artifact_id"], "bytes": len(raw)}

    def check_recipient_and_domain_compatibility(
        self,
        port: RecipientPublicPort,
        requested_action_domain: str = "canonical_only",
        probe_verify: bool = False,
        target_recipient_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        if self.status != "admitted" or self.admitted_artifact is None or self.G_hat is None:
            return {"compatible": False, "reason": self.rejection_reason or "not_admitted"}
        art = self.admitted_artifact
        if port.dim != int(art["dim"]):
            return {"compatible": False, "reason": "dim_mismatch"}
        if port.compat_tag != str(art["recipient_compat_tag"]):
            return {"compatible": False, "reason": "unsupported_recipient_compat_tag"}
        permitted = str(art["permitted_action_domain"])
        if requested_action_domain != permitted and permitted != "canonical_and_mixed":
            return {"compatible": False, "reason": "unsupported_action_domain", "requires_additional_calibration": True}
        cal_rid = art.get("context_compatibility", {}).get("calibrated_recipient_id")
        is_same_recipient = (target_recipient_id is None or target_recipient_id == cal_rid)
        if probe_verify:
            # Verify 1 cheap public probe f(e0)=1 -> check prediction of e1 matches G_hat[1, 0]
            port.reset_for_calibration()
            e0 = np.zeros(port.dim, dtype=np.float64)
            e0[0] = 1.0
            e1 = np.zeros(port.dim, dtype=np.float64)
            e1[1] = 1.0
            port.learn(e0, 1.0, is_cal=True)
            obs = port.predict(e1, noise_std=0.0, is_cal=True)
            port.reset_for_calibration()
            err = abs(obs - float(self.G_hat[1, 0]))
            tol = float(art["validation_rules"]["max_probe_residual_tol"])
            if err > tol:
                self.status = "invalidated"
                return {
                    "compatible": False,
                    "reason": "probe_validation_failed",
                    "probe_error": err,
                    "is_same_recipient": is_same_recipient,
                }
        return {"compatible": True, "is_same_recipient": is_same_recipient}

    def execute_curriculum(
        self,
        port: RecipientPublicPort,
        theta_labels: Optional[np.ndarray] = None,
        requested_action_domain: str = "canonical_only",
        probe_verify: bool = False,
        target_recipient_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        chk = self.check_recipient_and_domain_compatibility(
            port,
            requested_action_domain=requested_action_domain,
            probe_verify=probe_verify,
            target_recipient_id=target_recipient_id,
        )
        if not chk["compatible"]:
            return {"executed": False, "deferred": True, "reason": chk["reason"], "details": chk}
        assert self.G_hat is not None and self.default_order is not None
        if theta_labels is not None:
            order, pred_risk = plan_best_order_from_signature(self.G_hat, theta_labels)
        else:
            order = self.default_order
            pred_risk = exact_expected_risk_for_perm(self.G_hat, order)
        return {
            "executed": True,
            "deferred": False,
            "order": list(order),
            "predicted_risk": float(pred_risk),
            "is_same_recipient": chk["is_same_recipient"],
        }


# ==============================================================================
# 4. OS SUBPROCESS IPC SERVER & CLIENT (REAL MULTI-PROCESS WIRE PROOF)
# ==============================================================================


def run_ipc_worker_stdio() -> None:
    """Line-delimited JSON-RPC worker running inside an isolated subprocess."""
    from ca04_common import enforce_below_normal_priority
    enforce_below_normal_priority()
    gf2_workers: Dict[str, GF2Participant] = {}
    executors: Dict[str, AdmittedTeachingExecutor] = {}
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        req = json.loads(line)
        op = req.get("op")
        if op == "shutdown":
            sys.stdout.write(json.dumps({"ok": True}) + "\n")
            sys.stdout.flush()
            break
        try:
            if op == "gf2_init":
                pid = str(req["participant_id"])
                gf2_workers[pid] = GF2Participant(pid, int(req["d"]))
                out = {"ok": True}
            elif op == "gf2_acquire_selector":
                w = gf2_workers[str(req["participant_id"])]
                vecs = [np.asarray(v, dtype=np.uint8) for v in req["vecs"]]
                res = w.acquire_selector(
                    req["basis_id"], req["addrs"], vecs, int(req["total_cal_queries"]),
                    req["encoding_mode"], req["mapping_epoch"], int(req.get("version", 1)),
                )
                out = {"ok": True, "result": res}
            elif op == "gf2_export_selector":
                w = gf2_workers[str(req["participant_id"])]
                raw = w.export_selector_bytes(req["basis_id"])
                out = {"ok": True, "payload_utf8": raw.decode("utf-8")}
            elif op == "gf2_admit_selector":
                w = gf2_workers[str(req["participant_id"])]
                raw = None if req["payload_utf8"] is None else str(req["payload_utf8"]).encode("utf-8")
                res = w.admit_selector_bytes(raw, req.get("expected_encoding", "canonical"))
                out = {"ok": True, "result": res}
            elif op == "gf2_select_full_fit":
                w = gf2_workers[str(req["participant_id"])]
                addrs = w.select_addrs_for_full_fit(req["basis_id"], bool(req.get("from_admitted", True)))
                out = {"ok": True, "addrs": addrs}
            elif op == "gf2_fit_commit":
                w = gf2_workers[str(req["participant_id"])]
                res = w.fit_and_commit_map_from_observations(
                    req["map_id"],
                    np.asarray(req["X_obs"], dtype=np.uint8),
                    np.asarray(req["Y_obs"], dtype=np.uint8),
                    int(req.get("version", 1)),
                    req.get("target_queries_spent"),
                )
                out = {"ok": True, "result": res}
            elif op == "gf2_export_inv":
                w = gf2_workers[str(req["participant_id"])]
                raw = w.export_inverse_bridge_bytes(req["map_id"])
                out = {"ok": True, "payload_utf8": raw.decode("utf-8")}
            elif op == "gf2_admit_bridge":
                w = gf2_workers[str(req["participant_id"])]
                raw = None if req["payload_utf8"] is None else str(req["payload_utf8"]).encode("utf-8")
                res = w.admit_bridge_bytes(raw, str(req.get("expected_kind", "gf2_inverse_bridge_v1")))
                out = {"ok": True, "result": res}
            elif op == "gf2_decode_commit_selector":
                w = gf2_workers[str(req["participant_id"])]
                z_list = [np.asarray(v, dtype=np.uint8) for v in req["Z_vecs"]]
                res = w.decode_encoded_stream_and_commit_selector(
                    req["basis_id"], req["addrs"], z_list, int(req["total_cal_queries"]),
                    req["bridge_map_id"], req["mapping_epoch"], int(req.get("version", 2)),
                )
                out = {"ok": True, "result": res}
            elif op == "gf2_select_outside_h":
                w = gf2_workers[str(req["participant_id"])]
                a = w.select_address_outside_hyperplane(
                    req["basis_id"], np.asarray(req["h"], dtype=np.uint8), bool(req.get("from_admitted", True)),
                )
                out = {"ok": True, "addr": a}
            elif op == "gf2_snapshot":
                w = gf2_workers[str(req["participant_id"])]
                out = {"ok": True, "snapshot": w.snapshot_json()}
            elif op == "p5_exec_admit":
                eid = str(req["executor_id"])
                ex = AdmittedTeachingExecutor(eid, int(req.get("min_version", 1)))
                executors[eid] = ex
                raw = None if req["payload_utf8"] is None else str(req["payload_utf8"]).encode("utf-8")
                res = ex.admit_json_bytes(raw)
                out = {"ok": True, "result": res, "status": ex.status}
            elif op == "p5_exec_plan":
                eid = str(req["executor_id"])
                ex = executors[eid]
                th = None if req.get("theta_labels") is None else np.asarray(req["theta_labels"], dtype=np.float64)
                if ex.status != "admitted" or ex.G_hat is None or ex.default_order is None:
                    out = {"ok": True, "executed": False, "reason": ex.rejection_reason or ex.status}
                else:
                    if th is not None:
                        order, pr = plan_best_order_from_signature(ex.G_hat, th)
                    else:
                        order = ex.default_order
                        pr = 0.0
                    out = {"ok": True, "executed": True, "order": list(order), "predicted_risk": float(pr)}
            else:
                out = {"ok": False, "error": f"unknown_op:{op}"}
        except Exception as exc:
            out = {"ok": False, "error": repr(exc)}
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()


class IpcWorkerClient:
    """Thin client driving ca04_worker_abi.py --ipc-worker over stdio in an isolated process."""

    def __init__(self) -> None:
        src_dir = pathlib.Path(__file__).resolve().parent
        self.proc = subprocess.Popen(
            [sys.executable, "-B", str(src_dir / "ca04_worker_abi.py"), "--ipc-worker"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self.calls = 0

    def call(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.calls += 1
        self.proc.stdin.write(json.dumps(payload) + "\n")
        self.proc.stdin.flush()
        resp_line = self.proc.stdout.readline()
        if not resp_line:
            err = self.proc.stderr.read() if self.proc.stderr else ""
            raise RuntimeError(f"IPC worker terminated unexpectedly: {err}")
        return json.loads(resp_line)

    def close(self) -> int:
        try:
            self.call({"op": "shutdown"})
        except Exception:
            pass
        self.proc.wait(timeout=5)
        return self.proc.returncode or 0


if __name__ == "__main__":
    if "--ipc-worker" in sys.argv:
        run_ipc_worker_stdio()
