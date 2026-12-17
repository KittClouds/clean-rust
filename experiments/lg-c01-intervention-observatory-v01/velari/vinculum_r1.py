"""Track A: V5-R1 Provenance-Aware Consensus Repair & Disagreement Diagnosis (attempt a024).

Enforces:
- Every observation / assertion carries provenance ('observed', 'restated', 'inferred', 'imagined')
  and origin lineage (origin_id, sensor_id, timestamp).
- Duplicated assertions with the same origin_id NEVER multiply posterior likelihood!
- Shared uncalibrated sensor faults leave (l, s) pairs ambiguous until an independent calibrated
  physical R2 anchor breaks the tie.
- Disagreements between agents diagnose: CLEAN_CONSENSUS, DUPLICATE_CASCADE_NO_NEW_EVIDENCE,
  SHARED_SENSOR_OR_POLARITY_AMBIGUOUS, PHYSICAL_LAW_DRIFT, or STALE_DELAYED_CONFLICT — without
  automatically rewriting lexical dicts on uncalibrated sensor disagreement!
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError


@dataclass(frozen=True)
class ProvenancedClaim:
    claim_id: str
    origin_id: str              # Underlying root physical event ID (catches transitive restatements!)
    sensor_id: str              # Instrument ID (catches shared-sensor common-mode corruption!)
    provenance: str             # 'observed', 'restated', 'inferred', 'imagined'
    reported_sign: int          # +1 or -1
    nominal_reliability: float  # e.g., 0.90 if calibrated physical channel, 0.50 if untrusted polarity
    timestamp: int
    sensor_calibrated: bool = True


class V5R1ConsensusEngine:
    """Separates naive consensus, deduplication, provenance-aware accounting, and calibrated anchors."""

    def __init__(self, prior_pos: float = 0.5) -> None:
        self.prior_pos = float(prior_pos)
        self.epistemic = EpistemicLedger()
        self.claims: List[ProvenancedClaim] = []
        self.diagnosis_log: List[str] = []
        self.cpu_s = 0.0

    def ingest_claim(self, claim: ProvenancedClaim) -> None:
        # Strict firewall: inferred/imagined claims never enter EpistemicLedger.empirical
        if claim.provenance == "observed":
            self.epistemic.record_observed(claim.claim_id, float(claim.timestamp), {"origin": claim.origin_id, "sensor": claim.sensor_id, "sign": claim.reported_sign})
        elif claim.provenance == "imagined":
            self.epistemic.record_imagined(claim.claim_id, float(claim.timestamp), {"sign": claim.reported_sign})
        else:
            self.epistemic.record_inferred(claim.claim_id, float(claim.timestamp), {"origin": claim.origin_id, "prov": claim.provenance})
        self.claims.append(claim)

    def evaluate_consensus_mode(
        self,
        mode: str,
        current_time: int,
        true_physical_sign: Optional[int] = None,
        delay_window: int = 3,
    ) -> Dict[str, Any]:
        """Evaluate belief P(law = +1) under one of 4 required strategies:
          1_NAIVE_CONSENSUS
          2_OBSERVATION_DEDUP_ONLY
          3_PROVENANCE_AWARE_ACCOUNTING
          4_PROVENANCE_PLUS_CALIBRATED_ANCHOR
        Notice: true_physical_sign is NEVER given to the engine; optional calibrated R2 anchor
        is passed via a sensor_calibrated=True claim only in mode 4 when triggered!
        """
        t0 = time.process_time()
        log_odds = math.log(self.prior_pos / (1.0 - self.prior_pos))
        seen_origins: set[str] = set()
        seen_sensors: set[str] = set()
        false_mutations = 0
        diagnosis = "CLEAN"
        used_claims = 0

        if mode == "1_NAIVE_CONSENSUS":
            # Treats EVERY incoming claim (even restated/imagined/shared-sensor copies) as independent!
            for cl in self.claims:
                rel = float(np.clip(cl.nominal_reliability, 0.51, 0.99))
                llr = math.log(rel / (1.0 - rel)) * (1.0 if cl.reported_sign == 1 else -1.0)
                log_odds += llr
                used_claims += 1
            prob_pos = 1.0 / (1.0 + math.exp(-np.clip(log_odds, -30.0, 30.0)))
            pred = 1 if prob_pos >= 0.5 else -1
            abstained = False

        elif mode == "2_OBSERVATION_DEDUP_ONLY":
            # Deduplicates origin_id, filters 'imagined', BUT ignores shared-sensor correlation & stale delay!
            for cl in self.claims:
                if cl.provenance in ("imagined", "inferred"):
                    continue
                if cl.origin_id in seen_origins:
                    continue
                seen_origins.add(cl.origin_id)
                rel = float(np.clip(cl.nominal_reliability, 0.51, 0.99))
                llr = math.log(rel / (1.0 - rel)) * (1.0 if cl.reported_sign == 1 else -1.0)
                log_odds += llr
                used_claims += 1
            prob_pos = 1.0 / (1.0 + math.exp(-np.clip(log_odds, -30.0, 30.0)))
            pred = 1 if prob_pos >= 0.5 else -1
            abstained = abs(prob_pos - 0.5) < 0.05

        elif mode in ("3_PROVENANCE_AWARE_ACCOUNTING", "4_PROVENANCE_PLUS_CALIBRATED_ANCHOR"):
            # Filters non-'observed', deduplicates origin_id AND caps/tracks sensor_id common-mode correlation,
            # checks recency (fresh observations supersede stale delayed ones), and tracks uncalibrated ambiguity!
            observed_fresh = [c for c in self.claims if c.provenance == "observed"]
            if not observed_fresh:
                self.cpu_s += time.process_time() - t0
                return {"pred": None, "prob_pos": 0.5, "abstained": True, "diagnosis": "NO_EMPIRICAL_EVIDENCE", "used_claims": 0, "false_mutations": 0}

            max_t = max(c.timestamp for c in observed_fresh)
            # Check for recency conflict (stale delayed reports disagree with latest physical state)
            fresh_only = [c for c in observed_fresh if (max_t - c.timestamp) <= delay_window]
            stale_only = [c for c in observed_fresh if (max_t - c.timestamp) > delay_window]
            if stale_only and fresh_only and ({c.reported_sign for c in stale_only} != {c.reported_sign for c in fresh_only}):
                diagnosis = "PHYSICAL_DRIFT_OR_DELAYED_STALE"

            # Deduplicate BOTH origin_id AND uncalibrated/shared sensor_id!
            has_calibrated_anchor = False
            uncal_sensors_signs: List[int] = []
            for cl in fresh_only:
                if cl.origin_id in seen_origins:
                    diagnosis = "DUPLICATE_ORIGIN_IGNORED" if diagnosis == "CLEAN" else diagnosis
                    continue
                seen_origins.add(cl.origin_id)

                if not cl.sensor_calibrated:
                    uncal_sensors_signs.append(cl.reported_sign)
                    # Uncalibrated sensor with unknown polarity gives zero reliable direction!
                    continue

                if cl.sensor_id in seen_sensors:
                    # Common-mode shared sensor copies cannot add independent Fisher information!
                    diagnosis = "SHARED_SENSOR_NO_MULTIPLICATION" if diagnosis == "CLEAN" else diagnosis
                    continue
                seen_sensors.add(cl.sensor_id)

                has_calibrated_anchor = True
                rel = float(np.clip(cl.nominal_reliability, 0.51, 0.99))
                llr = math.log(rel / (1.0 - rel)) * (1.0 if cl.reported_sign == 1 else -1.0)
                log_odds += llr
                used_claims += 1

            # Check disagreement between multiple calibrated channels (possible physical fault vs unmodeled polarity)
            cal_signs = {c.reported_sign for c in fresh_only if c.sensor_calibrated}
            if len(cal_signs) > 1:
                diagnosis = "SENSOR_OR_WORLD_AMBIGUOUS"
                # Do NOT trigger automatic lexical mutation on unresolved instrument disagreement!
                prob_pos = 0.5
                self.cpu_s += time.process_time() - t0
                return {"pred": None, "prob_pos": prob_pos, "abstained": True, "diagnosis": diagnosis, "used_claims": used_claims, "false_mutations": 0}

            if (not has_calibrated_anchor) and uncal_sensors_signs:
                # Both (+, +) and (-, -) compatible with uncalibrated shared sensor -> explicitly UNRESOLVED!
                self.cpu_s += time.process_time() - t0
                return {"pred": None, "prob_pos": 0.5, "abstained": True, "diagnosis": "UNCALIBRATED_SENSOR_POLARITY_AMBIGUOUS", "used_claims": 0, "false_mutations": 0}

            prob_pos = 1.0 / (1.0 + math.exp(-np.clip(log_odds, -30.0, 30.0)))
            abstained = abs(prob_pos - 0.5) < 0.05
            pred = None if abstained else (1 if prob_pos >= 0.5 else -1)
        else:
            raise ValueError(f"Unknown consensus mode: {mode}")

        self.cpu_s += time.process_time() - t0
        return {
            "pred": pred,
            "prob_pos": round(float(prob_pos), 10),
            "abstained": abstained,
            "diagnosis": diagnosis,
            "used_claims": used_claims,
            "false_mutations": false_mutations,
        }
