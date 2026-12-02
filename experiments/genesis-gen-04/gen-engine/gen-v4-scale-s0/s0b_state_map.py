"""GEN-V4-SCALE-S0-B: source-grounded state map of the dense query workspace (S0 FOB cap-32 reference).

Scans the S0 tree sources for every reference to a per-query state field of `DenseScratch` (direct_runtime.rs)
and of `QueryWorkspace` (pipeline.rs). Each site records its line, its innermost enclosing function, its
outermost enclosing function (brace-depth scoping), and an access class from a lexical heuristic:
write = assignment, compound assignment, or mutating method; read = any other reference.

Outputs (this directory):
  V4_SCALE_S0_STATE_SITES_V01.json      raw sites per state variable
  V4_SCALE_S0_STATE_FUNCTIONS_V01.json  per innermost function: fields written and read

Usage: python -I s0b_state_map.py <S0_tree_root> <out_dir>
"""
import json
import os
import re
import sys

FIELDS_SCRATCH = [
    "doc_stamp", "epoch", "touched", "lexical", "cov_weight", "winners_score", "winners_qual", "winners_kind",
    "pool_cands", "pre_cap_candidates", "mechanism_activity", "pool_scored", "by_field", "fpg", "menu_cur_g",
    "menu_pool_max_g", "menu_remaining", "rev_max", "out_internal_docs", "doc_final_scores", "pack_menu_max_g",
    "pack_cur_g", "pack_rem_docs", "pack_sel_docs", "pack_att_docs", "doc_tier", "cov_uniform", "cov_visible",
    "acq_counters", "v3_diag", "v3_inventory", "doc_prerank", "v3_wg", "v3_group_count", "v3_smax", "v3_sel",
    "v3_steps", "v3_nsteps", "v3_final_cur", "v3_final_masks", "v3_rem_bytes", "v3_rem_tokens",
    "v3_item_limit_hit", "v3_rel_denom", "v3_byte_budget", "v3_token_budget", "ent_rpci", "ent_e", "ent_rep",
    "ent_diag", "ent_lex", "ent_ratio_sum", "ent_ratio_n",
]
FIELDS_WORKSPACE = ["menu_ids", "packed_ids", "greedy_ids"]

FN_RE = re.compile(r"^\s*(?:pub(?:\([a-z]+\))?\s+)?fn\s+([A-Za-z_][A-Za-z0-9_]*)")
MUTATORS = (".fill(", ".push(", ".clear(", ".insert(", ".sort", ".truncate(", ".resize(", ".extend(",
            ".iter_mut(", ".retain(", ".swap(", ".reserve(", ".pop(", ".drain(", ".dedup", ".set(")
STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"')


def classify(line, field):
    """Access class of the first occurrence of `field` on the line: write, read, or ref if unparsed."""
    m = re.search(r"\b(?:scratch|ws|self|workspace|s)\.%s\b" % re.escape(field), line)
    if not m:
        m = re.search(r"\b%s\b" % re.escape(field), line)
        if not m:
            return "ref"
    tail = line[m.end():]
    tail2 = re.sub(r"^\s*\[[^\]]*\]", "", tail)
    if re.match(r"\s*(?:[-+*/|&^]|<<|>>)?=(?!=)", tail2):
        return "write"
    if any(x in tail2[:80] for x in MUTATORS):
        return "write"
    if "&mut " in line[max(0, m.start() - 6):m.start()]:
        return "write"
    return "read"


def code_only(line):
    """The line with string literals blanked and any // comment removed (for brace counting)."""
    line = STRING_RE.sub('""', line)
    idx = line.find("//")
    return line if idx < 0 else line[:idx]


def scan(path, fields, out_sites, label):
    with open(path, encoding="utf-8") as f:
        lines = f.read().split("\n")
    stack = []  # entries: (name, brace depth at which the body opened)
    depth = 0
    pending = None
    for i, line in enumerate(lines, start=1):
        is_comment = line.lstrip().startswith("//")
        m = FN_RE.match(line)
        if m and not is_comment:
            pending = m.group(1)
        inner = stack[-1][0] if stack else "<module>"
        outer = stack[0][0] if stack else "<module>"
        if not is_comment:
            for fld in fields:
                if re.search(r"\b%s\b" % re.escape(fld), line):
                    out_sites.setdefault(fld, []).append({
                        "file": label, "line": i, "function": inner, "top_function": outer,
                        "access": classify(line, fld), "text": line.strip()[:160]})
        for ch in code_only(line):
            if ch == "{":
                depth += 1
                if pending:
                    stack.append((pending, depth))
                    pending = None
            elif ch == "}":
                if stack and stack[-1][1] == depth:
                    stack.pop()
                depth -= 1


def main():
    root, out_dir = sys.argv[1], sys.argv[2]
    src = os.path.join(root, "src")
    sites = {}
    scan(os.path.join(src, "direct_runtime.rs"), FIELDS_SCRATCH, sites, "src/direct_runtime.rs")
    scan(os.path.join(src, "pipeline.rs"), FIELDS_WORKSPACE, sites, "src/pipeline.rs")
    per_fn = {}
    for fld, lst in sites.items():
        for s in lst:
            d = per_fn.setdefault(s["function"], {"writes": set(), "reads": set()})
            (d["writes"] if s["access"] == "write" else d["reads"]).add(fld)
    summary = {
        "schema": "genesis_v4_scale_s0.state_sites/v1",
        "tree": "experiments/genesis-gen-04/gen-engine-scale-s0",
        "method": "lexical scan with brace-depth scoping; access = write | read (heuristic, see s0b_state_map.py)",
        "state_fields": {"DenseScratch": FIELDS_SCRATCH, "QueryWorkspace": FIELDS_WORKSPACE},
        "sites": sites,
    }
    fn_summary = {
        "schema": "genesis_v4_scale_s0.state_functions/v1",
        "functions": {k: {"writes": sorted(v["writes"]), "reads": sorted(v["reads"])} for k, v in sorted(per_fn.items())},
    }
    with open(os.path.join(out_dir, "V4_SCALE_S0_STATE_SITES_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(summary, f, indent=1)
        f.write("\n")
    with open(os.path.join(out_dir, "V4_SCALE_S0_STATE_FUNCTIONS_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(fn_summary, f, indent=1)
        f.write("\n")
    n = sum(len(v) for v in sites.values())
    print("sites:", n, "fields with sites:", len(sites), "innermost functions:", len(per_fn))


if __name__ == "__main__":
    main()
