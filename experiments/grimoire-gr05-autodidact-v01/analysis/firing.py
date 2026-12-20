"""Rule-firing audit: which acquired rules actually rewrite, per family, on each Stage 3 evaluation population.

Uses a tracing copy of the normaliser (same semantics as sidecar/ad/discovery.normalize) that records which rule
performed each root rewrite. Also reports whether any final answer differs between the full rule set and the
census-family-only rule set, so that "fired" and "changed the answer" are reported separately.

    python -I -B analysis/firing.py <out.json>
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "sidecar" / "ad"))
sys.path.insert(0, str(HERE / "sidecar" / "screens"))

from development import EVAL_KINDS, STAGE3_HISTORY_SEEDS, develop_history, eval_seeds  # noqa: E402
from discovery import Oracle  # noqa: E402
from gen import population  # noqa: E402
from terms import ATOM, NOT, binop, matches, neg, size, substitute  # noqa: E402


def traced_normalize(t, rules, fired):
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(traced_normalize(t[1], rules, fired))
    else:
        t = binop(t[0], traced_normalize(t[1], rules, fired), traced_normalize(t[2], rules, fired))
    for rule in rules:
        l, r = rule
        if size(l) > size(t):
            continue
        for env in matches(l, t, {}):
            fired.append(rule)
            return traced_normalize(substitute(r, env), rules, fired)
    return t


def main(out_path):
    oracle = Oracle()
    result = {"scope": "rule-firing audit on frozen Stage 3 learners; analysis only", "histories": []}
    for h_index, seed in enumerate(STAGE3_HISTORY_SEEDS, start=1):
        _dev, learner = develop_history(oracle, seed)
        full = list(learner.rules)
        census_only = [r for r in full if learner.rule_source.get(r) == "census"]
        seeds = eval_seeds(h_index)
        per_pop = {}
        for pop_name, kind in EVAL_KINDS.items():
            targets, _d, _a = population(kind, seeds[pop_name], 192, 6, 9)
            fired_census = fired_experience = 0
            answers_changed = 0
            experience_firing_targets = 0
            for t in targets:
                fired = []
                out_full = traced_normalize(t, full, fired)
                out_census = traced_normalize(t, census_only, [])
                families = [learner.rule_source.get(r) for r in fired]
                fired_census += families.count("census")
                fired_experience += families.count("experience")
                if "experience" in families:
                    experience_firing_targets += 1
                if out_full != out_census:
                    answers_changed += 1
            per_pop[pop_name] = {
                "targets": len(targets),
                "root_rewrites_census": fired_census,
                "root_rewrites_experience": fired_experience,
                "targets_where_experience_rule_fired": experience_firing_targets,
                "targets_where_answer_differs_from_census_only": answers_changed,
            }
        result["histories"].append({"history": h_index, "seed": seed, "rules": len(full),
                                    "census_rules": len(census_only), "populations": per_pop})
    totals = {}
    for pop in EVAL_KINDS:
        totals[pop] = {k: sum(h["populations"][pop][k] for h in result["histories"])
                       for k in ("targets", "root_rewrites_census", "root_rewrites_experience",
                                 "targets_where_experience_rule_fired",
                                 "targets_where_answer_differs_from_census_only")}
    result["totals"] = totals
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    for pop, t in totals.items():
        print(pop, t)


if __name__ == "__main__":
    main(sys.argv[1])
