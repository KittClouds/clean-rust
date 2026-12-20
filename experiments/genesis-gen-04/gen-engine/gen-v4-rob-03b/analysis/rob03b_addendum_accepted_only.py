import json, statistics as st, os
from collections import defaultdict
S = "C:/Users/shuga/AppData/Local/Temp/claude/b481879dcb68434f/f69225e4-8e9e-480e-a43d-bf44541425d3/scratchpad/addendum"
out = {"schema": "rob03b.resource_accepted_only/v02",
       "rule": "a row is refused when its query has more than 128 raw tokens (QueryTooLarge on C128); refused rows are reported separately from accepted-query cost",
       "refused_rows": [], "counters": {}, "timing": {}}
for r in ['rare', 'mixed', 'ubiquitous']:
    q = json.load(open(f"{S}/{r}_q.json"))
    raw = {(x['width'], x['q']): x['raw_tokens'] for x in q}
    refused = {k for k, v in raw.items() if v > 128}
    for k in sorted(refused):
        out["refused_rows"].append({"regime": r, "width_words": k[0], "q": k[1], "raw_tokens": raw[k]})
    c = json.load(open(f"raw/resource/c128_counters_{r}.json"))['rows']
    acc = defaultdict(list); ref = defaultdict(list)
    for row in c:
        (ref if (row['width'], row['q']) in refused else acc)[row['width']].append(row)
    out["counters"][r] = {str(w): {"accepted_n": len(v),
        "candidate_mean": round(st.mean(x['candidate_count'] for x in v), 2),
        "posting_visits_mean": round(st.mean(x['posting_visits'] for x in v)),
        "touched_mean": round(st.mean(x['touched_docs'] for x in v)),
        "alloc_bytes_mean": round(st.mean(x['alloc_bytes'] for x in v)),
        "retained_bytes": v[0]['retained_bytes'],
        "refused_n": len(ref[w]),
        "refused_alloc_bytes": [x['alloc_bytes'] for x in ref[w]]} for w, v in sorted(acc.items())}
    out["timing"][r] = {}
    for arm in ['c128', 'p32']:
        t = json.load(open(f"raw/resource/timing_{arm}_{r}.json"))['rows']
        ta = defaultdict(list); tr = defaultdict(list)
        for row in t:
            (tr if (row['width'], row['q']) in refused else ta)[row['width']].append(row['median_us'])
        out["timing"][r][arm] = {str(w): {"accepted_n": len(ta[w]),
            "accepted_median_us_mean": round(st.mean(ta[w]), 1),
            "refused_n": len(tr[w]),
            "refused_median_us": round(st.mean(tr[w]), 1) if tr[w] else None} for w in sorted(ta)}
os.makedirs("analysis_out", exist_ok=True)
json.dump(out, open("analysis_out/rob03b_resource_accepted_only_v02.json", "w"), indent=1)
print("refused:", out["refused_rows"])
for r in ['rare', 'mixed', 'ubiquitous']:
    print(r, "counters", {w: (v['accepted_n'], v['candidate_mean'], v['posting_visits_mean'], v['refused_n']) for w, v in out['counters'][r].items()})
    print(r, "timing c128", {w: (v['accepted_n'], v['accepted_median_us_mean'], v['refused_n'], v['refused_median_us']) for w, v in out['timing'][r]['c128'].items()})
