"""Label-to-candidate preparation; never called as a model input provider."""
from __future__ import annotations
import hashlib, itertools, json
from typing import Any

ENTITY_TYPES = ["person", "organization", "place", "object", "animal", "event", "unknown"]
MENTION_KINDS = ["proper_name", "nominal", "alias", "pronoun", "unresolved"]
PREDICATES = ["inside", "beside", "carry", "meet", "protect", "colleague_of", "communicate", "handover", "send", "sign", "operational", "place_in"]
ROLES = ["agent", "entity", "location", "participant", "participant_a", "participant_b", "patient", "recipient", "theme"]
RECORD_KINDS = ["relationship", "event", "state_claim"]
DIRECTIONALITIES = ["directed", "symmetric", "reciprocal", "not_applicable", "unknown"]
POLARITIES = ["affirmed", "negated", "unknown"]
MODALITIES = ["asserted", "possible", "hypothetical", "uncertain"]
TEMPORAL_STATES = ["current", "past", "future", "superseded", "unknown"]
TEMPORAL_SCOPES = [None, "earlier", "later"]
SOURCE_KINDS = ["narrator", "reported", "quoted", "unknown"]

def sha(text: str) -> str: return hashlib.sha256(text.encode("utf-8")).hexdigest()

def byte_maps(text: str):
    char_to_byte=[0]
    for ch in text: char_to_byte.append(char_to_byte[-1]+len(ch.encode("utf-8")))
    return char_to_byte, {v:i for i,v in enumerate(char_to_byte)}

def find_token_span(text: str, offsets: list[list[int] | tuple[int,int]], span: dict, char_to_byte: list[int], byte_to_char: dict, *, evidence: bool):
    start_b,end_b=span["start_byte"],span["end_byte"]
    if start_b not in byte_to_char or end_b not in byte_to_char: return None
    start_c,end_c=byte_to_char[start_b],byte_to_char[end_b]
    for i,(a,b) in enumerate(offsets):
        if b<=a or a>start_c or b<=start_c: continue
        for j in range(i,len(offsets)):
            c,d=offsets[j]
            if d<=c or c>end_c or d<end_c: continue
            if a>start_c or d<end_c: continue
            if not (text[a:start_c].isspace() or a==start_c): continue
            if not (text[end_c:d].isspace() or d==end_c): continue
            if text[start_c:end_c]!=span["text"]: continue
            if evidence and start_c-a not in (0,1): continue
            if not evidence and start_c-a not in (0,1): continue
            return {"start":i,"end":j+1,"trim_left":start_c-a,"start_byte":start_b,"end_byte":end_b}
    return None

def valid_token_spans(offsets: list[list[int] | tuple[int,int]], max_width: int):
    valid=[i for i,(a,b) in enumerate(offsets) if b>a]
    result=[]
    for pos,i in enumerate(valid):
        for j in valid[pos:pos+max_width]:
            if j-i+1>max_width: break
            result.append((i,j+1))
    return result

def stable_rank(seed: int, task: str, text_hash: str, signature: Any) -> bytes:
    raw=json.dumps([seed,task,text_hash,signature],sort_keys=True,separators=(",",":"),ensure_ascii=False).encode()
    return hashlib.sha256(raw).digest()

def build_targets(text: str, ann: dict, offsets: list[list[int] | tuple[int,int]], *, max_mention_width=32, max_evidence_width=48) -> dict:
    char_to_byte,byte_to_char=byte_maps(text)
    mention_spans={}
    for idx,m in enumerate(ann["mentions"]):
        hit=find_token_span(text,offsets,m["span"],char_to_byte,byte_to_char,evidence=False)
        if hit is None or hit["end"]-hit["start"]>max_mention_width:
            raise ValueError(f"unaligned/overwide mention {ann['document_id']} {m['span']}")
        key=(hit["start"],hit["end"])
        if key in mention_spans: raise ValueError(f"two mention labels share same token span {ann['document_id']} {key}")
        mention_spans[key]={"mention_index":idx,"mention":m,"hit":hit}
    evidence_spans={}
    for r_idx,r in enumerate(ann["semantic_records"]):
        for alt_idx,alt in enumerate(r["evidence_alternatives"]):
            for s_idx,s in enumerate(alt):
                hit=find_token_span(text,offsets,s,char_to_byte,byte_to_char,evidence=True)
                if hit is None or hit["end"]-hit["start"]>max_evidence_width:
                    raise ValueError(f"unaligned/overwide evidence {ann['document_id']} {s}")
                key=(hit["start"],hit["end"],hit["trim_left"])
                evidence_spans.setdefault(key,[]).append({"record_index":r_idx,"span":s,"alt_index":alt_idx,"span_index":s_idx})
    # Gold nodes are entities plus explicit unresolved mentions. This is used only
    # by the training target builder and the gold-upstream diagnostic.
    nodes={}
    unresolved_candidates={u["mention_id"]:set(u["candidate_cluster_ids"]) for u in ann["unresolved_references"]}
    for cluster in ann["entity_clusters"]:
        ms=[i for i,m in enumerate(ann["mentions"]) if m["entity_cluster_id"]==cluster["entity_cluster_id"]]
        if not ms: raise ValueError(f"cluster has no mentions: {ann['document_id']} {cluster}")
        first=min(mention_spans[next(k for k,v in mention_spans.items() if v["mention_index"]==i)]["hit"]["start"] for i in ms)
        nodes[f"c:{cluster['entity_cluster_id']}"]={"kind":"cluster","cluster_id":cluster["entity_cluster_id"],"mention_indices":ms,"first":first,"entity_type":cluster["entity_type"]}
    for i,m in enumerate(ann["mentions"]):
        if m["identity_status"]=="unresolved":
            hit=next(v["hit"] for v in mention_spans.values() if v["mention_index"]==i)
            node_id=f"u:{hit['start_byte']}:{hit['end_byte']}"
            nodes[node_id]={"kind":"unresolved","mention_indices":[i],"first":hit["start"],"entity_type":m["entity_type"]}
    node_order=sorted(nodes,key=lambda n:(nodes[n]["first"],n))
    positive_records={}
    unmapped=[]
    for r_idx,r in enumerate(ann["semantic_records"]):
        participant_nodes=[]; role_by_node={}
        ev_spans=[s for alt in r["evidence_alternatives"] for s in alt]
        for p_idx,p in enumerate(r["participants"]):
            if p["entity_cluster_id"] is not None:
                node=f"c:{p['entity_cluster_id']}"
            else:
                matches=[]
                for i,m in enumerate(ann["mentions"]):
                    if m["identity_status"]!="unresolved": continue
                    ms=m["span"]
                    same_candidates=unresolved_candidates.get(m["mention_id"],set())==set(p["candidate_cluster_ids"])
                    if same_candidates and any(ms["start_byte"]<s["end_byte"] and ms["end_byte"]>s["start_byte"] for s in ev_spans):
                        matches.append(i)
                # The participant slot is anchored to the unresolved nominal
                # argument; a later anaphoric mention of the same unresolved
                # referent remains separately scored in the mention/coreference tasks.
                nominals=[i for i in matches if ann["mentions"][i]["mention_kind"]=="unresolved"]
                if nominals: matches=nominals
                if len(matches)>1:
                    matches.sort(key=lambda i:(-(ann["mentions"][i]["span"]["end_byte"]-ann["mentions"][i]["span"]["start_byte"]),ann["mentions"][i]["span"]["start_byte"]))
                    matches=matches[:1]
                if len(matches)!=1:
                    unmapped.append({"record_id":r["record_id"],"participant_index":p_idx,"matching_mentions":matches})
                    continue
                m=ann["mentions"][matches[0]]
                node=f"u:{m['span']['start_byte']}:{m['span']['end_byte']}"
            participant_nodes.append(node); role_by_node[node]=p["role"]
        if len(participant_nodes)!=len(r["participants"]) or len(set(participant_nodes))!=len(participant_nodes):
            unmapped.append({"record_id":r["record_id"],"participant_nodes":participant_nodes})
            continue
        key=tuple(sorted(participant_nodes,key=lambda n:(nodes[n]["first"],n)))
        positive_records.setdefault(key,[]).append({"record_index":r_idx,"record":r,"role_by_node":role_by_node})
    if unmapped: raise ValueError(f"unmapped participant(s) {ann['document_id']}: {unmapped}")
    return {"mentions":mention_spans,"evidence":evidence_spans,"nodes":nodes,"node_order":node_order,
            "positive_records":positive_records,"all_mention_candidates":valid_token_spans(offsets,max_mention_width),
            "all_evidence_candidates":valid_token_spans(offsets,max_evidence_width),"char_to_byte":char_to_byte}

def sample_candidates(candidates: list[Any], positives: set[Any], count: int, seed: int, task: str, text_hash: str):
    neg=[c for c in candidates if c not in positives]
    neg.sort(key=lambda c:stable_rank(seed,task,text_hash,c))
    return sorted(positives | set(neg[:count]))

def tuple_candidates(node_order: list[str], max_arity=4):
    return [tuple(c) for n in range(1,min(max_arity,len(node_order))+1) for c in itertools.combinations(node_order,n)]
