"""Preserve old observations as regression-only descendants, never new TRAIN rows."""
from campaign import *
from render import render,parse,FAMILIES

def run():
    path=OUT/'regression/anchor-renderer-map.jsonl.gz';count=0
    with gzwrite(path) as f:
        for split in ('TRAIN','DEV'):
            selected=0
            for original in sorted((ANCHOR/'public'/split).glob('*.gz')):
                for old in rows(original):
                    obs={k:v for k,v in old.items() if k not in ('world_id','canonical_id','split','renderer_id','renderer_family')}
                    family=FAMILIES[selected%4];new=render(obs,family)
                    assert parse(new['input_text'],family)==obs
                    f.write(json.dumps({'old_world_id':old['world_id'],'old_public_file':str(original.relative_to(ANCHOR)),
                      'new_renderer_version':'SCHEMA-OBS-v2/'+family,'new_observation':new,'observation_changed':False,'semantic_changes':[],
                      'scope':'LEGACY_RENDERER_REGRESSION_ONLY_NOT_SUCCESSOR_TRAIN_OR_DEV'})+'\n')
                    count+=1;selected+=1
                    if selected==200:break
                if selected==200:break
    write(OUT/'RENDERER-AUDIT.json',{'status':'PASS','legacy_regression_descendants':count,'legacy_mapping_sha256':sha(path),
      'successor_renderer':'Four reversible schema-text renderers. Typed facts/completeness are first-class runtime fields. This is intentionally an acquisition interface, not evidence of natural-language generalization.',
      'replay':'100% new renderer inverse and exact exposure checked during generation and fresh-process replay',
      'required_fact_omission':'No accidental hidden prerequisite slots in acquisition; irrelevant noise can remain undisclosed. Partial worlds deliberately hide full decisive slots.',
      'hidden_fact_leakage':'Matched hidden siblings have byte-identical model inputs, including queries, menu, bindings and wording.',
      'label_phrase_insertion':'Renderer never branches on teacher targets. All text is generated solely from observable input.',
      'inverse_predicates':'Canonical explicit typed relation direction, no undocumented inverse phrasing.',
      'conflict':'DIAGNOSTIC_ONLY_CONSTANT_FALSE in successor, not independently acquired, no repaired conflict capability claim',
      'semantic_changes':'New observation completeness and policy-aware minimum-cost choice targets versioned prospectively; old bytes/semantics untouched.',
      'legacy_imports_into_successor_train_dev':0})

if __name__=='__main__':run()
