[record=research_run | campaign=lg-c01 | run=c09-00-fossil-audit | attempt=a034 | status=completed | authority=proposed | retention=metadata_only | review=ai_only, no independent human adjudication | produced_by=antigravity_maeris (self-declared)]

Registered 2026-12-15T20:21:05Z. Root: C:/code land/clean-rust. Disposition: exploratory, qualification HOLD, C01-02+/ARIADNE/VELARI HOLD, AMPHORA SEALED.

Summary: C09-00 Fossil Bed Audit PASSED. Inspected substrates/vesper/fossil_bed.py (11481B, sha256 d219d0ba...). Exact perm3 (64,64,140 in 192B) inclusion {0.5013, 0.5100, 0.4453}; mixed_small_large frozen_mixed yields 0.4654 small vs 0.4000 large: proves NON_UNIFORM_SIZE_BIASED inclusion under variable-byte secondary eviction. Fixed-slot ref and SizeStratifiedReservoir isolate size groups; oversize payloads (>quota) cleanly rejected. Tracemalloc shows 41897B serialized budget uses 140040B peak Python heap (3.342x). CPU=5.7344s (0.001593h <= 0.050h). Qualification=HOLD.

Artifacts:
- c09_00_fossil_audit_receipt.json: C:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01\results\commission09\c09_00_fossil_audit_receipt.json | 8457 bytes | sha256 7bcc1d266db66ce53fd2c52873b5f17d67135d5240f91e9724efcbe95eb37143 (client-computed)
- c09_inherited_records.json: C:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01\manifests\commission09\c09_inherited_records.json | 22846 bytes | sha256 337b48d9178c62730ed09d0e67a693a555728d6e62901d8444c6b36278c07612 (client-computed)
- run_c09_00_fossil_audit.py: C:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01\eval\run_c09_00_fossil_audit.py | 14640 bytes | sha256 0db507bdbaef68cddbe9c2610002cc467b9c55de8c0cf72776e7a30bac636672 (client-computed)

Related runs: research-run-lg-c01-c08-track-b2-fossil-bed-a031