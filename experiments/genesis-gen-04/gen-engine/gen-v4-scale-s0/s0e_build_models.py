"""GEN-V4-SCALE-S0-E: analytical storage and window models, evaluated from measured element sizes.

Every number here is either a measured constant (taken from the S0-B probe JSON) or a formula evaluated on
those constants. Nothing is implemented. Nothing is extrapolated from timing.

Outputs (this directory):
  V4_SCALE_S0_WINDOW_MEMORY_MODEL_V01.json

Usage: python -I s0e_build_models.py
"""
import datetime
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")
G_ALLOC = 32
G_OBSERVED_MAX = 28          # R23 max active group count (S0-C, per-query distribution)
SLOT_BYTES_CURRENT = 16      # winners_score f32 (4) + winners_qual f32 (4) + winners_kind WinnerKind (8)
SLOT_BYTES_O1 = 5            # ordinal u8 (1) + score f32 (4); qual and kind reconstructed from the group table
DOC_SCALAR_BYTES = 35        # doc_stamp 4, lexical 4, cov_weight 4, doc_final_scores 8, doc_tier 1, cov_uniform 4,
                             # cov_visible 4, doc_prerank 2, v3_inventory 4
DOC_TO_SLOT_BYTES = 4        # touched-only mapping (u32), assumed
GROUP_TABLE_BYTES_PER_GROUP = 136   # GroupItems size measured by S0-B (layout probe)
REVERSE_MAP_BYTES = 4       # touched-only reverse map (slot -> doc), u32, assumed
CACHE = {"L2_per_core_bytes": 512 * 1024, "L3_shared_bytes": 96 * 1024 * 1024}  # AMD 5800X3D as reported by the OS


def mb(x):
    return round(x / 1e6, 4)


def model_dense(n, width, slot_bytes):
    return n * (DOC_SCALAR_BYTES + width * slot_bytes)


def model_touched(t, n, width, slot_bytes):
    return t * (DOC_SCALAR_BYTES + width * slot_bytes) + n * DOC_TO_SLOT_BYTES + t * REVERSE_MAP_BYTES


def main():
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    coords = json.load(open(os.path.join(HERE, "V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json"), encoding="utf-8"))
    tn = {}
    for label, r in coords["regimes"].items():
        a = r["arms"]["A2_exhaustive"]["derived_from_totals"]
        tn[label] = a["touched_fraction_T_over_N"]

    out = {
        "schema": "genesis_v4_scale_s0.window_memory_model/v1",
        "generated_utc": now,
        "status": "ANALYTICAL_MODEL_ONLY (no implementation; no window size selected)",
        "constants": {
            "allocated_group_capacity_G": G_ALLOC,
            "observed_max_active_group_count_g_R23": G_OBSERVED_MAX,
            "slot_bytes_current_W0": SLOT_BYTES_CURRENT,
            "slot_bytes_ordinal_O1": SLOT_BYTES_O1,
            "doc_scalar_bytes_per_document": DOC_SCALAR_BYTES,
            "doc_to_slot_map_bytes_per_document_assumed": DOC_TO_SLOT_BYTES,
            "reverse_map_bytes_per_touched_assumed": REVERSE_MAP_BYTES,
            "group_table_bytes_per_group_measured": GROUP_TABLE_BYTES_PER_GROUP,
            "touched_fraction_measured": tn,
            "cache": CACHE,
        },
        "measured_sources": [
            "V4_SCALE_S0_ANATOMY_V01.json (element sizes, capacities at 200/10K/100K)",
            "V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json (T/N, g distribution)",
        ],
        "dense_full_storage_formulas": {
            "W0_dense_capacity_G": "N x (35 + 16 x G)",
            "W1_dense_active_width_gmax": "N x (35 + 16 x g_max)  [requires capacity = g_max; no saving at G = 32 unless the workload is capped]",
            "O1_dense_capacity_G_ordinal": "N x (35 + 5 x G) + group table (136 B per query group)",
            "O1_dense_active_width_gmax": "N x (35 + 5 x g_max) + group table",
        },
        "touched_only_formulas": {
            "W2_touched_capacity_G": "T x (35 + 16 x G) + N x 4 + T x 4",
            "W3_touched_active_gmax": "T x (35 + 16 x g_max) + N x 4 + T x 4",
            "O1_touched_G_ordinal": "T x (35 + 5 x G) + N x 4 + T x 4 + group table",
            "note": "Touched-only saves memory only when the maximum T over the workload is well below N. Measured T/N is 0.84 to 0.9998.",
        },
        "numerical_evaluation_N_100K": {},
        "numerical_evaluation_N_1M_analytical": {},
        "window_model_2048": {},
    }

    def evaluate(n):
        rows = {}
        rows["W0_dense_G_current"] = model_dense(n, G_ALLOC, SLOT_BYTES_CURRENT)
        rows["W1_dense_gmax_current"] = model_dense(n, G_OBSERVED_MAX, SLOT_BYTES_CURRENT)
        rows["O1_dense_G_ordinal"] = model_dense(n, G_ALLOC, SLOT_BYTES_O1)
        rows["O1_dense_gmax_ordinal"] = model_dense(n, G_OBSERVED_MAX, SLOT_BYTES_O1)
        base = rows["W0_dense_G_current"]
        out_rows = {}
        for k, v in rows.items():
            out_rows[k] = {"bytes": v, "MB_decimal": mb(v), "fraction_of_W0": round(v / base, 4)}
        for label, t_over_n in tn.items():
            t = int(round(t_over_n * n))
            out_rows[f"W2_touched_G_current[{label}]"] = {"bytes": model_touched(t, n, G_ALLOC, SLOT_BYTES_CURRENT),
                                                         "MB_decimal": mb(model_touched(t, n, G_ALLOC, SLOT_BYTES_CURRENT)),
                                                         "fraction_of_W0": round(model_touched(t, n, G_ALLOC, SLOT_BYTES_CURRENT) / base, 4),
                                                         "T_over_N": t_over_n}
        out_rows["T_max_equals_N_worst_case_W2_G_current"] = {"bytes": model_touched(n, n, G_ALLOC, SLOT_BYTES_CURRENT),
                                                             "MB_decimal": mb(model_touched(n, n, G_ALLOC, SLOT_BYTES_CURRENT)),
                                                             "fraction_of_W0": round(model_touched(n, n, G_ALLOC, SLOT_BYTES_CURRENT) / base, 4)}
        return out_rows

    out["numerical_evaluation_N_100K"] = evaluate(100_000)
    out["numerical_evaluation_N_1M_analytical"] = evaluate(1_000_000)

    # window model: M_window = M_document_state + M_winners + M_cursors + M_survivors + M_other
    W_docs = 2048
    cursors = G_ALLOC * 10 * 8        # per group, up to 10 expansions, one 8 B cursor each (assumed layout)
    survivors = 150 * 16              # K_A = 150, (f32 score, u32 doc) padded to 16 B (assumed)
    other = 4096                      # placeholder, documented as assumption
    for label, slot in [("current_16B", SLOT_BYTES_CURRENT), ("ordinal_O1_5B", SLOT_BYTES_O1)]:
        doc_state = W_docs * DOC_SCALAR_BYTES
        winners = W_docs * G_ALLOC * slot
        total = doc_state + winners + cursors + survivors + other
        out["window_model_2048"][label] = {
            "M_document_state_bytes": doc_state,
            "M_winners_bytes": winners,
            "M_cursors_bytes_assumed_layout": cursors,
            "M_survivors_bytes": survivors,
            "M_other_bytes_assumed": other,
            "M_window_total_bytes": total,
            "fits_L2_per_core_512KiB": total <= CACHE["L2_per_core_bytes"],
            "fits_L3_shared_96MiB": total <= CACHE["L3_shared_bytes"],
            "winner_payload_fits_L2": winners <= CACHE["L2_per_core_bytes"],
            "measured_cache_residency": "NOT_MEASURED",
        }
    out["window_size_selected"] = None
    out["window_size_statement"] = "No universal window size is selected in S0. The model is a function of the window size and the measured widths."

    with open(os.path.join(HERE, "V4_SCALE_S0_WINDOW_MEMORY_MODEL_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    n100 = out["numerical_evaluation_N_100K"]
    print({k: n100[k]["MB_decimal"] for k in ["W0_dense_G_current", "W1_dense_gmax_current", "O1_dense_G_ordinal", "O1_dense_gmax_ordinal"]})
    print("window 16B total", out["window_model_2048"]["current_16B"]["M_window_total_bytes"],
          "window 5B total", out["window_model_2048"]["ordinal_O1_5B"]["M_window_total_bytes"])


if __name__ == "__main__":
    main()
