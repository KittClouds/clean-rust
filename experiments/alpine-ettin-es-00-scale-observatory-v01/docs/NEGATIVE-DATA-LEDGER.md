# Negative data ledger

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

Negative, null, failed and censored evidence is preserved here, not summarised away.

1. **Learned proposals (A6/A7) remain uneconomic.** They are worse than A2 noise-free and not better than CA/R32 under noise. Lifecycle
   break-even within 128 tasks occurs only for A7 s32 at n = 64 with c_o = 1 s, and A2 dominates it even there.
2. **Exhaustive EIG A4** timed out at pool 2^20 (D) and stopped at n = 12 under noise (B; RESOURCE_STOP at 1536 MiB, TIMEOUT at 4096 MiB).
3. **Explicit joint composition** stopped at m = 8 in C0, C1 and C1×C2 (TIMEOUT; RESOURCE_STOP under the 1024 MiB cap).
4. **Factored shared-budget DP** stopped at m = 64 (B2) and m = 16 (B3).
5. **P4 exact foresight** stopped at A16 h8. **P2** stopped at A8 h8 and A16 h8. **P5** compile is blocked at A = 16, h = 1.
6. **Sparse hypothesis banks** under noise falsely identify a wrong hypothesis in 45–100 % of tasks when the truth is missing.
7. **The factored posterior is not exact for permutations under noise** (max |Δ| up to 0.97; MAP outside the family in up to 5 % of tasks at n ≥ 9).
8. **Factored planning under evidence coupling** loses up to 0.61 (chain m = 8) and mis-estimates value up to −2.4 (dense m = 8).
9. **The Lagrangian bound** is valid but never economically beneficial where an exact reference exists.
10. **The constructive enumeration reference** timed out at m = 2 (120 s).
11. **The C0 penalty of 38× (AE-04R)** is not a stable constant: it measured 11× at m = 2 and 18,600× at m = 4.
12. **Infrastructure failures (preserved):** supervisor stdout-pipe deadlock, repaired by writing results to a file (two of my own child PIDs
    killed). A cold-DP charge was double-attributed in an early inventory version (fixed before the principal run). Host headroom collapsed
    during attempt 2 (most E–I cells refused). Caps were reduced twice, and all attempts are retained (`raw/*_attempt*_headroom_stopped.json`).
    Verifier v4 missed the dropped-timeout mutant (receipt preserved) and was repaired once.
13. **AE-04R Library registration** is still unresolved (three planned runs, zero artifacts). Per the brief, ES-00 did not touch it.
