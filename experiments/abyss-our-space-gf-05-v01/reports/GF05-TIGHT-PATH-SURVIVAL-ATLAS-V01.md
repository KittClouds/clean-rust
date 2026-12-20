# GF-05 Tight-Path Survival Atlas v01

For nonnegative weighted graphs, deletion and increase are not inverse insertion operations. The implementation identifies old-distance tight edges under the new graph, then tests source-rooted reachability in the tight subgraph. Rows without a surviving tight path are reconstructed with exact Dijkstra. Reachability deletions use complete recomputation.

In the terminal V03 run, 141 deletion/increase steps led to 5,942 exact row repairs; all pair outputs matched the independent Python oracle. The six graph families include zero-weight SCC/disconnected controls and diamond chains with alternate paths.

Witness transition control:

- Before deletion, distance 0→3 was 2 along [0,1,3].
- After deletion, the distance remained 2 but that old witness was invalid.
- Recovery returned [0,2,3], which was independently validated.

This demonstrates distinct survival of distance and witness. The result does not establish witness/evidence validity from value equality. Controls do not claim full fault coverage of all cyclic graph pathologies. See the execution and parity receipts for counts.
