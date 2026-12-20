# Independent verifier retry log - GF-04 V03

The first independent Python verifier attempt completed the audit checks but failed while serializing its JSON receipt. The receipt-writing path referenced the live-intersection count as intersections, but the audit helper had not returned that value. The resulting exception was NameError: intersections.

No receipt from that attempt was accepted as evidence. The helper was corrected to return the recomputed intersection count, then the complete independent audit was rerun. The rerun wrote GF04-INDEPENDENT-PARITY-RECEIPT-V01.json and passed: 12 source records, 28 population fixtures, 56 exact top-k query sets, 168 block certificates, 135,274,496 coordinate interval checks, 151,424 live compatible intersections, zero SIMD mismatches, and zero invalid or mismatched evidence deliveries.

This is a verifier serialization defect and repaired retry, not a failed mathematical parity result. This note is the retrospective record of the failed attempt; the corrected rerun is the accepted V03 verifier receipt.
