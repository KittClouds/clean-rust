"""GEN-V4-01B source patch for the isolated tree gen-engine-v4-01b (copy of the cap-32 FOB reference).

Changes (each anchor asserted exactly once):
  1. lib.rs: declare the competitive module.
  2. direct_runtime.rs:
     a. DenseScratch gains competitive_k, competitive_cert, bound_audit, audit_on (default off).
     b. The historical per-candidate loop body moves unchanged into structural_score_one (the only
        textual change is the hard-filter `continue` becoming `return None`).
     c. competitive_multiplier (envelope K), insert_top, competitive_scan are added.
     d. The loop in search_into_impl becomes a dispatch: competitive when competitive_k is set,
        otherwise the historical exhaustive-over-structural-depth loop (plus optional audit).
  3. pipeline.rs: QueryWorkspace gains set_competitive_k, set_bound_audit, certificate and audit getters.

Usage: python -I patch_v4_01b.py <tree_root>
"""
import sys
import os


def load(path):
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    crlf = "\r\n" in text
    return text.replace("\r\n", "\n"), crlf


def save(path, text, crlf):
    if crlf:
        text = text.replace("\n", "\r\n")
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def once(text, anchor, label):
    n = text.count(anchor)
    assert n == 1, f"{label}: anchor count {n} != 1"
    return text


def replace_once(text, old, new, label):
    once(text, old, label)
    return text.replace(old, new, 1)


def patch_lib(root):
    p = os.path.join(root, "src", "lib.rs")
    t, crlf = load(p)
    t = replace_once(t, "pub mod acq_v01;\n", "pub mod acq_v01;\npub mod competitive;\n", "lib.rs module")
    save(p, t, crlf)


METHODS_ANCHOR = "    fn search_into_impl<S: TelemetrySink>(\n"

NEW_METHODS_HEAD = """    /// GEN-V4-01B: structural score of one admitted candidate. This is the historical scoring loop
    /// body moved without change; the only edit is the metadata hard filter returning `None`.
    #[inline]
    fn structural_score_one<S: TelemetrySink>(
        &self,
        scratch: &mut DenseScratch,
        ci: usize,
        group_count: usize,
        t_ref: i64,
        m061_sd: bool,
        m062_sd: bool,
    ) -> Option<f64> {
"""

NEW_METHODS_TAIL = r"""        Some(final_sc)
    }

    /// GEN-V4-01B: multiplier `K` of the candidate envelope `U_i = K * cs_i`.
    /// `K = (1 + B) * (1 + u)^2 * (1 + 2^-40)` with `u = 2^-24`, `B = (1 + u)^5 * W`, and
    /// `W = w_prox + w_ord * O + w_phr + w_seg` over the f32 weight values, where `O` is the
    /// M05.2 order ceiling `max(bonus, 1, 0.5)` (or 1 without passive). Returns the reason when the
    /// configuration lies outside the proof domain (see V4_01B_EXECUTABLE_BOUND_PROOF_V02.md).
    pub fn competitive_multiplier(&self) -> Result<f64, &'static str> {
        let v3 = self.v3.as_ref().ok_or("NoV3Configuration")?;
        if v3.entropy.is_some() {
            return Err("EntropyArmUnsupported");
        }
        if !matches!(v3.admission, V3Admission::Continuous { .. }) {
            return Err("NonContinuousAdmissionUnsupported");
        }
        let c = &self.cfg;
        for w in [c.proximity_weight, c.order_weight, c.phrase_weight, c.segment_weight] {
            if !(w.is_finite() && w >= 0.0) {
                return Err("NegativeOrNonFiniteCoherenceWeight");
            }
        }
        if !(c.proximity_decay.is_finite() && c.proximity_decay > 0.0) {
            return Err("ProximityDecayUnsupported");
        }
        if let Some(sf) = c.m06_text_stale_factor {
            if !(sf.is_finite() && (0.0..=1.0).contains(&sf)) {
                return Err("StaleFactorOutsideUnitInterval");
            }
        }
        let ord_max = if c.m05_passive_max_window.is_some() {
            if !(c.m05_voice_order_bonus.is_finite() && c.m05_voice_order_bonus >= 0.0) {
                return Err("PassiveBonusUnsupported");
            }
            f64::from(c.m05_voice_order_bonus).max(1.0).max(0.5)
        } else {
            1.0
        };
        let u = 2f64.powi(-24);
        let w_sum = f64::from(c.proximity_weight)
            + f64::from(c.order_weight) * ord_max
            + f64::from(c.phrase_weight)
            + f64::from(c.segment_weight);
        let b = (1.0 + u).powi(5) * w_sum;
        Ok((1.0 + b) * (1.0 + u).powi(2) * (1.0 + 2f64.powi(-40)))
    }

    fn insert_top(top: &mut Vec<(f64, u32)>, k: usize, item: (f64, u32)) {
        let pos = top
            .iter()
            .position(|x| match item.0.total_cmp(&x.0) {
                std::cmp::Ordering::Greater => true,
                std::cmp::Ordering::Less => false,
                std::cmp::Ordering::Equal => item.1 < x.1,
            })
            .unwrap_or(top.len());
        if pos < k {
            top.insert(pos, item);
            top.truncate(k);
        }
    }

    /// GEN-V4-01B competitive scalar scan over the frozen admitted inventory. Candidates are visited
    /// in pool order (envelope descending). The scan stops only when the next envelope is strictly
    /// below the k-th exact score; equal envelopes are evaluated. Unsupported configuration or
    /// numerical state falls back to exhaustive evaluation with no competitive certificate.
    fn competitive_scan<S: TelemetrySink>(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        t_ref: i64,
        m061_sd: bool,
        m062_sd: bool,
        k: usize,
        mult: Result<f64, &'static str>,
    ) {
        use crate::competitive::{
            CompetitiveCertificate, Termination, BOUND_CONTRACT, CERT_VERSION, COMPARATOR, SCOPE,
        };
        let n = scratch.pool_cands.len();
        let mut cert = CompetitiveCertificate {
            version: CERT_VERSION,
            bound_contract: BOUND_CONTRACT,
            scope: SCOPE,
            comparator: COMPARATOR,
            k_requested: k,
            inventory_size: n,
            ..Default::default()
        };
        let mut fallback: Option<&'static str> = None;
        if k == 0 {
            fallback = Some("ZeroRequestedK");
        } else if let Err(reason) = mult {
            fallback = Some(reason);
        } else {
            let mut prev: Option<(f32, u32)> = None;
            for &(cs, doc, _) in scratch.pool_cands.iter() {
                if !(cs.is_finite() && cs >= 0.0 && cs <= f32::MAX / 4.0) {
                    fallback = Some("NonFiniteOrOutOfRangeKey");
                    break;
                }
                if let Some((pc, pd)) = prev {
                    if cs > pc || (cs == pc && doc < pd) {
                        fallback = Some("InventoryOrderViolation");
                        break;
                    }
                }
                prev = Some((cs, doc));
            }
        }
        if let Some(reason) = fallback {
            cert.k_multiplier = mult.unwrap_or(0.0);
            for ci in 0..n {
                if let Some(f) =
                    self.structural_score_one::<S>(scratch, ci, group_count, t_ref, m061_sd, m062_sd)
                {
                    let (_, doc, _) = scratch.pool_cands[ci];
                    scratch.doc_final_scores[doc as usize] = f;
                    scratch.pool_scored.push((f, doc));
                }
            }
            cert.evaluated = scratch.pool_scored.len();
            cert.excluded = n - cert.evaluated;
            cert.termination = Termination::FallbackUnsupported(reason);
            cert.exact_scalar_topk = "NOT_CERTIFIED_FALLBACK_EXHAUSTIVE";
            scratch.competitive_cert = cert;
            return;
        }
        let m = mult.unwrap_or(0.0);
        cert.k_multiplier = m;
        let mut top: Vec<(f64, u32)> = Vec::with_capacity(k + 1);
        let mut violated_any = false;
        let mut viol_count: u64 = 0;
        let mut excluded = 0_usize;
        let mut stopped = false;
        let mut pruned = 0_usize;
        for ci in 0..n {
            let (cs, doc, _) = scratch.pool_cands[ci];
            let u = m * f64::from(cs);
            if !violated_any && top.len() == k && u < top[k - 1].0 {
                pruned = n - ci;
                cert.max_remaining_upper = Some(u);
                stopped = true;
                break;
            }
            match self.structural_score_one::<S>(scratch, ci, group_count, t_ref, m061_sd, m062_sd) {
                None => excluded += 1,
                Some(f) => {
                    scratch.doc_final_scores[doc as usize] = f;
                    scratch.pool_scored.push((f, doc));
                    if scratch.audit_on {
                        scratch.bound_audit.record(cs, f, u);
                    }
                    if !f.is_finite() || f > u {
                        violated_any = true;
                        viol_count += 1;
                    }
                    Self::insert_top(&mut top, k, (f, doc));
                }
            }
        }
        let kth = if top.len() == k { Some(top[k - 1].0) } else { None };
        cert.kth_exact = kth;
        cert.pruned = pruned;
        cert.excluded = excluded;
        cert.evaluated = scratch.pool_scored.len();
        cert.tie_boundary_evaluated =
            kth.map_or(0, |t| scratch.pool_scored.iter().filter(|x| x.0 == t).count());
        cert.bound_violations = viol_count;
        cert.termination = if violated_any {
            Termination::FallbackBoundViolation
        } else if stopped {
            Termination::BoundExclusion
        } else if n < k {
            Termination::InventoryBelowK
        } else {
            Termination::Exhaustive
        };
        cert.exact_scalar_topk = if violated_any {
            "NOT_CERTIFIED_BOUND_VIOLATION"
        } else {
            "CERTIFIED_INVENTORY_RELATIVE"
        };
        scratch.competitive_cert = cert;
    }

"""

DISPATCH = """        scratch.pool_scored.clear();
        scratch.bound_audit = crate::competitive::BoundAudit::default();
        scratch.competitive_cert = crate::competitive::CompetitiveCertificate::default();
        let mult = self.competitive_multiplier();
        match scratch.competitive_k {
            Some(k) => {
                self.competitive_scan::<S>(scratch, group_count, t_ref, m061_sd, m062_sd, k, mult)
            }
            None => {
                for ci in 0..scratch.pool_cands.len() {
                    if let Some(final_sc) =
                        self.structural_score_one::<S>(scratch, ci, group_count, t_ref, m061_sd, m062_sd)
                    {
                        let (cs, doc, _) = scratch.pool_cands[ci];
                        if scratch.audit_on {
                            match mult {
                                Ok(m) => scratch.bound_audit.record(cs, final_sc, m * f64::from(cs)),
                                Err(_) => scratch.bound_audit.unsupported += 1,
                            }
                        }
                        scratch.doc_final_scores[doc as usize] = final_sc;
                        scratch.pool_scored.push((final_sc, doc));
                    }
                }
            }
        }
"""


def patch_direct(root):
    p = os.path.join(root, "src", "direct_runtime.rs")
    t, crlf = load(p)

    # 2a. DenseScratch fields
    t = replace_once(
        t,
        "    ent_ratio_n: u32,\n}\n",
        "    ent_ratio_n: u32,\n"
        "    // GEN-V4-01B competitive scheduler (caller-owned; None selects the historical loop)\n"
        "    pub competitive_k: Option<usize>,\n"
        "    pub competitive_cert: crate::competitive::CompetitiveCertificate,\n"
        "    pub bound_audit: crate::competitive::BoundAudit,\n"
        "    pub audit_on: bool,\n"
        "}\n",
        "scratch struct",
    )
    t = replace_once(
        t,
        "            ent_ratio_n: 0,\n        }\n",
        "            ent_ratio_n: 0,\n"
        "            competitive_k: None,\n"
        "            competitive_cert: crate::competitive::CompetitiveCertificate::default(),\n"
        "            bound_audit: crate::competitive::BoundAudit::default(),\n"
        "            audit_on: false,\n"
        "        }\n",
        "scratch init",
    )

    # 2b/2d. Extract loop body and replace loop with dispatch
    header = "        scratch.pool_scored.clear();\n\n        for ci in 0..scratch.pool_cands.len() {\n"
    footer = "            scratch.doc_final_scores[di] = final_sc;\n            scratch.pool_scored.push((final_sc, doc));\n        }\n"
    once(t, header, "loop header")
    once(t, footer, "loop footer")
    h0 = t.index(header)
    f0 = t.index(footer)
    assert f0 > h0
    body = t[h0 + len(header) : f0]
    assert "let (cs, doc, _) = scratch.pool_cands[ci];" in body, "body start"
    assert body.endswith("            }\n"), "body end"
    hard = (
        "activity_excluded::<S>(scratch, MechanismId::M06_1Validity, 1);\n"
        + " " * 28
        + "continue;\n"
    )
    assert body.count(hard) == 1, "hard-filter continue"
    body = body.replace(
        hard,
        "activity_excluded::<S>(scratch, MechanismId::M06_1Validity, 1);\n" + " " * 28 + "return None;\n",
    )
    dedented_lines = []
    for line in body.split("\n"):
        if line.strip() == "":
            dedented_lines.append("")
            continue
        assert line.startswith(" " * 12), f"unexpected indent: {line!r}"
        dedented_lines.append(line[4:])
    body = "\n".join(dedented_lines)
    # body ends with newline; drop the trailing empty element produced by split when needed
    method = NEW_METHODS_HEAD + body + NEW_METHODS_TAIL

    end = f0 + len(footer)
    t = t[:h0] + DISPATCH + t[end:]

    # insert methods before search_into_impl (inside impl DenseIndex)
    t = replace_once(t, METHODS_ANCHOR, method + METHODS_ANCHOR, "search_into_impl anchor")
    save(p, t, crlf)


def patch_pipeline(root):
    p = os.path.join(root, "src", "pipeline.rs")
    t, crlf = load(p)
    anchor = "impl QueryWorkspace {\n    fn new(index: &DenseIndex) -> Self {\n"
    methods = (
        "impl QueryWorkspace {\n"
        "    /// GEN-V4-01B: `Some(k)` selects the competitive scalar scheduler; `None` the historical loop.\n"
        "    pub fn set_competitive_k(&mut self, k: Option<usize>) {\n"
        "        self.scratch.competitive_k = k;\n"
        "    }\n\n"
        "    /// GEN-V4-01B: enable per-candidate bound-audit recording (verification passes only).\n"
        "    pub fn set_bound_audit(&mut self, on: bool) {\n"
        "        self.scratch.audit_on = on;\n"
        "    }\n\n"
        "    pub fn competitive_certificate(&self) -> &crate::competitive::CompetitiveCertificate {\n"
        "        &self.scratch.competitive_cert\n"
        "    }\n\n"
        "    pub fn bound_audit(&self) -> &crate::competitive::BoundAudit {\n"
        "        &self.scratch.bound_audit\n"
        "    }\n\n"
        "    fn new(index: &DenseIndex) -> Self {\n"
    )
    t = replace_once(t, anchor, methods, "QueryWorkspace impl")
    save(p, t, crlf)


if __name__ == "__main__":
    root = sys.argv[1]
    patch_lib(root)
    patch_direct(root)
    patch_pipeline(root)
    print("patched", root)
