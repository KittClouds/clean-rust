"""Stage 0 for SBP-06: Instrument verification, dual-analyzer parity, .nbytes, ABI & order invariance."""
from __future__ import annotations

import json
import sys
import time
from typing import Any, Dict

sys.dont_write_bytecode = True

import numpy as np

from sbp06_common import (
    CAMPAIGN,
    EXP_ROOT,
    FORBIDDEN_LATENT_FIELDS,
    FiniteMealyWorld,
    PublicObs,
    assert_order_invariance,
    enforce_cpu_priority_and_limits,
    log_exposure,
    log_resource,
    verify_array_bytes,
    verify_dual_exact_agreement,
    write_json_checked,
)


def verify_dual_analyzers_parity() -> Dict[str, Any]:
    """Verify independent partition-refinement and pairwise-BFS agreement on a 6-state control world."""
    # Canonical test automaton with 2 pairs of indistinguishable states + 2 unique states => 4 classes
    states = tuple(range(6))

    def step(s: int, a: str):
        if a == "OBS":
            return s, (s % 2)
        if a == "ADV":
            # {0,2} behave identically; {1,3} behave identically; 4 and 5 distinct!
            if s in (0, 2):
                return 0, "E0"
            if s in (1, 3):
                return 4, "E1"
            if s == 4:
                return 5, "E4"
            return 0, "E5"
        if a == "NOOP":
            return s, "NOOP_OK"
        return s, "UNK"

    w = FiniteMealyWorld("Stage0_TestMealy6", states, states, ("OBS", "ADV", "NOOP"), step)
    res_obs = verify_dual_exact_agreement(w, ("OBS", "NOOP"))
    res_full = verify_dual_exact_agreement(w, ("OBS", "ADV", "NOOP"))
    if res_obs["class_count"] != 2 or res_full["class_count"] != 4:
        raise AssertionError("Stage 0 dual-analyzer parity benchmark gave unexpected class count")
    return {"passive_2_classes": res_obs["dual_agreement_exact"], "expanded_4_classes": res_full["dual_agreement_exact"], "details_full": res_full}


def verify_public_abi_isolation() -> Dict[str, Any]:
    """Verify PublicObs blocks all 10 forbidden latent fields AND verify unknown/missing/no-op defaults."""
    obs = PublicObs(
        tick=0,
        action="NOOP",
        obs_symbol="NOOP_OK",
        public_ver=1,
        valid_flag=True,
        update_delta=None,
        query_vec=None,
        metadata={"missing_obs": True},
    )
    blocked: Dict[str, bool] = {}
    for field in FORBIDDEN_LATENT_FIELDS:
        try:
            _ = getattr(obs, field)
            blocked[field] = False
        except AttributeError:
            blocked[field] = True
    noop_ok = (obs.action == "NOOP" and obs.obs_symbol == "NOOP_OK" and obs.metadata.get("missing_obs") is True)
    return {
        "forbidden_fields_count": len(FORBIDDEN_LATENT_FIELDS),
        "all_blocked": all(blocked.values()),
        "noop_missing_ok": noop_ok,
        "field_probes": blocked,
    }


def verify_runtime_nbytes_accounting() -> Dict[str, Any]:
    """Verify actual NumPy .nbytes across packed lossless, direct snapshot Y=MU, SVD, int8, & LUT tables."""
    # Stage A packed lossless & quotient LUT representations
    stage_a_arrs = {
        "A2_full_packed_state_u16": np.zeros((1,), dtype=np.uint16),    # 2 B packed persistent state
        "A2_transition_lut_u16": np.zeros((64, 9), dtype=np.uint16),   # 1,152 B transition table
        "A5_quotient_F3_lut_u8": np.zeros((4, 6), dtype=np.uint8),     # 24 B minimal decoder+transition
    }
    chk_a = verify_array_bytes(
        stage_a_arrs,
        {"A2_full_packed_state_u16": 2, "A2_transition_lut_u16": 1152, "A5_quotient_F3_lut_u8": 24},
    )

    # Stage B d=32, k=4 linear geometry arrays (fp64 reference & fp32 runtime)
    stage_b_arrs = {
        "M_full_fp64": np.zeros((32, 32), dtype=np.float64),          # 8,192 B
        "M_full_fp32": np.zeros((32, 32), dtype=np.float32),          # 4,096 B
        "Y_snapshot_k4_fp64": np.zeros((32, 4), dtype=np.float64),    # 1,024 B
        "U_basis_k4_fp64": np.zeros((32, 4), dtype=np.float64),       # 1,024 B (basis must be charged!)
        "R_decoder_k4_fp64": np.zeros((4, 8), dtype=np.float64),      # 256 B (decoder R must be charged!)
        "M_int8_payload": np.zeros((32, 32), dtype=np.int8),          # 1,024 B + scales
        "M_int8_scales_fp32": np.zeros((32,), dtype=np.float32),      # 128 B
        "svd_scratch_fp64": np.zeros((32, 32), dtype=np.float64),     # 8,192 B temp peak scratch
    }
    chk_b = verify_array_bytes(
        stage_b_arrs,
        {
            "M_full_fp64": 8192,
            "M_full_fp32": 4096,
            "Y_snapshot_k4_fp64": 1024,
            "U_basis_k4_fp64": 1024,
            "R_decoder_k4_fp64": 256,
            "M_int8_payload": 1024,
            "M_int8_scales_fp32": 128,
            "svd_scratch_fp64": 8192,
        },
    )
    return {"stage_a_nbytes": chk_a, "stage_b_nbytes": chk_b, "all_matched": chk_a["all_matched"] and chk_b["all_matched"]}


def verify_arm_order_invariance() -> Dict[str, Any]:
    """Run independent stateful arm wrappers on identical exogenous PublicObs trace in fwd & rev order."""
    rng = np.random.default_rng(2601)
    d = 8
    trace = [
        PublicObs(
            tick=t,
            action=("UPDATE" if t % 4 == 0 else ("NOOP" if t % 4 == 3 else "QUERY")),
            obs_symbol=int(t % 3),
            update_delta=(rng.standard_normal((d, d)) * 0.05 if t % 4 == 0 else None),
            query_vec=rng.standard_normal(d),
        )
        for t in range(20)
    ]

    class _Arm:
        def __init__(self, scale: float) -> None:
            self.M = np.eye(d, dtype=np.float64) * scale

        def run(self) -> Dict[str, float]:
            tot = 0.0
            for ob in trace:
                if ob.action == "UPDATE" and ob.update_delta is not None:
                    self.M = self.M + ob.update_delta
                elif ob.action == "QUERY" and ob.query_vec is not None:
                    tot += float(np.linalg.norm(self.M @ ob.query_vec))
            return {"norm_sum": tot}

    return assert_order_invariance(
        lambda: {"Packed_Full": _Arm(1.0), "Direct_Y": _Arm(1.0), "Noop_Zero": _Arm(0.0)},
        lambda arm: arm.run(),
        ["norm_sum"],
    )


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    dual = verify_dual_analyzers_parity()
    abi = verify_public_abi_isolation()
    nbytes = verify_runtime_nbytes_accounting()
    order = verify_arm_order_invariance()

    all_ok = bool(
        dual["passive_2_classes"]
        and dual["expanded_4_classes"]
        and abi["all_blocked"]
        and abi["noop_missing_ok"]
        and nbytes["all_matched"]
        and order["passed"]
    )
    iso = {
        "campaign": CAMPAIGN,
        "stage": "Stage 0",
        "runtime_env": env,
        "dual_exact_analyzer_parity": dual,
        "public_abi_negative_probes": abi,
        "runtime_nbytes_accounting": nbytes,
        "arm_order_invariance": order,
        "all_passed": all_ok,
    }
    write_json_checked(EXP_ROOT / "INSTRUMENT-ISOLATION-RECEIPTS.json", iso)
    disp = {
        "campaign": CAMPAIGN,
        "stage": "Stage 0",
        "status": "PASS" if all_ok else "FAIL",
        "stage_a_unlocked": all_ok,
        "stage_b_unlocked": all_ok,
        "stage_c_unlocked": all_ok,
    }
    write_json_checked(EXP_ROOT / "STAGE-0-DISPOSITION.json", disp)
    wall = time.perf_counter() - t0
    log_exposure("Stage 0", "DEV_CAL_FAM", [2601], 1, "Exact dual-analyzer parity, ABI, .nbytes, order invariance")
    log_resource("Stage 0", disp["status"], wall, {"all_passed": all_ok})
    print(json.dumps(disp, indent=2))
    if not all_ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
