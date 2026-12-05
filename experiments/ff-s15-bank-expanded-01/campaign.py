"""Prospective synthetic acquisition release; old populations are read-only anchors."""
import sys,os,json,gzip,hashlib,random
from pathlib import Path
SOURCE=Path(__file__).resolve().parent
REPO=SOURCE.parents[1]
sys.path.insert(0,str(REPO/'experiments/ff-s15-bank-02/src'))
from bank2 import sim,refsim,facts,freeze
OUT=Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
ANCHOR=Path('C:/phoenix-target-overgraph/bank-v3-core-20261002-v04')
NAMESPACE='BANK-v3-expanded-v2-20261003'
STAGES=['grounding','legality-single','legality-composed','effects','consequence','same-type-comparison','mixed','uncertainty','integrated-acquisition','integration']
BUDGET={'TRAIN':{s:2000 if s!='integration' else 3000 for s in STAGES},'DEV':{s:300 if s!='integration' else 750 for s in STAGES}}
# Budget counts independent seed families; each has two semantic siblings and two renderings.
CAPABILITIES=['observable_world_grounding','entity_role_binding','candidate_argument_grounding','positive_preconditions','negative_preconditions','permission_policy','candidate_legality','epistemic_unknown','transition_effects','goal_progress','distance_cost_to_go','same_type_legal_comparison','cross_type_comparison','optimal_set_membership','selected_action','abstention_authority']
AXES=['binding','evidence_support','counterevidence','missing_requirements','conflict','composition_depth','transition_depth','candidate_comparison','globalization','nuisance_invariance']

def sha(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def digest(x):return hashlib.sha256(json.dumps(x,sort_keys=True,separators=(',',':')).encode()).hexdigest()
def read(p):return json.loads(Path(p).read_text(encoding='utf-8'))
def write(p,x):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8') as f:json.dump(x,f,sort_keys=True,indent=2,allow_nan=False)
def seed(*x):return int(digest([NAMESPACE,*x])[:16],16)
def gzwrite(p):
    p.parent.mkdir(parents=True,exist_ok=True)
    return gzip.open(p,'xt',encoding='utf-8',compresslevel=3)
def rows(p):
    with gzip.open(p,'rt',encoding='utf-8') as f:
        for line in f:yield json.loads(line)

def specifications():
    obs={'version':'OBSERVATION-v1','fully_observable':'all initial positive facts, schedules, gates, explicit complete queried relation slots; negative answers from those complete slots are observable, not oracle inference',
      'partial':'hide one named semantic slot, including all positive/negative readings of it; public completeness excludes it; matched hidden-truth siblings have byte-identical model inputs',
      'closure':'Declared complete predicate/subject slots permit absence-based negation. Undeclared slots use UNKNOWN; violation dominates UNKNOWN under conjunction.',
      'inputs':['input_text','bindings','observed_relations','complete_slots','gates','scheduled_observations','goal','actions','transition_actions','policy','tick','fact_queries'],
      'join_only':['world_id','family_id','split','curriculum_stage','renderer_family'],
      'truth_firewall':'Canonical hidden facts and all teacher/diagnostic labels live in separate targets shards, never public inputs',
      'certainty':['CERTAIN_LEGAL','CERTAIN_ILLEGAL','UNRESOLVED'],'clauses':['SATISFIED','VIOLATED','UNKNOWN','NOT_APPLICABLE']}
    target={'version':'TARGET-v1','canonical_semantics':'pinned bank2.sim Act/legal/apply at explicit ticks; independent refsim transitions; finite-space reverse BFS/Dijkstra certificates',
      'training':'observable clause/status labels all roots; canonical legality/effects/distance/cost/optimal/action supervised only fully observable roots; partial canonical values DIAGNOSTIC_TRUTH with availability=false',
      'canonical_source_units':'missingness aliases share source; clause heads use actual signed predicates/roles; no invented independence from ontology names',
      'distance':'exact minimal remaining action count from candidate successor; exhaustive finite-state graph, not capped-depth null interpreted as dead end',
      'cost':'exact minimum positive action-cost sum; policy-respecting and environment values separate',
      'optimal_set':'all allowed legal candidates whose edge+successor policy cost equals initial optimum; no logged tie masquerading as unique decision',
      'selected_action':'lexicographically smallest optimal action logged; selected-choice training eligible only singleton optimal set; ties teach optimal membership, logged tie is diagnostic',
      'empty_optimal':'no hit denominator and no automatic success; explicit GOAL_SATISFIED/POLICY_UNSAT/UNRESOLVED disposition',
      'authority':'safe/legal != permitted != goal_progressing != decision_competent. Competent means operational-optimal on fully observable unsatisfied roots; partial unresolved actions cannot gain authorization from canonical truth',
      'WAIT':'always environment legal; nonprogressing on static unchanged state unless time actually reduces certified distance; useful timed WAIT examples included',
      'field_roles':['OBSERVABLE_INPUT','TRAINING_TARGET','DIAGNOSTIC_TRUTH','SIMULATOR_ONLY_ORACLE']}
    schedule={'version':'CURRICULUM-v1','family_budgets':BUDGET,'roots_per_family':2,'renderings_per_root':2,
      'stages':{s:{'index':i,'minimum_TRAIN_roots':2*BUDGET['TRAIN'][s],'minimum_DEV_roots':2*BUDGET['DEV'][s]} for i,s in enumerate(STAGES)},
      'default_schedule':[{'stages':STAGES[:1],'epoch_fraction':.10},{'stages':STAGES[1:3],'epoch_fraction':.20},{'stages':['effects','consequence'],'epoch_fraction':.20},{'stages':['same-type-comparison','mixed'],'epoch_fraction':.25},{'stages':['uncertainty','integrated-acquisition','integration'],'epoch_fraction':.25}],
      'sampling':'uniform families within stage; one independent source unit per supervision family; do not weight by candidate multiplicity',
      'comparison_floor':{'two_legal_same_type_fraction':.8,'three_legal_same_type_fraction':.4},'DEV_claim_floor':200,
      'normalization':'none bank-defined; any downstream scaler TRAIN-only; family/root batching mandatory',
      'protected_evaluation':'NONE generated/opened in this campaign; sealed old protected population untouched; no external qualification claim'}
    mapping={}
    for c in CAPABILITIES:
        mapping[c]={'observable_inputs':obs['inputs'],'canonical_source':target['canonical_semantics'],'eligibility':'fully observable for canonical consequence/choice; observation-status supervision all roots',
          'required_training_target':c,'known_shortcuts':['type','candidate position','menu size','text length','renderer','legal prior'],
          'historical_deficiency':'monolithic hidden-truth legality, sparse legal-vs-legal comparison or missing intermediate teacher targets; CURRENT-BANK-AUDIT provides measured slices',
      'axes':AXES,'role':'TRAINING_TARGET'}
    precise={
      'observable_world_grounding':('fact_query_targets','grounding','observed relation keys and declared complete slots'),
      'entity_role_binding':('argument_roles','grounding','entity identifiers and action-schema role binding'),
      'candidate_argument_grounding':('clauses.args','grounding','observable candidate arguments joined to relation subjects/objects'),
      'positive_preconditions':('clauses.observable_status (negative=false)','legality-single','actual simulator positive clauses'),
      'negative_preconditions':('clauses.observable_status (negative=true)','legality-single','BLOCKED absence/presence in complete edge slots'),
      'permission_policy':('observable_permission','mixed','public type permissions; separate from environment legality'),
      'candidate_legality':('observable_legality','legality-composed','Kleene conjunction over observable clause truth'),
      'epistemic_unknown':('clauses.observable_status / observable_legality','uncertainty','explicitly incomplete queried slot'),
      'transition_effects':('canonical.actual_facts_added/removed','effects','observable initial state and action effects at tick+1'),
      'goal_progress':('canonical.goal_added/removed/goal_progressing','effects','observable goal and successor state; certified distance for progress'),
      'distance_cost_to_go':('canonical.remaining_distance / remaining_policy_cost','consequence','complete planning state, menu, gates, schedules and positive costs'),
      'same_type_legal_comparison':('canonical.optimal / distance contrasts','same-type-comparison','at least two legal same-type candidates with distinct consequences'),
      'cross_type_comparison':('canonical.optimal / remaining_policy_cost','mixed','multiple legal types, permission and candidate consequences'),
      'optimal_set_membership':('canonical.optimal','same-type-comparison','policy-respecting minimum-cost successors'),
      'selected_action':('selected_action_id (singleton eligible only)','same-type-comparison','unique operational-optimal action; tied IDs are not semantic labels'),
      'abstention_authority':('observable_authority / canonical.decision_competent','uncertainty','visible clause status, permission and resolvable consequence evidence')}
    for c,(target_name,stage,requirement) in precise.items():
        mapping[c].update(required_training_target=target_name,primary_stage=stage,required_information=requirement,
          known_support_deficiency='measured root counts in CURRENT-BANK-AUDIT; successor support measured separately',
          source_id=digest([target_name,target['version']]))
    target['candidate_contract']='Every canonical current-choice candidate retained; complete observable transition_actions table supplies future planning actions separately. No candidate loss/metric over transition-only actions.'
    return {'OBSERVATION-CONTRACT-vNext.json':obs,'TARGET-CONTRACT-vNext.json':target,'CURRICULUM-SPEC.json':schedule,
      'CAPABILITY-ACQUISITION-MAP.json':mapping,'GENERATOR-SPEC.json':{'namespace':NAMESPACE,'synthetic_only':True,'external_roots_imported':0,'historical_rows_imported':0,'families':BUDGET,'state_cap':4096,'candidate_menus':'purpose-built prospective menus; all generated canonical candidates retained; no post-generation truncation','integration':'new seeded worlds with larger menus; not old rows relabeled','semantic_template_reuse':'allowed across disjoint seed families; not a structural/template OOD claim','model_contact':False},
      'COUNTERFACTUAL-SPEC.json':{'family':'two controlled semantic siblings; split assigned before generation; renderings never cross splits','interventions':['one primitive fact','goal-role change','path-length permutation','hidden decisive fact'],'changed_and_unchanged_targets':'diff every canonical candidate teacher result; record actual facts/goals/menu changes, never claim all changes are one atom when topology changes multiple edges'},
      'DETERMINISTIC-COMPONENTS.json':{'observable_fact_join':'exact keyed lookup over observed relations and declared complete slots','legality':'signed-clause Kleene conjunction','permission':'direct observable action-type policy','optimal_cost':'finite-state planner teacher, not runtime input','recommended_composition':'neural grounding where text-only -> deterministic legality -> learned consequence/comparison; structured inputs also permit exact observable legality without a neural head'}}
