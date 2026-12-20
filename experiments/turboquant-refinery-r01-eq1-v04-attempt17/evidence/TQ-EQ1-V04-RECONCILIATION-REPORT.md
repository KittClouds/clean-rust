# TurboQuant Refinery R01 EQ1 V04 Reconciliation Report

**Run:** 	q-r01-eq1-v04-clean-reconciliation  
**Outcome:** $(System.Management.Automation.OrderedHashtable.status)  
**Evidence class:** developmental, proposed; scientific promotion=false; production/integration authority=none.

## Custody and execution

- Freeze A: vidence/freeze-a-v04.json ($(System.Management.Automation.OrderedHashtable.frozen_parents.freeze_a_manifest_sha256)).
- Freeze B: vidence/freeze-b-v04.json ($(System.Management.Automation.OrderedHashtable.frozen_parents.freeze_b_manifest_sha256)).
- Frozen-source/output inventory: $(System.Management.Automation.OrderedHashtable.source_reconciliation.status) across 3105 bound inputs.
- Correctness: $(System.Management.Automation.OrderedHashtable.correctness.status); expected 336/48/6, observed 336/48/6, counts match: True, failures: 0.
- Complete domains: timing 684/684; allocation 84/84; lifecycle 24/24; phase records 20/20; process-memory observations 8/8.
- Release command receipts: 15 passed, 0 failed.

## Economic measurements

- Timing cells: 50; median of cell-median direct/baseline ratios: 0.9292225 ($(System.Management.Automation.OrderedHashtable.median_cell_latency_change_percent)% median cell latency change); 10 cells slower and 40 faster.
- Aggregate measured time: baseline 32.800849s; direct 30.82461s; aggregate change -6.025%.
- Allocation cells: 14; median requested-allocation reduction 48.8626%; median peak-live-increment reduction 48.6688%; requested allocation fell in 14 cells.
- Retained output allocation changed: False.
- Process memory: Coarse sampled observations only; no general RSS or private-bytes reduction claim.

## Integrity limits

The V04 results are independently measured and reconciled under their own frozen inputs. They are not pooled with V03. V03 remains complete historical evidence with a non-promotable disposition. The V04 release tests do not retest the inherited intermittent debug allocation-test stack-overflow behavior: V04 uses the frozen release test commands; inherited intermittent V03 debug allocation stack-overflow behavior was not retested here.

See vidence/execution-finalizer-v04.json for per-domain identities, pair parity, cell-level measurements, binary bindings, and file hashes. This report does not authorize EQ1B, product integration, deployment, or production use.