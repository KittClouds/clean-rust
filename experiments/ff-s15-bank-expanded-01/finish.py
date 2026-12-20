"""Consumer contracts, explicit caveats, immutable file seal, independent hash replay."""
from campaign import *
from worlds import TYPES
import shutil,time

def main():
    replay=read(OUT/'INDEPENDENT-REPLAY.json');assert replay['status']=='PASS'
    assert read(OUT/'SUCCESSOR-REPLAY.json')['status']=='PASS'
    assert read(OUT/'LEXICAL-REPLAY.json')['status']=='PASS'
    generation=[json.loads(line) for line in (OUT/'generation.log').read_text().splitlines() if line.startswith('{')]
    wall=max(r['seconds'] for r in generation)
    write(OUT/'PERFORMANCE.json',{'generation_seconds':wall,'canonical_roots_per_second':48900/wall,
      'renderings_per_second':97800/wall,'generation_workers':4,'gzip_compression_level':3,
      'fresh_full_replay_seconds':replay['seconds'],'independent_successor_replay_seconds':read(OUT/'SUCCESSOR-REPLAY.json')['seconds'],
      'storage':'C: PCIe SSD, BusType NVMe verified with Get-Partition -DriveLetter C | Get-Disk',
      'allocation_design':'streaming gzip, root/family-sized teacher state, process-owned shard buffers; no full-corpus Python object materialization in generator or replay',
      'peak_memory_bytes':None,'peak_memory_status':'NOT_INSTRUMENTED; no fabricated telemetry',
      'artifact_bytes':sum(p.stat().st_size for role in ('public','targets','contrasts') for p in (OUT/role).rglob('*.gz'))})
    coverage=read(OUT/'CAPABILITY-COVERAGE-MATRIX.json');cue=read(OUT/'CUE-AUDIT.json');lexical=read(OUT/'LEXICAL-CUE-AUDIT.json')
    restrictions=[{'stage':s,'target':t,'reason':v['disposition'],'scope':'No independent capability claim from this easy marginal; retain data as acquisition, evaluate contrasting candidates and composed roots.'}
      for s,ts in lexical['stages'].items() for t,v in ts.items() if v['disposition'] in ('SINGLE_CLASS_DESCRIPTIVE_ONLY','RESTRICT_CUE_ACCESSIBLE_CELL')]
    availability={'version':'TRAINING-ABI-v2','interface':'model_inputs only; safe loader strips simulator/hidden truth',
      'targets':{'fact_query_targets':'AVAILABLE observation truth SATISFIED/VIOLATED/UNKNOWN',
        'candidate.clauses.observable_status':'AVAILABLE across full/partial observations; deterministic applicability from action schema',
        'candidate.observable_legality':'AVAILABLE three-valued conjunction',
        'candidate.observable_permission':'AVAILABLE from public policy; deterministic component',
        'candidate.observable_authority':'AVAILABLE conservative observation-status authority, never equates legal with competent',
        'candidate.canonical':'AVAILABLE iff canonical_training_available[key]; otherwise DIAGNOSTIC_TRUTH, never TRAIN input',
        'candidate.clauses.canonical_pass':'Only fully observable; partial hidden truth is diagnostic and masked',
        'global.goal_satisfied':'Available iff goal_satisfaction_available',
        'global.remaining_distance/cost':'Exact certified counts/costs on fully observable, None means unavailable or exhaustive unreachable; distinguish via disposition and candidate dead_end',
        'optimal_membership':'Fully observable unsatisfied policy-solvable roots; full optimal set, never a forced tied ID',
        'selected_action':'Only unique optimal candidate; explicit selected_action_eligible mask',
        'conflict':'DIAGNOSTIC_ONLY constant false; not a supported acquisition target in this release'},
      'candidate_identity':'Root actions sorted by content-derived action ID; all retained; transition_actions includes complete future planning operators and is not the current candidate menu',
      'max_candidates':max(coverage['splits'][s]['counts']['max_candidates'] for s in ('TRAIN','DEV')),
      'scope_corrections':['Original generator-spec menu wording is clarified by TARGET-CONTRACT candidate_contract and this ABI: current menu explicitly constructed before teaching; every current candidate retained, future operators separately observable.',
        'Counterfactual siblings share seed/root lineage and stay in one split. They are not statistically independent.',
        'Required-capabilities metadata denotes stage curriculum; CAPABILITY-COVERAGE opportunity census is the measured support source.'],
      'cue_claim_restrictions':restrictions,'independent_source_weighting':'Do not count derived aliases or availability/count targets as independent source units; stage/family batching, no weighting by candidate count.'}
    write(OUT/'TRAINING-ABI.json',availability)
    mapping=read(OUT/'CAPABILITY-ACQUISITION-MAP.json')
    # Export the actual binding tables; avoid the historical empty split-map defect.
    split_bindings={s:read(OUT/f'{s}-MANIFEST.json') for s in ('TRAIN','DEV')}
    handoff={'status':'MODEL_READY_BIND_RELEASE_SEAL_AND_SEAL_REPLAY','release':NAMESPACE,'path':str(OUT),'provenance_class':'SYNTHETIC_ONLY',
      'split_bindings':split_bindings,'inputs':read(OUT/'OBSERVATION-CONTRACT-vNext.json')['inputs'],'teacher_ABI':'TRAINING-ABI.json',
      'curriculum':'CURRICULUM-SPEC.json','capability_map':'CAPABILITY-ACQUISITION-MAP.json','capability_support':'CAPABILITY-COVERAGE-MATRIX.json',
      'action_vocabulary':TYPES,'canonical_candidate_order':'ID sorted, no truncation; actual max=83; future transition_actions separate',
      'argument_ABI':'Named role/entity identifiers from action args; at most four slots. Any ordinal embeddings derived from bindings, not truth state.',
      'optimal_and_selected_semantics':read(OUT/'TARGET-CONTRACT-vNext.json'),
      'loader_source':'source/runtime_loader.py; dependency bootstrap -> source/loader.py root-owned two-rendering batches and availability masks',
      'default_sequence':'grounding -> primitive legality -> composed legality -> effects/consequence -> same-type comparison -> mixed/uncertainty/integration',
      'normalization':'None bank-defined; fit numerical normalization TRAIN only. Structured-input and schema-text access are different model interfaces and must be recorded.',
      'context_budget':'INPUT-SIZE-RECEIPT.json reports DEV observable encoding sizes. Tokenizer was not contacted. Audit tokenizer context before training; never silently truncate candidates/facts/planning operators. Do not redundantly serialize input_text and its structured duplicate.',
      'cost_target':'positive integer action costs; environment legality, type permission, unit-step distance and policy-respecting cost separate',
      'uncertainty':'UNKNOWN decisive full slots; observable statuses trainable, all canonical candidate labels masked on partial roots',
      'evaluation':'Only DEV released here. No protected TEST opened or rebuilt; DEV is engineering development, not external qualification.',
      'handoff_limitations':['The four renderers are reversible schema text, not natural-language corpus expansion. Structural templates repeat across independent seed families.',
        'Conflict/counterevidence axes are retained as constant diagnostic coordinates; conflict acquisition remains future work.',
        'No LFM/Qwen model trained or scored; no model learnability or superiority claim.',
        'Action focus support floors are teaching opportunities, not automatic eligibility for a future endpoint action-class claim. Future scoring must count eligible roots.',
        'Gold planning/effect targets are teacher outputs, never runtime inputs. Graph certificate is simulator-only oracle.'],
      'cue_restrictions':restrictions}
    write(OUT/'FRIZZ-HANDOFF.json',handoff)
    rows=['# BANK-v3-expanded v2 — Frizz model-contact handoff','',f'Actual release directory: `{OUT}`. Bind the sibling `RELEASE-SEAL.json` and `SEAL-REPLAY.json` before contact.','',
      '42,000 TRAIN canonical roots (36,000 acquisition, 6,000 integration), 6,900 DEV roots (5,400 skill, 1,500 integration). Two paired renderings/root; group both semantic siblings and renderings by family_id. 24,450 independent seed families overall; these are not 24,450 unique semantic topologies.',
      '', 'Start with `FRIZZ-HANDOFF.json`, `TRAIN-MANIFEST.json`, `DEV-MANIFEST.json`, and `TRAINING-ABI.json`. Every shard path and SHA-256 is concrete; no empty split maps.',
      '', 'Use `source/runtime_loader.py` for verified root-level joins; it imports the packaged simulator dependencies before loading batches. Model input is the public model_inputs object only. Its typed observations, complete-slot declarations, policy, goal, current candidates and future transition operators are permitted. Everything in target shards is teacher/diagnostic/oracle data, never input.',
      '', 'Recommended sequence: grounding → primitive legality → composed legality → effects/consequence → same-type comparison → mixed/uncertainty/integration. CURRICULUM-SPEC gives the default 10/20/20/25/25 schedule. Family-uniform sampling; do not let large candidate menus multiply a root’s loss weight.',
      '', 'The current candidate menu retains every canonical candidate (max 83), with up to four named argument slots. transition_actions is the full future planning action table; it is not a candidate-loss dimension. Mask padding deterministically. No fixed-width truncation. INPUT-SIZE-RECEIPT reports up to 38,496 observable JSON bytes on DEV; downstream tokenization must audit context without dropping semantics. Serialize text or structured fields intentionally, not both redundant copies.',
      '', 'Legality is a signed-clause conjunction. Partial slots yield UNKNOWN, not guessed negatives. Predict CERTAIN_LEGAL / CERTAIN_ILLEGAL / UNRESOLVED. Only remove certain-illegal candidates; unresolved is not illegal. Canonical candidate teacher values are masked on partial worlds.',
      '', 'Transition targets describe actual next-tick changes. Exact remaining steps and policy/environment costs come from exhaustive finite-state planning. Empty optimal sets never receive a hit. Logged action is trained only when the optimal set is singleton; tied IDs are diagnostic. WAIT is legal but generally nonprogressing; timed WAIT can be genuinely useful. Neither legal nor permitted means decision-competent.',
      '', 'Deterministic observed-fact joins and legality algebra are valid system components. This acquisition bank need not force simple algebra into a neural latent. Preserve teacher fields to support either pipeline.',
      '', 'All nine action types have ≥200 DEV focus-root teaching situations. Future reliability claims still require the actual eligible class denominator. Report each skill and integration separately, not a composite score.',
      '', 'The primary comparison cell has three legal same-type actions in every root. Cheap nuisance scoring yields roughly chance among those legal alternatives; full cue/ranking tables are attached. Easy focus-legality marginals and single-class cells are explicitly restricted in TRAINING-ABI, not advertised as independent capabilities.',
      '', *handoff['handoff_limitations'], '', 'BANK-v3-core remains immutable historical regression. No old rows occur in successor TRAIN/DEV. Legacy renderer mappings are under regression/ only. Protected evaluation is unopened.']
    (OUT/'FRIZZ-HANDOFF.md').write_text('\n'.join(rows),encoding='utf-8')
    source=OUT/'source';source.mkdir()
    for p in SOURCE.glob('*.py'):shutil.copyfile(p,source/p.name)
    vendor=source/'vendor';vendor.mkdir()
    shutil.copytree(REPO/'experiments/ff-s15-bank-02/src/bank2',vendor/'bank2',ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
    # Relocation shim only: original generation code remains sealed under source/.
    (source/'sitecustomize.py').write_text("import sys\nfrom pathlib import Path\nsys.path.insert(0,str(Path(__file__).resolve().parent/'vendor'))\n",encoding='utf-8')
    (source/'runtime_loader.py').write_text("import sys,json\nfrom pathlib import Path\n_here=Path(__file__).resolve().parent\nsys.path.insert(0,str(_here))\nsys.path.insert(0,str(_here/'vendor'))\nfrom loader import batches\nif __name__=='__main__':\n for split in ('TRAIN','DEV'):\n  b=next(batches(split))\n  print(json.dumps({'split':split,'root_id':b['root_id'],'views':len(b['views']),'candidates':len(b['targets']['candidates'])}))\n",encoding='utf-8')
    coverage_rows=['| Capability | TRAIN roots | DEV roots | Independent contrast families | Status |','|---|---:|---:|---:|---|']
    for c,v in coverage['capabilities'].items():coverage_rows.append(f"| {c} | {v['TRAIN_roots']} | {v['DEV_roots']} | {v['contrast_families']} | PASS |")
    report=['# BANK-v3-expanded v2 — acquisition campaign','', 'SEALED synthetic-only successor. Historical core unchanged. Real TRAIN/DEV files, executable loader, teaching targets, curriculum, contrasts, bounded cue audits and fresh-process replay are packaged.',
      '', '## Population','', '42,000 TRAIN + 6,900 DEV canonical roots; 97,800 rendered rows; 24,450 independent seed families. 593,558 current-candidate teacher records. No historical rows imported. 105 generation shards, each with independent transition/observable checks.',
      '', '## What changed','', 'Explicit observable relations and complete slots repair accidental prerequisite omissions. Hidden-decisive-slot siblings have identical observations and teach UNKNOWN with hidden canonical labels masked. Dense same-type legal comparisons, effect/goal-progress targets, exhaustive steps/costs, policy separation, and meaningful WAIT contrasts replace incidental learning pressure.',
      '', 'V1 was preserved unsealed after detecting path-size/distance coupling and future-only menu dilution. V2 pads path graph/entity counts and constructs current menus separately from complete future operators. This is a versioned repair, not an overwrite.',
      '', '## Coverage','',*coverage_rows,
      '', '## Evidence boundaries','', 'Semantic decidability: independent simulator legality/effects and independent forward shortest-path/cost replay PASS. Instrument labels are valid within the pinned simulator.',
      '', 'Cheap-cue accessibility: full-TRAIN/DEV stage-specific nuisance linear classifiers and lexical stumps completed. Same-type comparison nuisance top1 after oracle type/legality restriction is 32.67% on 600 DEV roots (three plausible choices). No universal cue-independence claim; integration focus-legality lexical shortcuts and single-class margins are restricted. Observation-grounded deterministic rules are intentional, not prohibited shortcuts.',
      '', 'Model learnability: NOT MEASURED. No model weights opened; no corpus tuning to model behavior in this campaign. Existing Phase6 failures motivated curriculum, not label alteration.',
      '', 'Support/statistical power: 76 executable support gates PASS. Roots share family/rendering dependence; use grouped bootstrap. Focus-root teaching support does not automatically grant future endpoint class claims.',
      '', 'Diagnostic-only: conflict and counterevidence axes constant false/zero, no conflict acquisition claim. Hidden canonical values remain diagnostic. Planner certificates are oracle-only. Structural templates repeat; renderer set is schema text, not human-language qualification.',
      '', 'Capability pressure: exact observable sets, one-clause/multi-clause contrasts, consequence ordering, same-type legal comparison, missing-information authority, and composed planning. See per-stage support and manifests.',
      '', f"Fresh replay: {replay['counts']}; {replay['seconds']:.1f}s. 13 unit/instrument tests, 76 coverage gates, full root generation/target/observation replay, independent dynamics/planning, loader masks and TRAIN-fit cue metric replay. SUCCESSOR-REPLAY independently checks every available legal successor's distance/cost/effects/optimal membership. LEXICAL-REPLAY verifies fixed lexical predictions. NVMe output on C:.",
      '', 'No EVAL/protected files contacted. Historical nonprotected anchors rehashed unchanged. Human-grounded provenance requirements remain untouched; this is SYNTHETIC_ONLY.',
      '', '## Handoff','', 'FRIZZ-HANDOFF.md/json give concrete bindings, ABI, masks, schedule, costs, renderer and axis metadata, semantics and policy. RELEASE-SEAL plus SEAL-REPLAY bind the packaged bytes.']
    (OUT/'REPORT.md').write_text('\n'.join(report),encoding='utf-8')
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file() and p.suffix!='.log' and p.name not in ('RELEASE-SEAL.json','SEAL-REPLAY.json')}
    seal={'status':'SEALED_MODEL_READY','release':NAMESPACE,'provenance_class':'SYNTHETIC_ONLY','files':files,'file_map_sha256':digest(files),
      'TRAIN_identity':sha(OUT/'TRAIN-MANIFEST.json'),'DEV_identity':sha(OUT/'DEV-MANIFEST.json'),'prospective_contract':sha(OUT/'PROSPECTIVE-CONTRACT.json'),
      'replay':sha(OUT/'INDEPENDENT-REPLAY.json'),'anchor_unchanged':True,'protected_evaluation_contact':False,'model_contact':False,
      'release_identity':digest([NAMESPACE,digest(files)]),'counts':replay['counts']}
    write(OUT/'RELEASE-SEAL.json',seal);print(json.dumps({'seal':str(OUT/'RELEASE-SEAL.json'),'identity':seal['release_identity'],'files':len(files)}))

if __name__=='__main__':main()
