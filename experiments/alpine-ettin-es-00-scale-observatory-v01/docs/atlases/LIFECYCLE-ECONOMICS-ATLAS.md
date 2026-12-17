# Lifecycle economics atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Learned proposals are not free.** The recorded AE-03 training cost (51.0 / 51.3 / 51.9 s for s31–s33; CPU) is charged against the marginal
per-task J saving relative to R32, for horizons N ∈ {1, 2, …, 128}.

- Noise-free B: A6 never saves (it needs more observations than R32 at every n ≥ 8, all seeds). A7 saves only for some seeds and only at
  high observation prices. At c_o = 1 s, A7 s32 breaks even within 128 tasks only at n = 64 (116 tasks). n = 8, 16, 32 need 206–367 tasks, and
  at c_o = 100 ms it needs > 7,500 tasks. At c_o ≤ 10 ms it never breaks even.
- Against the strongest admitted comparator (A2 noise-free; CA or R32 noisy) no learned mechanism shows a net benefit at any price or
  horizon. A2 beats A7 s32 by 0.77 observations at n = 128 noise-free, at lower cost.
- Marginal inference: A6/A7 cost 0.08–0.25 s per decision at n = 128, which is 110–350× R32.

Previous finding (AE-03: the learned proposal is rejected) **remains stable** under scale. H3 is not supported.
