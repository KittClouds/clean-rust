from core import *
import shutil

def main():
 replay=read(OUT/'REPLAY.json');assert replay['status']=='PASS'
 results={p.parent.name:read(p) for p in sorted((OUT/'runs').glob('*/RESULT.json'))};matrix={}
 names={'AT_grounding':'AT:positive','possession_grounding':'HOLDS:positive','containment_grounding':'CONTAINS:positive','positive_preconditions':None,'negative_preconditions':'BLOCKED:negative','epistemic_unknown':None,'candidate_legality':None}
 for name,factor in names.items():
  values={}
  for run,r in results.items():
   m=r['DEV'];item=m['factors'].get(factor) if factor else {k:v for k,v in m['factors'].items() if k.endswith(':positive')} if name=='positive_preconditions' else m['candidate_status']
   if name=='epistemic_unknown':item={'precision':m['candidate_status']['precision'][2],'recall':m['candidate_status']['recall'][2],'support':m['candidate_status']['support'][2],'false_certainty':m['sets']['false_certainty_rate']}
   values[run]={'metrics':item,'exact_root':m['sets']['exact_full_menu_rate'],'exact_same_type':m['sets']['exact_same_type_status_set_rate'],
    'counterfactual_changed_both_correct':m['counterfactual']['changed_both_correct_rate'],'UNKNOWN_recall':m['candidate_status']['recall'][2]}
  matrix[name]=values
 matrix['entity_role_binding']={'disposition':'OBSERVABLE_SCHEMA_BOUND_VERIFIED_NOT_SEPARATELY_LEARNED','meaning':'Role/entity identity comes from public arguments. Neural clause status tests candidate-to-fact relation, not text-to-entity extraction.'}
 matrix['permission_policy']={'disposition':'DETERMINISTIC_PUBLIC_INPUT','meaning':'Observable permissions combine with neural status for authority. No neural permission-learning claim.'}
 matrix['abstention_authority']={'disposition':'STATUS_DERIVED','meaning':'UNRESOLVED predicts abstention; resolved legal allowed is LEGAL_ONLY_NOT_DECISION_AUTHORITY, never competent by default.'}
 write(OUT/'CAPABILITY-ACQUISITION-MATRIX.json',matrix)
 summary=[]
 for name,r in results.items():
  m=r['DEV'];summary.append({'identity':name,'exact_full_root':m['sets']['exact_full_menu_rate'],'exact_same_type':m['sets']['exact_same_type_status_set_rate'],
   'clause_macro_F1':m['primitive_clauses']['macro_F1_present_classes'],'UNKNOWN_recall':m['candidate_status']['recall'][2],
   'false_certainty':m['sets']['false_certainty_rate'],'parameters':r['architecture']['parameters'],'seconds':r['cost']['total_seconds']})
 best=max(summary,key=lambda r:r['exact_full_root']);disposition='STRUCTURED_GROUNDING_ACQUIRED_WITH_RESIDUALS'
 write(OUT/'FINAL-RESULT.json',{'disposition':disposition,'summary':summary,'descriptive_best':best['identity'],'no_checkpoint_promotion_from_DEV':True,
  'authority':'Goal relevance/competence not trained; legal WAIT explicitly insufficient','scope':'Frozen LFM symbol encoding plus exact identity coordinates and typed observations; neither legacy raw-local parity nor text-only backbone interpretation','protected_evaluation_opened':False})
 lines=['# Lexi expanded-bank acquisition','',f'**{disposition}**','',
  '| Construction | Exact full root | Exact same-type set | Clause macro-F1 | UNKNOWN recall | False certainty |','|---|---:|---:|---:|---:|---:|']
 for r in summary:lines.append(f"| {r['identity']} | {r['exact_full_root']:.2%} | {r['exact_same_type']:.2%} | {r['clause_macro_F1']:.4f} | {r['UNKNOWN_recall']:.2%} | {r['false_certainty']:.2%} |")
 lines+=['', 'Full TRAIN 42,000 roots and DEV 6,900 roots, two renderings/root. Both siblings remain family-grouped. Typed inputs collapse paired renderings to the same validated tensor view; renderer consistency is an interface property, not learned text invariance.',
  '', 'The four-form ladder tests query-only linear/tiny, pooled facts, and one-layer two-head 128d candidate/clause-to-fact attention. All use frozen LFM final+mean symbol encodings with explicit identity coordinates. No whole-world LFM extraction or backbone adaptation. Interpretation belongs to this structured interface composition.',
  '', 'Public type/action schema supplies clause queries, roles and applicability. Hidden canonical state never enters features or loss. Train targets are only observable SATISFIED/VIOLATED/UNKNOWN. Deterministic signed-clause algebra composes candidate legality; WAIT is the empty conjunction.',
  '', 'TRAIN-only class balance, root/factor-normalized loss, fixed final epoch; no DEV threshold tuning. Mixed, staged and rehearsal schedules are separate identities. Results are descriptive, not causal attribution to schedule alone: staged schedules have fewer root updates. All learning curves and costs are recorded.',
  '', 'Facts, clauses, full status partitions, root FP/FN, exact candidate vectors, Jaccard, UNKNOWN/false certainty, counterfactual changed/unchanged query and candidate behavior, stage slices and family bootstrap intervals are in per-run RESULT.json. Exact root metrics are primary; candidate BA is not promoted into operational precision.',
  '', 'Permission and public argument binding are deterministic supplied interfaces, not separate learned capabilities. Goal relevance and decision competence remain untrained; authority exports only legality-resolution/permission/abstention, never goal-competent authorization. Naive legal-WAIT competence precision is separately recorded from truth, not a learned endpoint.',
  '', 'Historical v3-core not mixed into training. Expanded bank and frozen LFM hashes verified unchanged. Protected evaluation unopened. Five unit tests plus public-only full-query replay, hidden-twin feature replay, all frozen prediction/metric fresh-process replay.']
 diagnostic=read(OUT/'runs/G-rehearsal-continued/TRAIN-DIAGNOSTIC.json')
 lines+=['','## Optimization repair and remaining limits','',
  f"The initial rehearsal run reached 15.49% exact DEV roots and remained underfit on TRAIN. A separately versioned continuation retained the same one-layer architecture, used 24 additional full-population epochs at learning rate 0.0003, and fixed the terminal checkpoint prospectively. Full TRAIN exact roots are {diagnostic['exact_full_root_rate']:.2%}. This is a training-budget repair, not evidence isolating the effect of rehearsal.",
  '', 'UNKNOWN recall is high but precision remains 66.78%; false abstention remains a residual. Rare BLOCKED violation/UNKNOWN and CONNECTED UNKNOWN strata have small support, so aggregate acquisition does not establish reliability for every clause/class. Per-factor confusion and supports remain authoritative.',
  '', 'Role binding, clause compilation and closed-world completeness are supplied by the typed public schema. Their provision is not a learned text extraction result. Counterfactual comparisons use matched public query signatures and common candidate IDs; they do not establish accuracy on unmatched interventions. Positive and negative predicate families receive separate loss units; this is not an assertion that all supervision sources are independent.',
  '', 'The runtime envelope emits MODEL_ESTIMATE coordinates and explicitly withholds decision-competence authorization. Runtime smoke checks are recorded separately. Replay depends on the pinned workspace bank machinery and Python/PyTorch environment; this package is not claimed to be a standalone portable runtime.']
 (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
 src=OUT/'source';src.mkdir()
 for p in HERE.glob('*.py'):shutil.copyfile(p,src/p.name)
 files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*') if p.is_file() and p.suffix!='.log' and p.name!='RELEASE-SEAL.json'}
 write(OUT/'RELEASE-SEAL.json',{'status':'SEALED_AND_FRESH_PROCESS_REPLAYED','disposition':disposition,'files':files,'files_sha256':digest(files),'bank_identity':read(OUT/'ABI.json')['bank_release_identity'],'replay_sha256':sha(OUT/'REPLAY.json'),'protected_evaluation_opened':False})
 print(json.dumps({'disposition':disposition,'best':best,'seal':str(OUT/'RELEASE-SEAL.json')}))

if __name__=='__main__':main()
