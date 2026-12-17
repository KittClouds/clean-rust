"""C12-01 & C12-02: PHANTASMA-00 Packed uint4 Holographic Memory, RPO Orthogonalization & Composite Resonator.

Clean-room pure NumPy/Python:
- 16-entry int16 cosine/sine LUT (Z_16 phase arithmetic)
- True packed uint4 (D // 2 bytes on disk): two 4-bit nibbles per uint8 byte
- Wake accumulation in integer/float complex accumulator via 16-entry LUT; Sleep atan2 re-quantization to uint4
- C12-01 Residual Prototype Orthogonalization (RPO): separates shared family prototype u_proto from
  consequential differential phase u_perp = phase(u_i * conj(u_proto))
- C12-02 Composite Reconstruction Gate for 3-factor Resonator (explaining-away ablation vs composite verification)
"""

from __future__ import annotations

import math
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

# 16-entry int16 trigonometric LUT (scaled by 16384 for exact int32 Wake accumulation)
LUT_SCALE_I16 = 16384
_ANGLES_16 = np.arange(16, dtype=np.float64) * (2.0 * np.pi / 16.0)
LUT_COS_I16 = np.round(np.cos(_ANGLES_16) * LUT_SCALE_I16).astype(np.int16)
LUT_SIN_I16 = np.round(np.sin(_ANGLES_16) * LUT_SCALE_I16).astype(np.int16)
LUT_COS_F32 = LUT_COS_I16.astype(np.float32) / float(LUT_SCALE_I16)
LUT_SIN_F32 = LUT_SIN_I16.astype(np.float32) / float(LUT_SCALE_I16)


def pack_uint4(q_indices: np.ndarray) -> bytes:
    """Pack even-length D uint4 indices (0..15) into exact D//2 raw bytes."""
    q = np.asarray(q_indices, dtype=np.uint8) & 0x0F
    if q.size % 2 != 0:
        raise ValueError("D must be even for packed uint4 persistence")
    lo = q[0::2]
    hi = q[1::2] << 4
    return (lo | hi).astype(np.uint8).tobytes()


def unpack_uint4(blob: bytes, D: int) -> np.ndarray:
    """Unpack D//2 raw bytes into D uint8 phase indices (0..15)."""
    arr = np.frombuffer(blob, dtype=np.uint8)
    if arr.size * 2 != D:
        raise ValueError(f"Expected {D // 2} bytes for D={D}, got {arr.size}")
    out = np.empty(D, dtype=np.uint8)
    out[0::2] = arr & 0x0F
    out[1::2] = (arr >> 4) & 0x0F
    return out


def phases_to_uint4(angles_rad: np.ndarray) -> np.ndarray:
    """Quantize phase angles in radians to Z_16 (0..15)."""
    wrapped = np.mod(angles_rad, 2.0 * np.pi)
    q = np.mod(np.round(wrapped * (16.0 / (2.0 * np.pi))), 16).astype(np.uint8)
    return q


def complex_to_uint4(z: np.ndarray) -> np.ndarray:
    """Sleep consolidation: re-quantize accumulated complex vector back to uint4 via atan2."""
    return phases_to_uint4(np.angle(z))


def uint4_to_complex_lut(q_indices: np.ndarray) -> np.ndarray:
    """Decode Z_16 indices via the 16-entry LUT into complex64 unit-ish phasors."""
    q = np.asarray(q_indices, dtype=np.uint8) & 0x0F
    return (LUT_COS_F32[q] + 1j * LUT_SIN_F32[q]).astype(np.complex64)


def uint4_bind(q_a: np.ndarray, q_b: np.ndarray) -> np.ndarray:
    """Exact phase-group binding in Z_16: (a + b) mod 16."""
    return ((np.asarray(q_a, dtype=np.uint8) + np.asarray(q_b, dtype=np.uint8)) & 0x0F).astype(np.uint8)


def uint4_unbind(q_a: np.ndarray, q_b: np.ndarray) -> np.ndarray:
    """Exact phase-group unbinding in Z_16: (a - b) mod 16."""
    return ((np.asarray(q_a, dtype=np.uint8) - np.asarray(q_b, dtype=np.uint8)) & 0x0F).astype(np.uint8)


def uint4_cos_sim(q_a: np.ndarray, q_b: np.ndarray) -> float:
    """Normalized phase cosine similarity between two uint4 vectors using the 16-entry LUT."""
    diff = (np.asarray(q_a, dtype=np.uint8) - np.asarray(q_b, dtype=np.uint8)) & 0x0F
    return float(np.mean(LUT_COS_I16[diff].astype(np.float64)) / float(LUT_SCALE_I16))


def wake_superpose_uint4(terms_q: Sequence[np.ndarray], weights: Optional[Sequence[float]] = None) -> np.ndarray:
    """Wake accumulation using the 16-entry int16 trig LUT -> integer complex buffer -> Sleep uint4 atan2."""
    D = len(terms_q[0])
    acc_re = np.zeros(D, dtype=np.int64)
    acc_im = np.zeros(D, dtype=np.int64)
    for idx, q in enumerate(terms_q):
        q8 = np.asarray(q, dtype=np.uint8) & 0x0F
        if weights is None:
            acc_re += LUT_COS_I16[q8].astype(np.int64)
            acc_im += LUT_SIN_I16[q8].astype(np.int64)
        else:
            w = int(round(float(weights[idx]) * 16.0))
            acc_re += w * LUT_COS_I16[q8].astype(np.int64)
            acc_im += w * LUT_SIN_I16[q8].astype(np.int64)
    angles = np.arctan2(acc_im.astype(np.float64), acc_re.astype(np.float64))
    return phases_to_uint4(angles)


def calibrate_null_threshold(D: int, K: int, V: int, seed: int = 999) -> Dict[str, float]:
    """Calibrate abstention floor and gap on out-of-bundle random queries."""
    # Theoretical random Z_16 cosine variance ~ 1 / (2 * D * K), Gaussian tail bound with 2*V multiplicity
    se = math.sqrt(max(1e-9, 1.0 / (2.0 * float(D))))
    # Scale for superposition crowding 1/sqrt(K)
    signal_scale = 1.0 / math.sqrt(max(1.0, float(K)))
    z_mult = math.sqrt(2.0 * math.log(max(4.0, 200.0 * float(V))))
    tau_score = min(0.85, max(0.06, 0.55 * z_mult * se))
    eps_gap = max(0.025, 1.8 * se)
    return {
        "tau_score": round(float(tau_score), 6),
        "eps_gap": round(float(eps_gap), 6),
        "expected_signal": round(float(signal_scale), 6),
    }


def retrieve_bundle_members_calibrated(
    bundle_vec: np.ndarray,
    codebook_mat: np.ndarray,
    V: int,
    K: int,
) -> Dict[str, Any]:
    """Calibrated multi-item bundle membership retrieval with FWER non-member control (0 wrong commitments)."""
    D = codebook_mat.shape[1]
    qn = float(np.linalg.norm(bundle_vec))
    if qn < 1e-12:
        return {"committed": [], "abstained_count": K}
    cn = np.linalg.norm(codebook_mat, axis=1) + 1e-12
    sims = np.real(codebook_mat @ np.conj(bundle_vec)) / (cn * qn)
    se_null = 1.0 / math.sqrt(2.0 * float(D))
    z_fwer = math.sqrt(2.0 * math.log(max(10.0, 2000.0 * float(V))))
    tau_member = max(0.08, z_fwer * se_null)
    committed = [int(i) for i in np.where(sims >= tau_member)[0]]
    return {
        "committed": committed,
        "tau_member": round(tau_member, 5),
        "sims": sims,
    }


def retrieve_calibrated(
    query_vec: np.ndarray,
    codebook_mat: np.ndarray,
    tau_score: float,
    eps_gap: float,
) -> Tuple[str, Optional[int], float, float]:
    """Calibrated retrieval with mandatory crowd/floor abstention (0 wrong commitment policy)."""
    qn = np.linalg.norm(query_vec)
    if qn < 1e-12:
        return "ABSTAIN_ZERO_NORM", None, 0.0, 0.0
    cn = np.linalg.norm(codebook_mat, axis=1) + 1e-12
    sims = np.real(codebook_mat @ np.conj(query_vec)) / (cn * qn)
    order = np.argsort(sims)[::-1]
    best_i = int(order[0])
    s1 = float(sims[best_i])
    s2 = float(sims[int(order[1])]) if len(order) > 1 else -1.0
    gap = s1 - s2
    if s1 < tau_score or gap < eps_gap:
        return "ABSTAIN_UNSEPARATED", None, s1, gap
    return "COMMITTED", best_i, s1, gap


def orthogonalize_correlated_cluster(
    cluster_vecs: np.ndarray,
    sigma_trigger: float = 0.65,
) -> Tuple[bool, np.ndarray, np.ndarray, np.ndarray]:
    """Pylara's Residual Prototype Orthogonalization (RPO) / differential PALIMPSEST channel.

    Detects tight mean cosine correlation across cluster members; if active, extracts prototype
    u_proto, empirical mean phase offset, and row-normalized orthogonal differential tangent codes.
    """
    M, D = cluster_vecs.shape
    proto = np.mean(cluster_vecs, axis=0)
    p_norm = np.linalg.norm(proto)
    mean_zeros = np.zeros(D, dtype=np.float64)
    if p_norm < 1e-9:
        return False, proto, cluster_vecs.copy(), mean_zeros
    proto_unit = proto / (np.abs(proto) + 1e-9)
    cn = np.linalg.norm(cluster_vecs, axis=1) + 1e-12
    mean_to_proto = float(np.mean(np.real(cluster_vecs @ np.conj(proto_unit)) / (cn * math.sqrt(D))))
    if mean_to_proto < sigma_trigger:
        return False, proto_unit, cluster_vecs.copy(), mean_zeros

    diff_raw = cluster_vecs * np.conj(proto_unit)[None, :]
    thetas = np.angle(diff_raw)
    mean_thetas = np.mean(thetas, axis=0)
    thetas_centered = thetas - mean_thetas[None, :]
    norms = np.linalg.norm(thetas_centered, axis=1, keepdims=True) + 1e-12
    tang_unit = (thetas_centered / norms) * math.sqrt(D)
    return True, proto_unit.astype(np.complex64), tang_unit.astype(np.complex64), mean_thetas


class PackedResonator3Factor:
    """True D/2-byte packed uint4 3-factor Resonator with Mandatory Composite Reconstruction Gate."""

    def __init__(self, A_bytes: List[bytes], B_bytes: List[bytes], C_bytes: List[bytes], D: int) -> None:
        self.D = int(D)
        self.A_bytes = list(A_bytes)
        self.B_bytes = list(B_bytes)
        self.C_bytes = list(C_bytes)
        # Verify strict D/2 packed invariant on every persistent vector
        for b in self.A_bytes + self.B_bytes + self.C_bytes:
            if len(b) != self.D // 2:
                raise AssertionError(f"Packed invariant violated: {len(b)} != {self.D // 2}")

        # Ephemeral LUT-unpacked runtime matrix views used only during Wake cycles
        self.A_q = np.stack([unpack_uint4(b, D) for b in self.A_bytes], axis=0)
        self.B_q = np.stack([unpack_uint4(b, D) for b in self.B_bytes], axis=0)
        self.C_q = np.stack([unpack_uint4(b, D) for b in self.C_bytes], axis=0)
        self.A_c = uint4_to_complex_lut(self.A_q)
        self.B_c = uint4_to_complex_lut(self.B_q)
        self.C_c = uint4_to_complex_lut(self.C_q)

    def persisted_codebook_bytes(self) -> int:
        return sum(len(b) for b in self.A_bytes + self.B_bytes + self.C_bytes)

    def factor_query(
        self,
        s_packed: bytes,
        enforce_composite_gate: bool = True,
        tau_slot: float = 0.14,
        tau_comp: float = 0.20,
        min_comp_gap: float = 0.04,
        max_iters: int = 24,
        seed: int = 1,
    ) -> Dict[str, Any]:
        """Unbind s ~ a * b * c via local Wake resonator dynamics and Sleep uint4 check."""
        s_q = unpack_uint4(s_packed, self.D)
        s_c = uint4_to_complex_lut(s_q)
        rng = np.random.Generator(np.random.PCG64(seed))

        # Initialize b_hat, c_hat from weighted superpositions + small tie-break noise
        a_hat = np.mean(self.A_c, axis=0)
        b_hat = np.mean(self.B_c, axis=0) + 0.05 * (rng.standard_normal(self.D) + 1j * rng.standard_normal(self.D))
        c_hat = np.mean(self.C_c, axis=0) + 0.05 * (rng.standard_normal(self.D) + 1j * rng.standard_normal(self.D))
        a_hat = a_hat / (np.abs(a_hat) + 1e-9)
        b_hat = b_hat / (np.abs(b_hat) + 1e-9)
        c_hat = c_hat / (np.abs(c_hat) + 1e-9)

        Va, Vb, Vc = len(self.A_c), len(self.B_c), len(self.C_c)
        for it in range(max_iters):
            temp = 2.5 + 1.5 * it
            # Update A given current b_hat, c_hat
            est_a = s_c * np.conj(b_hat) * np.conj(c_hat)
            sim_a = np.real(self.A_c @ np.conj(est_a)) / float(self.D)
            w_a = np.exp(np.clip(temp * (sim_a - np.max(sim_a)), -30.0, 0.0))
            w_a /= np.sum(w_a)
            a_new = w_a @ self.A_c
            a_hat = a_new / (np.abs(a_new) + 1e-9)

            est_b = s_c * np.conj(a_hat) * np.conj(c_hat)
            sim_b = np.real(self.B_c @ np.conj(est_b)) / float(self.D)
            w_b = np.exp(np.clip(temp * (sim_b - np.max(sim_b)), -30.0, 0.0))
            w_b /= np.sum(w_b)
            b_new = w_b @ self.B_c
            b_hat = b_new / (np.abs(b_new) + 1e-9)

            est_c = s_c * np.conj(a_hat) * np.conj(b_hat)
            sim_c = np.real(self.C_c @ np.conj(est_c)) / float(self.D)
            w_c = np.exp(np.clip(temp * (sim_c - np.max(sim_c)), -30.0, 0.0))
            w_c /= np.sum(w_c)
            c_new = w_c @ self.C_c
            c_hat = c_new / (np.abs(c_new) + 1e-9)

        # Final slot scores
        ia = int(np.argmax(sim_a))
        ib = int(np.argmax(sim_b))
        ic = int(np.argmax(sim_c))
        sa_best = float(sim_a[ia])
        sb_best = float(sim_b[ib])
        sc_best = float(sim_c[ic])
        min_slot_sim = min(sa_best, sb_best, sc_best)

        # Sleep quantization of recovered triple & true packed uint4 composite check
        comp_q = uint4_bind(uint4_bind(self.A_q[ia], self.B_q[ib]), self.C_q[ic])
        comp_sim = uint4_cos_sim(s_q, comp_q)

        # Runner-up composite over best neighbors (local neighborhood explaining-away check)
        top_a = np.argsort(sim_a)[-min(3, Va):]
        top_b = np.argsort(sim_b)[-min(3, Vb):]
        top_c = np.argsort(sim_c)[-min(3, Vc):]
        best_alt_sim = -1.0
        for xa in top_a:
            for xb in top_b:
                for xc in top_c:
                    if (int(xa), int(xb), int(xc)) == (ia, ib, ic):
                        continue
                    alt_q = uint4_bind(uint4_bind(self.A_q[xa], self.B_q[xb]), self.C_q[xc])
                    alt_s = uint4_cos_sim(s_q, alt_q)
                    if alt_s > best_alt_sim:
                        best_alt_sim = alt_s
        comp_gap = comp_sim - best_alt_sim

        slot_ok = min_slot_sim >= tau_slot
        if not enforce_composite_gate:
            if slot_ok:
                return {
                    "status": "CONVERGED",
                    "triple": (ia, ib, ic),
                    "min_slot_sim": round(min_slot_sim, 5),
                    "comp_sim": round(comp_sim, 5),
                    "comp_gap": round(comp_gap, 5),
                }
            return {
                "status": "RESONATOR_NONCONVERGENCE",
                "triple": None,
                "min_slot_sim": round(min_slot_sim, 5),
                "comp_sim": round(comp_sim, 5),
                "comp_gap": round(comp_gap, 5),
            }

        # Mandatory Composite Reconstruction Gate (Pyrlar's Lock)
        comp_ok = (comp_sim >= tau_comp) and (comp_gap >= min_comp_gap)
        if slot_ok and comp_ok:
            return {
                "status": "CONVERGED",
                "triple": (ia, ib, ic),
                "min_slot_sim": round(min_slot_sim, 5),
                "comp_sim": round(comp_sim, 5),
                "comp_gap": round(comp_gap, 5),
            }
        return {
            "status": "RESONATOR_NONCONVERGENCE",
            "reason": "COMPOSITE_GATE_REJECTED" if (slot_ok and not comp_ok) else "SLOT_BELOW_THRESHOLD",
            "triple": None,
            "min_slot_sim": round(min_slot_sim, 5),
            "comp_sim": round(comp_sim, 5),
            "comp_gap": round(comp_gap, 5),
        }
