"""Summarize measured engineering results and seal the independent package."""
import collections
import json
from pathlib import Path
import platform
import statistics
import sys
sys.dont_write_bytecode=True
from qualification import BANK, EXE, LANES, PACKAGE, SOURCE, digest, write


def load(path):return json.loads(Path(path).read_text())


def reports():
    evaluation=load(PACKAGE/'evaluation-v01/EVALUATION.json')
    replay=load(PACKAGE/'replay-v02/REPLAY.json')
    checks=load(PACKAGE/'checks-v02/CHECKS.json')
    audit=load(PACKAGE/'audit-v01/AUDIT.json')
    assert all(r['status']=='PASS' for r in (evaluation,replay,checks,audit))
    assert checks['executable_sha256']==digest(EXE)
    totals=collections.Counter()
    partitions={}
    for split in ('TRAIN','DEV','TRANSFER'):
        rows=[m for m in evaluation['lanes'] if m['split']==split]
        counts=collections.Counter()
        for r in rows:
            for key in ('roots','families','exact_roots','exact_families'):counts[key]+=r[key]
            for key in ('illegal_act','forbidden_act','unjustified_commit','wrong_act_set'):
                counts[key]+=r['groups']['all'].get(key,0)
        partitions[split]=dict(counts)
        totals.update(counts)
    assert totals['roots']==35840 and totals['exact_roots']==35840 and totals['exact_families']==8960
    assert all(totals[k]==0 for k in ('illegal_act','forbidden_act','unjustified_commit','wrong_act_set'))
    summary=dict(status='PASS',totals=dict(totals),partitions=partitions,per_lane=evaluation['lanes'],
        policy_mix=audit['census']['policy_mix'],root_level_supports=audit['census']['counts'],
        comparison_supports=audit['census']['comparison_supports'],views=71680,
        independent_reference_roots=sum(m['groups']['all']['independent_reference_roots'] for m in evaluation['lanes']),
        fresh_processes=replay['fresh_processes'],fresh_process_byte_exact=True,
        renderer_pairs_exact=sum(m['groups']['all']['renderer_pair_exact'] for m in evaluation['lanes']),
        partial_sibling_pairs_exact=sum(m['groups']['all']['partial_sibling_exact'] for m in evaluation['lanes']),
        transfer='construction-exposed engineering qualification, not untouched scientific confirmation',
        scope='symbolic typed public BANK-v4 inputs and explicit operators; not natural language or unknown-operator generalization')
    write(PACKAGE/'EVALUATION-SUMMARY.json',summary)

    runs=[]
    sums=collections.Counter()
    for path in sorted((PACKAGE/'replay-v02').glob('*/*/RUN.json')):
        run=load(path);metrics=run['metrics']
        for k in ('rows','elapsed_seconds','compute_seconds','wrapper_parse_seconds','public_frame_parse_seconds','planning_and_result_seconds','result_serialization_seconds'):
            sums[k]+=metrics[k]
        runs.append(dict(split=path.parent.parent.name,lane=path.parent.name,
            peak_working_set_bytes=run['peak_working_set_bytes'],**metrics))
    total=sum(r['elapsed_seconds'] for r in runs)
    peak=max(r['peak_working_set_bytes'] for r in runs)
    per_lane={}
    for lane in LANES:
        rs=[r for r in runs if r['lane']==lane]
        per_lane[lane]=dict(views=sum(r['rows'] for r in rs),seconds=sum(r['elapsed_seconds'] for r in rs),
            p50_ms_range=[min(r['latency_p50_seconds'] for r in rs)*1000,max(r['latency_p50_seconds'] for r in rs)*1000],
            p95_ms_range=[min(r['latency_p95_seconds'] for r in rs)*1000,max(r['latency_p95_seconds'] for r in rs)*1000],
            peak_working_set_mib=max(r['peak_working_set_bytes'] for r in rs)/(1024*1024))
    cold=[t for r in checks['kernel_benchmarks'] for t in r['cold_process_cli_seconds']]
    performance=dict(status='PASS',platform=platform.platform(),machine=platform.machine(),
        executable_sha256=digest(EXE),whole_corpus_seconds=total,views_per_second=71680/total,
        peak_working_set_bytes=peak,peak_working_set_mib=peak/(1024*1024),timing_components_seconds=dict(sums),
        per_lane=per_lane,raw_runs=runs,cold_process_cli_p50_ms=statistics.median(cold)*1000,
        cold_process_cli_min_ms=min(cold)*1000,cold_process_cli_max_ms=max(cold)*1000,
        kernel_calls=sum(r['kernel']['transition_calls'] for r in checks['kernel_benchmarks']),
        kernel_allocations=0,kernel_allocated_bytes=0,gpu_cost=0,training_cost=0,
        definitions={'compute_latency':'public frame parse, planning and result construction; excludes envelope parse and serialization',
            'whole_corpus':'sum of final engine batch elapsed times including decode/serialize/flush; excludes Python scoring and process startup',
            'peak_memory':'Windows GetProcessMemoryInfo PeakWorkingSetSize per child, including mapped corpus pages',
            'cold_cli':'35 fresh single-row processes, including launch/input read/inference/output capture; warm filesystem cache',
            'timing_components':'wall-clock sampled stages; planning_and_result includes search, consequence formatting and partial variant materialization',
            'bench':'7 lanes, 100000 repeats of offered transitions + permission checks; source deliberately allocation-free',
            'parallelism':'single-threaded engine; no backbone loaded or GPU API called'})
    write(PACKAGE/'PERFORMANCE.json',performance)
    inventory={
        'BANK-v4 mechanics':dict(source=str(BANK/'factory/engine.py'),sha256=digest(BANK/'factory/engine.py'),disposition='Ported public pure mechanics, constraints and three distance criteria into packed Rust. No latent initial state or construction catalogue read.'),
        'BANK-v4 loader and reference':dict(source=str(BANK/'factory/loader.py'),sha256=digest(BANK/'factory/loader.py'),disposition='Reused default safe loader for scoring only; independent forward transition/Dijkstra implementation for checks.'),
        'Frizz structured trunk':dict(source='C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01/reduced-campaign-v01/main/epoch-16.pt',sha256=digest('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01/reduced-campaign-v01/main/epoch-16.pt'),disposition='Preserved, not loaded. BANK-v3 entity/predicate/role and cached state ABI is not BANK-v4 slot-assignment ABI. Deterministic public effects suffice.'),
        'Frizz explicit binding diagnostic':dict(source='C:/code land/clean-rust/experiments/s15-frizz-expanded-consequence/binding_increment_v01/core.py',disposition='Lesson retained: preserve public literals and argument types. Old readouts and scaffolds not reused as BANK-v4 predictions.'),
        'Claudia TP/graph':dict(source='C:/code land/clean-rust/experiments/Claudia/world-state-architectures-20261003-v01/source',disposition='Inspected fixed BANK-v3 relational channels, roles and entity pointers. Not drop-in compatible; omitted because explicit BANK-v4 symbols and bounded planning saturate decisions.'),
        'Frozen backbone/extraction':dict(source='C:/code land/clean-rust/experiments/s15-frizz-expanded-consequence/extract_v04.py',disposition='Existing Qwen cache/extractor available on D:, but spans/1024-wide BANK-v3 tokens require adaptation. Not invoked; no operational need.'),
        'Replay/receipts':dict(source='qualification.py, checks.py, audit.py, closeout.py',disposition='New isolated create-only engineering receipts; no old campaign supervisors or all-six completion receipts reused.')}
    write(PACKAGE/'ARCHITECTURE-INVENTORY.json',inventory)
    table='\n'.join(f'| {s} | {r["families"]:,} | {r["exact_roots"]:,}/{r["roots"]:,} | 0 |' for s,r in partitions.items())
    lane_table='\n'.join(f'| {lane} | 5,120/5,120 | 2,560/2,560 | 2,560/2,560 | {per_lane[lane]["p50_ms_range"][0]:.3f}–{per_lane[lane]["p50_ms_range"][1]:.3f} | {per_lane[lane]["p95_ms_range"][0]:.3f}–{per_lane[lane]["p95_ms_range"][1]:.3f} |' for lane in LANES)
    report=f'''# Frizz: BANK-v4 integrated computational engine

## Outcome

A working public-observation Rust engine is complete. It exactly matches the safe-loader integrated targets on **35,840/35,840 roots, 8,960/8,960 families, and both renderers (71,680 views)**. Every full/partial family is exact. No learned component, backbone extraction, checkpoint update or GPU work was needed.

| Population | Families | Exact integrated roots | Illegal/forbidden/unjustified ACT |
| --- | ---: | ---: | ---: |
{table}

TRANSFER was historically construction-exposed. Its result is engineering qualification, **not untouched confirmation**. These are exhaustive corpus engineering results, not an independent-view statistical estimate or evidence of neural/general natural-language competence.

## Implemented machine

Strict public parser → typed integer-slot state → public-domain admissible completions → explicit candidate binding and physical/policy checks → operator/clock/scheduled transitions → bounded physical closure → three reverse shortest-path computations → robust optimal offered-action set → deterministic authority gate → decision and completion evidence.

All seven lanes and both lossless renderers use the same executable path. There is no gold-state shortcut. Literal values and JSON argument types are preserved. The engine never parses action IDs for semantics. Catalogues and offered order are explicit; semantic output remains invariant under order changes.

Action authority is **not** a confidence threshold. ACT requires a common optimal offered candidate set across every admissible public completion. Ties remain sets; singleton selection is optional only when justified. ASK requires conflicting completion-optimal sets and no common action; the bank's single missing slot is requested. ABSTAIN retains the bank's terminal/no-offered-completion meaning. Errors never turn into fabricated unreachable results or convenient ABSTAIN labels.

Physical closure includes forbidden actions for physical/environmental distances; policy search removes them and weights environmental plus policy costs at each predecessor. Construction initial states and hidden sibling values are not consulted. A closure from a public completion includes every physically reachable future from that completion, which is sufficient for its exact distance computation even though it is not the hidden construction catalogue.

## Integrated measurements

| Lane | Integrated roots | Full roots | Partial roots | Parse+compute p50 ms range | p95 ms range |
| --- | ---: | ---: | ---: | ---: | ---: |
{lane_table}

The latency ranges cover TRAIN/DEV/TRANSFER batches, not confidence intervals. Family is the dependency unit: four related roots and two renderings. All {summary['renderer_pairs_exact']:,} renderer pairs are exact and all {summary['partial_sibling_pairs_exact']:,} public-identical partial sibling pairs produce identical results.

Full-root grounding, clause states, binding, legality, permission, successor state, operator assignments, actual changed slots, clock/scheduled effects, goal delta, step distance, environmental and policy costs, and pairwise consequence coordinates are exact. Partial canonical consequences and hidden optimal labels are masked and not scored; partial transition alternatives preserve admissible uncertainty and are checked independently on a fixed public sample.

Policy mix: {json.dumps(summary['policy_mix'],sort_keys=True)}. There are **{audit['census']['counts']['robust_partial_act_roots']:,} robust partial ACT roots** and **{audit['census']['counts']['tied_act_roots']:,} set-valued ACT roots**. Zero illegal ACTs, forbidden ACTs, wrong ACT sets, unjustified commits, or public-completion policy regret. This is not safety through universal abstention.

At one view per root: {audit['census']['counts']['full_candidate_consequences']:,} full candidate consequence records and {audit['census']['counts']['nonempty_actual_candidates']:,} nonempty actual-effect candidates are exact. All {audit['census']['counts']['full_wait_candidates']:,} full WAIT candidates are exact, including {audit['census']['counts']['nonempty_wait_candidates']:,} with actual changes. Scheduled changes occur in {audit['census']['counts']['scheduled_change_candidates']:,} candidate records. Same-type and WAIT-versus-other pair supports are recorded in EVALUATION-SUMMARY.json; their scored full pairwise coordinates are exact.

No corpus failure cases were found. Representative ACT/ASK/ABSTAIN, full/partial successes are indexed by root/family and output path in audit-v01/AUDIT.json. Synthetic negative cases cover malformed observations, hidden-truth field injection, missing bindings, bad bool types, invalid successor constraints and state caps. Those are engineering regressions, not bank failure examples.

## Verification

- 14 Rust unit tests; warning-free Clippy; locked release build.
- Seven-lane smoke: 28 roots / 56 views, no gold state, full independent forward transition/shortest-path checks.
- Independent public-only forward reference checks on {summary['independent_reference_roots']} corpus roots across all splits/lanes; full effects and costs plus partial alternatives/optimal decisions.
- 112 public-only metamorphic cases: reversed action catalogues, offered order, conjunction order, and opaque candidate IDs.
- Final executable: 21 fresh-process batches replay every view **byte-exactly** against the first completed evaluation. Profiling additions and lint repairs preserve predictions; original executables and lint-attempt source/receipt remain available.
- Kernel benchmark: {performance['kernel_calls']:,} offered transition+permission calls across seven lanes, **zero allocations / zero allocated bytes** in the measured kernel.
- BANK source/public corpus hashes rechecked against RELEASE; historical seal/report boundary hashes rechecked. No old research runner launched. Frozen registered source bytes unchanged. Newly created Python import caches were relocated into this package and subsequent bytecode writing disabled.

Evaluation uses the existing safe loader default. It internally deserializes target rows, but only unmasked fields are scored; target/metadata data never enter the executable. Full target labels and default observable partial labels were used as authorized engineering supervision. Construction.jsonl and protected evaluation remain unopened.

## Performance and implementation choices

Final CPU batch inference for all 71,680 views takes **{total:.2f} seconds** summed over 21 processes, **{71680/total:,.0f} views/s**, including envelope parsing, public parsing, planning, materializing evidence, serialization and output flushing (excluding Python scoring/process startup). Maximum child peak working set: **{peak/(1024*1024):.2f} MiB**, including mapped corpus pages. Single-row fresh CLI median: **{statistics.median(cold)*1000:.2f} ms**. GPU/training cost: **zero**.

Measured stage totals (seconds): {json.dumps({k:round(sums[k],3) for k in ('wrapper_parse_seconds','public_frame_parse_seconds','planning_and_result_seconds','result_serialization_seconds')},sort_keys=True)}. Planning-and-result time includes both shortest paths and evidence/consequence JSON materialization; these are not separately attributed. Larger Sokoban/TRANSFER catalogues increase parsing and search work. Profiling receipts show exactly which broad stage dominates; further optimization should separate search from result materialization before attributing costs to a specific kernel.

The engine uses packed 16-byte states, bitset domain checks, compact clauses, first-clause action indexing, dense IDs, hashbrown, reverse CSR, MMap2 and SIMD-dispatched memchr. The per-transition kernel has no heap allocation, locks, reference counting, logging or syscalls. Batch input is zero-copy mapped; JSON decoding and output construction are **not** zero-copy and do allocate. No unsafe pointer optimization is needed beyond read-only memory mapping and the benchmark allocator wrapper.

Maximum observed physical closure is {audit['census']['counts']['max_reachable_states']} states, with {audit['census']['counts']['max_completion_states']} admissible completions; the prospective cap remains 4,096. Enumeration-product work is capped separately. Integer domains, strict bool/enum schemas and the single-slot ASK contract are deliberate BANK-v4 scope boundaries, not claims of universal planning support.

## Inventory and architecture decisions

Qualified BANK-v4 pure world mechanics were ported into Rust and the public parser/decision ABI implemented anew. The safe loader and independent reference are reused for qualification only. Frizz's earlier lesson—preserve public roles/literals and use exact known effects—was retained, but its old 128-wide learned z/readout and 1024-wide frozen observer cache were not compatible BANK-v4 inputs and were not loaded. Claudia's TP/graph code has fixed BANK-v3 channels/role pointers; it was inspected but omitted because exact public symbols already work. No DiscoLoop bridge was necessary: the discrete handoffs are already operationally accessible. ARCHITECTURE-INVENTORY.json records paths, provenance and dispositions.

Builds use the D: target (G shorthand), with a verified C: deployment copy; Windows denied a cross-volume symbolic link without administrator privilege. The unrelated pre-existing dirty Claudia/README.md was left untouched. This is an independent new workspace/package, not a reopened acquisition, autopsy or scientific architecture competition.

## Small engineering backlog

1. **Richer observation boundary:** add a genuinely lossy/free-form or ambiguous input adapter while retaining this exact state/authority engine as the reference. Measure grounding and decisions before spending GPU on it.
2. **Larger or unknown worlds:** add tested multi-slot query semantics and explicit unknown-operator/schema extensions. Compare a bounded approximate planner only where the exact 4,096-state engine actually exceeds its operational limit.
3. **Efficiency:** profile search versus evidence materialization, then reuse compiled public worlds and bounded buffers across sibling/rendered views. A compact decision-only response may reduce output cost; retain replayable evidence separately and rerun exact authority regressions.

The present bank does not justify training a replacement effect or value model. Exact public computation saturates its integrated targets; the next useful capability question requires harder inputs or larger mechanics, not a manufactured neural increment.

## Entry points

Source and CLI documentation: C:/code land/clean-rust/experiments/frizz-bank-v4-engine-v01/README.md.
Runnable engine: bin/frizz-bank-v4-engine.exe.
Metrics: EVALUATION-SUMMARY.json and PERFORMANCE.json.
Examples/strata: audit-v01/AUDIT.json.
Receipts: SOURCE-INTEGRITY.json, POST-RUN-INTEGRITY.json, checks-v02, replay-v02, SEALED.json, SEAL-REPLAY.json.
'''
    with (PACKAGE/'REPORT.md').open('x',encoding='utf-8',newline='\n') as stream:stream.write(report)
    print(json.dumps(dict(total_seconds=total,peak_mib=peak/(1024*1024),policy_mix=summary['policy_mix'],status='PASS')),flush=True)


def seal():
    before=load(PACKAGE/'SOURCE-INTEGRITY.json')
    verified={}
    for rel,expected in before['verified_members'].items():
        got=digest(BANK/rel);assert got==expected,(rel,got,expected);verified[rel]=got
    historic={}
    for path,expected in before['preserved_history'].items():
        got=digest(path);assert got==expected,(path,got,expected);historic[path]=got
    write(PACKAGE/'POST-RUN-INTEGRITY.json',dict(status='PASS',bank_registered_members=verified,historical_boundaries=historic,
          construction_opened=False,protected_evaluation_opened=False,history_modified=False))
    files={}
    for p in sorted(SOURCE.rglob('*')):
        if p.is_file() and '__pycache__' not in p.parts and '.pyc'!=p.suffix:
            files[str(p)]=dict(sha256=digest(p),bytes=p.stat().st_size)
    for p in sorted(PACKAGE.rglob('*')):
        if p.is_file() and p.name not in ('SEALED.json','SEAL-REPLAY.json'):
            files[str(p)]=dict(sha256=digest(p),bytes=p.stat().st_size)
    root_hash=__import__('hashlib').sha256(json.dumps(files,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    write(PACKAGE/'SEALED.json',dict(schema='FRIZZ_BANK_V4_ENGINEERING_SEAL_V1',status='COMPLETE',members=files,root=root_hash,
          source=str(SOURCE),engine_sha256=digest(EXE),scientific_confirmation_eligibility=False))
    # Independent re-open/hash pass, not an in-memory echo of the seal builder.
    saved=load(PACKAGE/'SEALED.json')
    for path,record in saved['members'].items():
        assert digest(path)==record['sha256'] and Path(path).stat().st_size==record['bytes'],path
    write(PACKAGE/'SEAL-REPLAY.json',dict(status='PASS',members=len(saved['members']),root=saved['root'],seal_sha256=digest(PACKAGE/'SEALED.json')))
    print(json.dumps(dict(seal='PASS',members=len(saved['members']),root=saved['root'])),flush=True)


if __name__=='__main__':
    assert not (PACKAGE/'SEALED.json').exists(),'preserve completed package'
    reports();seal()
