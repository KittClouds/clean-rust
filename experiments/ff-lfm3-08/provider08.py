"""Typed Evidence Grounding Provider, Feature-ABI Parity Checker, Lexical Baseline, and Deterministic Applicability Engine."""
from dataclasses import asdict, dataclass
import hashlib
import time

import numpy as np
import torch
import torch.nn.functional as F

from arbiter07 import _forward_chunk, _prepare_padded_batch, _to_device_tensors
from common08 import (
    ACTION_LABELS,
    CoordArbiter,
    D2_CKPT_PATH,
    LFM3Extractor,
    PREMISE_LABELS,
    eval_linear_probe,
    fit_linear_probe,
)
import worlds_03 as w03
import worlds_05 as w05
import worlds_07 as w07


@dataclass
class PremiseReceipt:
    premise_idx: int
    question_text: str
    operator_id: str
    state: str
    state_id: int
    probs: list[float]
    margin: float
    q_ptr_entropy: float
    c_ptr_entropy_max: float
    selected_q_subj: str
    selected_q_obj: str
    in_inventory: dict[str, bool]
    matched_evidence: list[dict]
    envelope_warnings: list[str]


def _norm_entropy(probs_1d: torch.Tensor, mask_1d: torch.Tensor) -> float:
    """Normalized Shannon entropy in [0, 1] over valid span candidates."""
    valid = probs_1d[mask_1d]
    k = int(valid.numel())
    if k <= 1:
        return 0.0
    p = valid.clamp(min=1e-9)
    h = float(-(p * torch.log(p)).sum().item())
    return float(h / np.log(k))


def _span_text_from_words(text: str, w_spans: list[tuple[int, int]], span_pair: tuple[int, int]) -> str:
    i, j = span_pair
    return " ".join(text[w_spans[k][0] : w_spans[k][1]] for k in range(i, j + 1))


class D2GroundingProvider:
    """Typed read-only premise-grounding provider backed by frozen FF07 ArmD2_DirectRole_AuxSpan."""

    def __init__(self, ckpt_path=None):
        path = ckpt_path or D2_CKPT_PATH
        ck = torch.load(path, map_location="cpu", weights_only=False)
        self.c_m = ck["c_m"]
        self.c_s = ck["c_s"]
        self.q_m = ck["q_m"]
        self.q_s = ck["q_s"]
        self.arch_mode = ck["arch_mode"]
        self.parameters = int(ck["parameters"])
        self.model = CoordArbiter(hidden=len(self.c_m), arch_mode=self.arch_mode, max_span_words=4)
        self.model.load_state_dict(ck["state_dict"], strict=True)
        self.model.eval()

        h = hashlib.sha256()
        h.update(path.read_bytes())
        self.abi_spec = {
            "checkpoint_path": str(path),
            "checkpoint_sha256": h.hexdigest(),
            "arch_mode": self.arch_mode,
            "parameters": self.parameters,
            "hidden_size": int(len(self.c_m)),
            "surface": "L15_global",
            "max_span_words": 4,
            "canonical_leading_space": True,
        }

    def verify_feature_abi_parity(self, ext: LFM3Extractor, sentinel_items: list[dict]) -> dict:
        """
        Verify runtime Feature-ABI contract:
        Compare frozen L15_global extraction & D2 outputs on fixed sentinel prompts under
        batch_size=1 vs batch_size=16 (mixed-length GPU batching).
        """
        from common07 import extract_07_features

        f1 = extract_07_features(ext, sentinel_items, batch_size=1, max_span_words=4, include_ff05_embs=False)
        f16 = extract_07_features(ext, sentinel_items, batch_size=16, max_span_words=4, include_ff05_embs=False)

        max_q_diff = 0.0
        max_c_diff = 0.0
        for i in range(len(sentinel_items)):
            max_q_diff = max(max_q_diff, float(np.max(np.abs(f1["q_l15_words"][i] - f16["q_l15_words"][i]))))
            for c1, c16 in zip(f1["c_l15_words"][i], f16["c_l15_words"][i]):
                max_c_diff = max(max_c_diff, float(np.max(np.abs(c1 - c16))))

        u = np.arange(len(sentinel_items), dtype=np.int64)
        rows_dummy = [{"question": it["question_raw"], "operator_id": it.get("operator_id", "IDENTITY")} for it in sentinel_items]
        r1 = self.ground_premises(f1, sentinel_items, rows_dummy, u)
        r16 = self.ground_premises(f16, sentinel_items, rows_dummy, u)

        max_prob_diff = 0.0
        flips = 0
        for a, b in zip(r1, r16):
            max_prob_diff = max(max_prob_diff, max(abs(pa - pb) for pa, pb in zip(a.probs, b.probs)))
            if a.state != b.state:
                flips += 1

        return {
            "abi_spec": self.abi_spec,
            "n_sentinels": len(sentinel_items),
            "vocab_size": int(ext.tokenizer.vocab_size),
            "max_q_l15_diff": max_q_diff,
            "max_c_l15_diff": max_c_diff,
            "max_prob_diff": max_prob_diff,
            "decision_flips": flips,
            "abi_passed": (flips == 0 and max_q_diff < 5e-2 and max_c_diff < 5e-2),
        }

    def ground_premises(
        self,
        feat: dict,
        unique_items: list[dict],
        rows_meta: list[dict],
        u_idxs: np.ndarray,
        chunk_size: int = 512,
    ) -> list[PremiseReceipt]:
        """Run frozen D2 inference and return typed PremiseReceipt objects with provenance."""
        n = len(u_idxs)
        receipts: list[PremiseReceipt] = []
        with torch.inference_mode():
            for start in range(0, n, chunk_size):
                end = min(n, start + chunk_size)
                u_sub = u_idxs[start:end]
                pad = _prepare_padded_batch(feat, u_sub, self.c_m, self.c_s, self.q_m, self.q_s, max_span_words=4)
                bt = _to_device_tensors(pad, feat, u_sub, torch.device("cpu"))
                out_h = _forward_chunk(self.model, bt, sym_q=0.0, sym_c=0.0, hard_eval=True)

                # Compute pointer entropies for uncertainty gating diagnostics
                _, pq1 = (
                    out_h["lq1"],
                    F.softmax(out_h["lq1"].masked_fill(~bt["q_smask"], -1e9) / 0.35, dim=-1) * bt["q_smask"].float(),
                )
                pq2 = F.softmax(out_h["lq2"].masked_fill(~bt["q_smask"], -1e9) / 0.35, dim=-1) * bt["q_smask"].float()

                pc1 = F.softmax(out_h["lc1"].masked_fill(~bt["c_smask"], -1e9) / 0.35, dim=-1) * bt["c_smask"].float()
                pc2 = F.softmax(out_h["lc2"].masked_fill(~bt["c_smask"], -1e9) / 0.35, dim=-1) * bt["c_smask"].float()

                cmask_np = pad["c_cmask"]
                p_closed_np = torch.sigmoid(out_h["cmp_logit"]).numpy().astype(np.float64)
                cl_hard_np = out_h["cand_logits"].numpy().astype(np.float64)
                q1_idx_np = out_h["q1_idx"].numpy()
                q2_idx_np = out_h["q2_idx"].numpy()
                h_idx_np = out_h["h_idx"].numpy()
                o_idx_np = out_h["o_idx"].numpy()
                s1_np = out_h["s1"].numpy()
                s2_np = out_h["s2"].numpy()

                sp_qs_list = pad["sp_qs"].tolist()
                sp_qe_list = pad["sp_qe"].tolist()
                sp_cs_list = pad["sp_cs"].tolist()
                sp_ce_list = pad["sp_ce"].tolist()

                for loc_i in range(end - start):
                    g_i = start + loc_i
                    u = int(u_sub[loc_i])
                    it = unique_items[u]
                    txt = it["text"]
                    meta = rows_meta[g_i]
                    op = meta.get("operator_id", "IDENTITY")

                    if cmask_np[loc_i].any():
                        mx = float(np.max(cl_hard_np[loc_i, cmask_np[loc_i]]))
                        ps = 1.0 / (1.0 + np.exp(-mx))
                    else:
                        ps = 0.0
                    pc = p_closed_np[loc_i]
                    p_raw = np.array([ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)], dtype=np.float64)
                    p_adj = w03.apply_operator(p_raw, "NOT") if op == "NOT" else p_raw
                    st_id = int(np.argmax(p_adj))
                    sorted_p = np.sort(p_adj)
                    margin = float(sorted_p[-1] - sorted_p[-2])

                    q1_g = int(q1_idx_np[loc_i])
                    q2_g = int(q2_idx_np[loc_i])
                    q1_sp = (sp_qs_list[q1_g], sp_qe_list[q1_g])
                    q2_sp = (sp_qs_list[q2_g], sp_qe_list[q2_g])
                    q1_str = _span_text_from_words(txt, feat["q_w_spans"][u], q1_sp)
                    q2_str = _span_text_from_words(txt, feat["q_w_spans"][u], q2_sp)
                    in_inv = {
                        "subj": bool(pad["inv_grid"][loc_i, q1_g] > 0.5),
                        "obj": bool(pad["inv_grid"][loc_i, q2_g] > 0.5),
                    }

                    q_ent = 0.5 * (_norm_entropy(pq1[loc_i], bt["q_smask"][loc_i]) + _norm_entropy(pq2[loc_i], bt["q_smask"][loc_i]))
                    c_ents = []
                    matched_ev = []
                    nc = int(cmask_np[loc_i].sum())
                    for j in range(nc):
                        c_ents.append(0.5 * (_norm_entropy(pc1[loc_i, j], bt["c_smask"][loc_i, j]) + _norm_entropy(pc2[loc_i, j], bt["c_smask"][loc_i, j])))
                        if s1_np[loc_i, j] > 0.5 and s2_np[loc_i, j] > 0.5:
                            hg, og = int(h_idx_np[loc_i, j]), int(o_idx_np[loc_i, j])
                            h_str = _span_text_from_words(txt, feat["c_w_spans"][u][j], (sp_cs_list[hg], sp_ce_list[hg]))
                            o_str = _span_text_from_words(txt, feat["c_w_spans"][u][j], (sp_cs_list[og], sp_ce_list[og]))
                            matched_ev.append(
                                {
                                    "cand_idx": j,
                                    "sentence": it["cand_sentences"][j],
                                    "holder_span": h_str,
                                    "held_span": o_str,
                                    "exact_id_match": True,
                                }
                            )
                    c_ent_max = max(c_ents) if c_ents else 0.0

                    warnings = []
                    if margin < 0.45:
                        warnings.append("low_confidence_margin")
                    if q_ent > 0.35 or c_ent_max > 0.35:
                        warnings.append("high_pointer_entropy")
                    if op == "NOT" and q1_str == q2_str:
                        warnings.append("degenerate_same_arg")

                    receipts.append(
                        PremiseReceipt(
                            premise_idx=int(meta.get("premise_idx", g_i)),
                            question_text=meta["question"],
                            operator_id=op,
                            state=PREMISE_LABELS[st_id],
                            state_id=st_id,
                            probs=[float(x) for x in p_adj],
                            margin=margin,
                            q_ptr_entropy=q_ent,
                            c_ptr_entropy_max=c_ent_max,
                            selected_q_subj=q1_str,
                            selected_q_obj=q2_str,
                            in_inventory=in_inv,
                            matched_evidence=matched_ev,
                            envelope_warnings=warnings,
                        )
                    )
        return receipts


def _span_ctx_feats(words: list[str], span_pairs: list[tuple[int, int]], dim: int = 1024) -> np.ndarray:
    """Cheap structure-matched char-ngram span boundary features (ZERO LFM3)."""
    n_w = len(words)
    mat = np.zeros((len(span_pairs), dim), dtype=np.float64)
    for r_i, (i, j) in enumerate(span_pairs):
        prev_w = "<BOS>" if i == 0 else words[i - 1].lower()
        next_w = "<EOS>" if j == n_w - 1 else words[j + 1].lower()
        sw_l = words[i].lower()
        ew_l = words[j].lower()
        toks = [f"P_{prev_w}", f"N_{next_w}", f"S_{sw_l}", f"E_{ew_l}", f"LEN_{j - i + 1}"]
        for tag, s in [("P", prev_w), ("N", next_w), ("S", sw_l), ("E", ew_l)]:
            pad = f"<{s}>"
            for ng in (3, 4):
                if len(pad) >= ng:
                    toks.extend(f"{tag}{ng}_{pad[k:k+ng]}" for k in range(len(pad) - ng + 1))
        for tok in toks:
            h = int.from_bytes(hashlib.blake2b(tok.encode("utf-8"), digest_size=8).digest(), "big")
            col = h % dim
            sign = 1.0 if ((h >> 63) & 1) == 0 else -1.0
            mat[r_i, col] += sign
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    return np.divide(mat, np.maximum(norms, 1e-12))


class LexicalGrounder:
    """
    Cheap structure-matched classical comparator (ZERO LFM3):
    Fits multi-word span role probes ([other, q_subj, q_obj] and [other, holder, held])
    on TRAIN_07 only, then uses exact normalized string equality + inventory membership.
    """

    def __init__(self, dim: int = 1024):
        self.dim = dim
        self.q_probe = None
        self.c_probe = None
        self.fit_seconds = 0.0
        self.parameters = 0

    def fit_on_train07(self, max_span_words: int = 4):
        t0 = time.perf_counter()
        train07 = w07.build_07_train_worlds(n_families=180)
        qx_list, qy_list, cx_list, cy_list = [], [], [], []
        for r in train07:
            sel = w07.select_item_conditioned_07(r["observation_text"], r["question"])
            built = w05.build_prompt_with_sentence_spans(sel, r["question"])
            ann = w07.annotate_gold_spans(built, r["question"], max_span_words=max_span_words)
            txt, spans = built["text"], built["spans"]

            qws = w07.word_spans(txt, *spans["q"])
            qwords = [txt[s:e] for s, e in qws]
            q_pairs = w07.contiguous_span_indices(len(qwords), max_span_words=max_span_words)
            qx_list.append(_span_ctx_feats(qwords, q_pairs, self.dim))
            qy = np.zeros(len(q_pairs), dtype=np.int64)
            qy[ann["q_subj_idx"]] = 1
            qy[ann["q_obj_idx"]] = 2
            qy_list.append(qy)

            for j in range(built["n_candidates"]):
                cws = w07.word_spans(txt, *spans[f"c{j}"])
                cwords = [txt[s:e] for s, e in cws]
                c_pairs = w07.contiguous_span_indices(len(cwords), max_span_words=max_span_words)
                cx_list.append(_span_ctx_feats(cwords, c_pairs, self.dim))
                cy = np.zeros(len(c_pairs), dtype=np.int64)
                cy[ann["cands"][j]["holder_idx"]] = 1
                cy[ann["cands"][j]["held_idx"]] = 2
                cy_list.append(cy)

        self.q_probe = fit_linear_probe(np.concatenate(qx_list, axis=0), np.concatenate(qy_list), c_reg=2.0)
        self.c_probe = fit_linear_probe(np.concatenate(cx_list, axis=0), np.concatenate(cy_list), c_reg=2.0)
        self.fit_seconds = time.perf_counter() - t0
        self.parameters = int(2 * 3 * (self.dim + 1))

    def ground_premises(self, built_items: list[dict], rows_meta: list[dict], max_span_words: int = 4) -> tuple[list[PremiseReceipt], float]:
        t0 = time.perf_counter()
        receipts: list[PremiseReceipt] = []
        for idx, (it, meta) in enumerate(zip(built_items, rows_meta)):
            txt, spans = it["text"], it["spans"]
            op = meta.get("operator_id", "IDENTITY")

            qws = w07.word_spans(txt, *spans["q"])
            qwords = [txt[s:e] for s, e in qws]
            q_pairs = w07.contiguous_span_indices(len(qwords), max_span_words=max_span_words)
            _, qprobs, _ = eval_linear_probe(self.q_probe, _span_ctx_feats(qwords, q_pairs, self.dim))
            q1_idx = int(np.argmax(qprobs[:, 1]))
            q2_idx = int(np.argmax(qprobs[:, 2]))
            q1_str = " ".join(qwords[q_pairs[q1_idx][0] : q_pairs[q1_idx][1] + 1]).strip(" ,.:;?").lower()
            q2_str = " ".join(qwords[q_pairs[q2_idx][0] : q_pairs[q2_idx][1] + 1]).strip(" ,.:;?").lower()

            iws = w07.word_spans(txt, *spans["inv"])
            iwords = [txt[s:e] for s, e in iws]
            inv_pairs = w07.contiguous_span_indices(len(iwords), max_span_words=max_span_words)
            inv_set = {" ".join(iwords[a : b + 1]).strip(" ,.:;?").lower() for a, b in inv_pairs}
            in_inv = {"subj": q1_str in inv_set, "obj": q2_str in inv_set}

            matched_ev = []
            for j in range(it["n_candidates"]):
                cws = w07.word_spans(txt, *spans[f"c{j}"])
                cwords = [txt[s:e] for s, e in cws]
                c_pairs = w07.contiguous_span_indices(len(cwords), max_span_words=max_span_words)
                _, cprobs, _ = eval_linear_probe(self.c_probe, _span_ctx_feats(cwords, c_pairs, self.dim))
                h_idx = int(np.argmax(cprobs[:, 1]))
                o_idx = int(np.argmax(cprobs[:, 2]))
                h_str = " ".join(cwords[c_pairs[h_idx][0] : c_pairs[h_idx][1] + 1]).strip(" ,.:;?").lower()
                o_str = " ".join(cwords[c_pairs[o_idx][0] : c_pairs[o_idx][1] + 1]).strip(" ,.:;?").lower()
                if h_str == q1_str and o_str == q2_str:
                    matched_ev.append({"cand_idx": j, "sentence": it["cand_sentences"][j], "holder_span": h_str, "held_span": o_str, "exact_id_match": True})

            sup = len(matched_ev) > 0
            closed = in_inv["subj"] and in_inv["obj"]
            p_raw = np.array([1.0, 0.0, 0.0]) if sup else (np.array([0.0, 1.0, 0.0]) if closed else np.array([0.0, 0.0, 1.0]))
            p_adj = w03.apply_operator(p_raw, "NOT") if op == "NOT" else p_raw
            st_id = int(np.argmax(p_adj))
            receipts.append(
                PremiseReceipt(
                    premise_idx=int(meta.get("premise_idx", idx)),
                    question_text=meta["question"],
                    operator_id=op,
                    state=PREMISE_LABELS[st_id],
                    state_id=st_id,
                    probs=[float(x) for x in p_adj],
                    margin=1.0,
                    q_ptr_entropy=0.0,
                    c_ptr_entropy_max=0.0,
                    selected_q_subj=q1_str,
                    selected_q_obj=q2_str,
                    in_inventory=in_inv,
                    matched_evidence=matched_ev,
                    envelope_warnings=[],
                )
            )
        return receipts, time.perf_counter() - t0


def decide_applicability(
    receipts: list[PremiseReceipt],
    margin_gate: float = 0.0,
    entropy_gate: float | None = None,
) -> dict:
    """
    Deterministic Lexi-style multi-precondition composition rule:
      - BLOCKED    if ANY premise is CONTRADICTED
      - UNKNOWN    else if ANY premise is UNKNOWN (or gated to UNKNOWN)
      - APPLICABLE if EVERY premise is SUPPORTED
    """
    blocking, unknown, supporting = [], [], []
    effective_states = []
    for r in receipts:
        eff = r.state
        if (margin_gate > 0.0 and r.margin < margin_gate) or (
            entropy_gate is not None and max(r.q_ptr_entropy, r.c_ptr_entropy_max) > entropy_gate
        ):
            eff = "UNKNOWN"
        effective_states.append(eff)
        if eff == "CONTRADICTED":
            blocking.append(r.premise_idx)
        elif eff == "UNKNOWN":
            unknown.append(r.premise_idx)
        else:
            supporting.append(r.premise_idx)

    if blocking:
        dec = "BLOCKED"
    elif unknown:
        dec = "UNKNOWN"
    else:
        dec = "APPLICABLE"

    return {
        "decision": dec,
        "decision_id": ACTION_LABELS.index(dec),
        "effective_premise_states": effective_states,
        "blocking_premises": blocking,
        "unknown_premises": unknown,
        "supporting_premises": supporting,
    }


def receipt_to_dict(r: PremiseReceipt) -> dict:
    return asdict(r)
