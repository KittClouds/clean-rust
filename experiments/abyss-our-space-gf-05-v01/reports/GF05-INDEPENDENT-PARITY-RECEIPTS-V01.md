# GF-05 Independent Parity Receipts v01

Run: gf05-native-fresh-v01-a005  
Overall: PASS_ZERO_MISMATCHES  
Qualification: HOLD

- All 25 V03 fixture hashes verified.
- Graph: 288 mutations, 7,962,624 reachability pair decisions, 7,962,624 distance pair decisions, 2,304 witnesses independently checked; zero mismatches. Oracle: distinct Python BFS and heap Dijkstra.
- Ranking: 144 updated rankings independently checked; zero mismatches. Oracle: NumPy int64 dot plus independent Python identity tie ordering. Contract: exact signed integer dot, descending score, ascending canonical ID.
- Storage: all 18 page/layout cells independently checked; zero content-hash mismatches. Vec COW, tree COW and full copy final hashes match in each cell.
- Branch/dependency: six cases, including configuration/dependency invalidation, evidence rebind, witness replacement and revoked permission.
- Publication: three verified committed generations; one stale expected-head conflict refused; pinned reader and restore verified. Fault scope is process exit only.

Unavailable measurements: physical I/O, cache-cold execution and peak private memory. Receipt: ../results/gf05-native-fresh-v01-a005/GF05-INDEPENDENT-PARITY-RECEIPTS-V01.json.
