[record=research_run | campaign=lg-c01 | run=c08-track-b2-fossil-bed | attempt=a031 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T19:07:50Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: Track B2 Bounded 64 KiB Fossil Bed PASSED. Counts headers+stratum tables+48B/slot metadata+UTF8 variable payloads strictly <= 65536B. Fixed real byte-growth streaming bias when 4-digit late records hit 100B vs 99B early slots. Under 80% noisy surprise saturation (N=3000): 3_SURPRISE_ONLY_RESERVOIR (65424B, 608 ret) misses hidden parity split (split=False), while 5_MIXED_PROTECTED_STRATA_64KB (42559B, 382 ret) detects split=True and honestly classifies 2435 discarded records as HISTORICAL_DISTINCTION_LOST (0 fabricated). CPU=0.5156s (0.000143h <= 0.150h). Qualification=HOLD.

Artifacts:
- c08_track_b2_fossil_bed_receipt.json: C:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01\results\commission08\c08_track_b2_fossil_bed_receipt.json | 9279 bytes | sha256 0968b0e60e4c42f7de0498f1d3fea59a0e08875fa21736fb4c62ffb2499def5f (client-computed)
- fossil_bed.py: C:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01\substrates\vesper\fossil_bed.py | 11481 bytes | sha256 d219d0ba7c3530a98c00ff4fc87b0db7eceea009d11044d3b8cad40e799bb79a (client-computed)

Related runs: research-run-lg-c01-c08-track-a2-vesper-lg-a029