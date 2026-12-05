"""Prospective tokenizer-only selection, input validation and complete freeze."""
import ast,shutil,subprocess,sys
from collections import defaultdict
from common import *
from selection import select
from population import generate,audit
from catalog import build,regression_rows

def novelty(probes,catalog):
    counts=defaultdict(lambda:dict(occurrences=0,historical=0,novel=0))
    for p in probes:
        k=' / '.join([p['domain'],p['stratum'],p['goal_view'],p['query_role']]);v=counts[k]
        v['occurrences']+=1;known=catalog[p['feature_id']]['historical'];v['historical']+=known;v['novel']+=not known
    return dict(counts)

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists();verify_parent()
    for file in HERE.glob('*.py'):ast.parse(file.read_text())
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    tok=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True);selection=select(tok)
    public,truth,families,graphs=generate(selection);aud=audit(public,truth,families,graphs,selection)
    regs,expected=regression_rows();cat,groups,public,regs,sample=build(tok,public,regs)
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copyfile(file,OUT/'source'/file.name)
    for name,value in [('PROBE-PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('GRAPHS.jsonl',graphs),
        ('REGRESSION-PUBLIC.jsonl',regs),('REGRESSION-EXPECTED.jsonl',expected),('EVAL-CATALOG.jsonl',cat),('EVAL-SOURCE-BATCHES.jsonl',groups)]:jsonl(OUT/name,value)
    for name in ('MOVING-head.pt','SELECTOR-SCALER.npz','STATISTICS-DEPENDENCY-RECEIPT.json'):shutil.copyfile(UB51/name,OUT/name)
    write(OUT/'GOAL-SELECTION.json',selection);write(OUT/'INPUT-AUDIT.json',aud);write(OUT/'NOVELTY-AUDIT.json',novelty(public,cat))
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',stdout=test.stdout,stderr=test.stderr))
    write(OUT/'MODEL-FREEZE.json',dict(artifacts={name:sha(OUT/name) for name in ('MOVING-head.pt','SELECTOR-SCALER.npz')},
        head='FF48MOVING',parameters=98434,backbone_revision=REVISION,training_updates=0,no_new_policy=True,UB40_remains_canonical=True))
    write(OUT/'REPLAY-SAMPLE.json',dict(known_R_group_ids=sample,new_R_group_ids=[g['group_id'] for g in groups if g['provenance']=='NEW_R'],
        rule='All novel source batches and up to32known complete source batches,input-only hash selected,each encoded twice'))
    plan=dict(identity='FF-UB-52',status='FROZEN_BEFORE_NEURAL_CONTACT',parent=UB51_MANIFEST,
        question='Does changing the question Goal field reverse the inspected incoming-goal contrast,or does the inversion persist when Current and Goal are distinct?',
        primary='C17_N1 reversed-active incoming witness:delta(Goal=OTHER1) versusdelta(Goal=NEUTRAL_MATCHED). Both queries keep the premise fixed;positive invalidincoming delta becoming strictly negative is a bounded Goal-field interaction.',
        secondary='Both directions,all3grammars,Goal=ANCHOR,Goal=PUBLIC_GOAL,Goal=EXTERNAL1,matched-neutral andchanged-neutral;non-goalneighbor16andfixed7anchorcontrols;60freshfamilyblockswithtwofocaledgekinds',
        role_labels='Local premise applicability only:queriedentity equals parsed directedchild. Goal field never changes local label. Current=Goal is intentionally a score-only query,not an operational world-state or a newSTOP rule.',
        selection_rule=selection['rule'],neutral_identifiers=[selection['matched_neutral'],selection['changed_neutral']],
        population=aud,fresh_strata='30families use distinct A/B/N aliases from2..39,30use42..79. Neutral identifiers excluded. Family seeds and ordered triples fixed before contact;no score-dependent eligibility. Novelty measured per exact text;fresh graphs do not imply fresh local packets.',
        score_rule='Only frozen scalar logits. delta=FP64 difference of twoFP32 logits at identical premise/Goal,queryANCHOR minusqueryOTHER. Correct sign is positive forOUT,negative forIN,exact zero reported as an indeterminate error. No newaction policy or modifiedthreshold.',
        goal_effect='Prespecified contrasts:each neutral/external/public/anchor Goal minusGoalOTHER. Preserve both question scores,rawSTOPmargins,tokenlength/offsetstrata,andraw/standardizedQ/Efeaturemovement.',
        arithmetic='Canonical R only:known exact FF51encoder source grouping/position/padding;new packets fixedinputhash4rowbatches;FP32TF32off;original1536Dfeatures,TRAINscaler;head64rowswithtargetrow0andremainingstandardizedrowszero.',
        preservation='All630inspectedFF51finiteprobes plusactual/alternatefailinggoaltrap scores (632occurrences) must match exactly. Original model/head/scaler hashes unchanged. No fullmenuorrolloutefficacy is claimed.',
        statistics=dict(primary='Deterministic inspected witness score contrast,not a newgeneralization sample',
            secondary='Fresh joint correctness across12contrasts perGoal perfamily;separate30-familystratum exactbinomialintervals;pairedaccuracychange with5000stratifiedwhole-family bootstrap resamples',
            seed=stable([NAMESPACE,'bootstrap']),repeats='Allgoals,grammars,directions,edgekindsandqueriesclusteredwithin60families'),
        dispositions=['WITNESS_GOAL_FIELD_INTERACTION_SUPPORTED','WITNESS_INVERSION_PERSISTS_WITH_SEPARATE_GOAL'],
        attribution='Goal-field intervention also changes identifier token identities. Matched control holds tokenizer counts/offsets for witness only;not a unique neural mechanism or general proof that role collision causes failures.',
        custody='Commit all logits/features before separateoracle scoring. Fresh-process regenerateallinputs/catalogs;reencodeeveryregisteredwitness twice;reproduceallheadscores,featurecacheidentities,contrasts,statistics;independentfinalhashvalidation. Preserve failures/versioncorrections.',
        forbidden='No training,LoRA,calibration,thresholdsearch,alternativeGoalrangeafterEVAL,raw/Qarbitrationrule,trapexclusionbyname,policyreplacement,protectedholdoutcontact',
        training_updates=0,backbone_updates=0,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-52',
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),fitting=False,selection='Tokenizer-only neutralGoals andinput-onlyfreshfamilyseeds',
        thresholding=False,diagnostic='Inspectedwitness separatelymarked',protected_evaluation='CLOSED'))
    print('FF52_FROZEN',selection['matched_neutral'],selection['changed_neutral'],aud,'features',len(cat),'novel',sum(not r['historical'] for r in cat),flush=True)

if __name__=='__main__':main()
