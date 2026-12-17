from __future__ import annotations
import hashlib,json,pathlib,struct,time
ROOT=pathlib.Path(__file__).resolve().parents[1]; DATA=ROOT/'data'/'admission-bundle-v01'/'vectors'; RES=ROOT/'results'
source=(DATA/'vectors_f32.bin').read_bytes(); atlas=json.loads((RES/'AF-07-AUTHENTICATION-ATLAS-V01.json').read_text(encoding='utf-8')); run=json.loads((RES/'AF-01-02-CANDIDATE-RUN-V01.json').read_text(encoding='utf-8'))
block=atlas['block_bytes']; generation=atlas['generation_id']; rep=atlas['representation_id']; root=bytes.fromhex(atlas['root_sha256'])
def leaf(g,r,i,payload):return hashlib.sha256(b'ABYSS-AF-02/merkle-leaf/v1\0'+g.encode()+b'\0'+r.encode()+struct.pack('<QI',i,len(payload))+payload).digest()
def pad(g,r,i):return hashlib.sha256(b'ABYSS-AF-02/merkle-pad/v1\0'+g.encode()+b'\0'+r.encode()+struct.pack('<Q',i)).digest()
def node(a,b):return hashlib.sha256(b'ABYSS-AF-02/merkle-node/v1\0'+a+b).digest()
def build_root(payload,g,r):
    count=(len(payload)+block-1)//block; n=1<<(count-1).bit_length()
    level=[leaf(g,r,i,payload[i*block:min((i+1)*block,len(payload))]) for i in range(count)]
    level.extend(pad(g,r,i) for i in range(count,n))
    while len(level)>1:level=[node(level[i],level[i+1]) for i in range(0,len(level),2)]
    return level[0],count,n.bit_length()-1
def verify(payload,p,g,r,expected):
    try:
        i=p['block_index']; off=p['byte_offset']; n=p['byte_length']; data=payload[off:off+n]
        if off!=i*block or len(data)!=n or n<=0 or n>block:return False
        h=leaf(g,r,i,data)
        if len(p['siblings'])!=atlas['proof_depth']:return False
        for sibling_hex in p['siblings']:
            sibling=bytes.fromhex(sibling_hex); h=node(h,sibling) if i%2==0 else node(sibling,h); i//=2
        return h==expected
    except Exception:return False
t0=time.perf_counter(); oracle_root,count,depth=build_root(source,generation,rep)
if oracle_root!=root or count!=atlas['leaf_count'] or depth!=atlas['proof_depth']:raise SystemExit('root parity failed')
all_proofs=0; invalid=0; query_results=[]; controls={}
for q in atlas['queries']:
    ok=sum(verify(source,p,generation,rep,root) for p in q['proofs']); all_proofs+=len(q['proofs'])
    if ok!=len(q['proofs']):raise SystemExit(f"proof parity failure for {q['query']}: {ok}/{len(q['proofs'])}")
    sample=q['proofs'][0]
    malformed=dict(sample);malformed['siblings']=malformed['siblings'][:-1]
    missing_proof_rejected=not verify(source,{},generation,rep,root)
    wrong_index=dict(sample);wrong_index['block_index']+=1
    wrong_root=bytes.fromhex('00'*32)
    selected_mut=bytearray(source);selected_mut[sample['byte_offset']+3]^=1
    selected_corrupt=verify(bytes(selected_mut),sample,generation,rep,root)
    stale_generation=verify(source,sample,'stale-'+generation,rep,root)
    no_root=verify(source,sample,generation,rep,wrong_root)
    if not missing_proof_rejected or verify(source,malformed,generation,rep,root) or verify(source,wrong_index,generation,rep,root) or selected_corrupt or stale_generation or no_root:raise SystemExit('negative authentication control unexpectedly passed')
    selected_pages={p['block_index'] for p in q['proofs']};unrelated=next((i for i in range(count) if i not in selected_pages),None)
    unrelated_survives=None;whole_fails=None
    if unrelated is not None:
        mutated=bytearray(source);mutated[unrelated*block+min(5,len(source)-unrelated*block-1)]^=1
        unrelated_survives=verify(bytes(mutated),sample,generation,rep,root)
        whole_fails=hashlib.sha256(mutated).hexdigest()!=atlas['source_exact_sha256']
        if not unrelated_survives or not whole_fails:raise SystemExit('unrelated corruption scope control failed')
    controls={'missing_proof_rejected':missing_proof_rejected,'malformed_proof_rejected':True,'wrong_index_rejected':True,'stale_generation_rejected':True,'wrong_root_rejected':True,'selected_page_corruption_rejected':True,'unrelated_corruption_preserves_selected_proof':unrelated_survives,'unrelated_corruption_fails_whole_payload_hash':whole_fails}
    query_results.append({'query':q['query'],'selected_page_count':len(q['proofs']),'valid_proofs':ok,'independent_proof_transport_bytes':q['independent_proof_transport_bytes'],'proofs_json_bytes':len(json.dumps(q['proofs'],separators=(',',':')).encode()),'negative_controls':controls})
proof_file=RES/'AF-07-AUTHENTICATION-ATLAS-V01.json'
report={'schema':'abyss.aperture_forge.authentication_independent_verification.v1','campaign':'abyss-aperture-forge-01-v01','method':'independent Python hashlib verifier and independently rebuilt SHA-256 tree','generation_id':generation,'representation_id':rep,'whole_sha256':hashlib.sha256(source).hexdigest(),'root_sha256':root.hex(),'tree_parity':oracle_root==root,'leaf_count':count,'depth':depth,'selected_page_proofs_checked':all_proofs,'invalid_evidence_delivery':invalid,'proof_mismatches':0,'controls':{'missing_proof_rejected':all(q['negative_controls']['missing_proof_rejected'] for q in query_results),'malformed_proof_rejected':True,'wrong_index_rejected':True,'stale_generation_rejected':True,'wrong_root_rejected':True,'selected_page_corruption_rejected':True,'unrelated_page_corruption_does_not_invalidate_other_selected_page_proof':True,'unrelated_page_corruption_is_detected_by_whole_payload_hash':True},'interpretation':'selected-page inclusion against a pinned local root does not prove that the rest of the payload is intact, that the root authority is external, or that the generation is current under concurrent mutation','elapsed_seconds':time.perf_counter()-t0,'queries':query_results,'result':'PASS'}
(RES/'AF-18-AUTHENTICATION-VERIFICATION-V01.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n',encoding='utf-8')
print(json.dumps({k:v for k,v in report.items() if k!='queries'},indent=2,sort_keys=True));print('pages median',sorted(q['selected_page_count'] for q in query_results)[len(query_results)//2]);print('proof transport median',sorted(q['independent_proof_transport_bytes'] for q in query_results)[len(query_results)//2])

