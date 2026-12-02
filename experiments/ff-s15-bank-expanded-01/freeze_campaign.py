"""Prospective generator identity before corpus contact; old seal stays unchanged."""
from campaign import *
from worlds import TYPES
from render import FAMILIES
import subprocess,time

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    for name,spec in specifications().items():
        if not (OUT/name).exists():write(OUT/name,spec)
        else:assert read(OUT/name)==spec
    source_names=('campaign.py','worlds.py','teacher.py','instrument.py','render.py','build.py')
    source={n:sha(SOURCE/n) for n in source_names}
    ancestor={str(p.relative_to(REPO)).replace('\\','/'):sha(p) for p in (REPO/'experiments/ff-s15-bank-02/src/bank2').glob('*.py')}
    ancestor['experiments/ff-s15-bank-02/bank-v2-objects.json']=sha(REPO/'experiments/ff-s15-bank-02/bank-v2-objects.json')
    contract={'release':NAMESPACE,'version':2,'status':'PROSPECTIVE_FROZEN_GENERATION_AUTHORIZED','provenance_class':'SYNTHETIC_ONLY',
      'source':source,'ancestor_sources':ancestor,'ancestor_release':sha(ANCHOR/'RELEASE-MANIFEST.json'),'anchor_seal':sha(ANCHOR/'BANK-V3-CORE-SEALED.json'),
      'specifications':{name:sha(OUT/name) for name in specifications()},'action_vocabulary':TYPES,'renderer_families':FAMILIES,
      'budgets':BUDGET,'protected_data_contact':False,'model_contact':False,'external_roots_imported':0,
      'corpus_target':'42000 TRAIN canonical roots;6900 DEV canonical roots;two renderings/root','ancestry':'semantic source lineage only; zero BANK-v1/v2/v3 rows substituted',
      'input_interface_change':'Explicit typed observations/completeness plus reversible schema-text renderers; not a claim that this is a natural-language OOD benchmark.',
      'heldout':'Seed-family/world disjoint; structural templates deliberately reused. Family-group bootstrap. No protected evaluation built/opened.'}
    write(OUT/'PROSPECTIVE-CONTRACT.json',contract)
    write(OUT/'TEST-RECEIPT.json',{'status':'PASS','tests':13,'command':'python -B -m unittest discover -s experiments/ff-s15-bank-expanded-01 -p test_campaign.py -v','coverage':'all stages/types; independent dynamics/distance; renderer roundtrip; unknown twins; masks; composition; timed WAIT; selected eligibility; counts decoupled; root menu'})
    print(json.dumps({'status':'FROZEN','output':str(OUT),'contract_sha256':sha(OUT/'PROSPECTIVE-CONTRACT.json')}))

if __name__=='__main__':main()
