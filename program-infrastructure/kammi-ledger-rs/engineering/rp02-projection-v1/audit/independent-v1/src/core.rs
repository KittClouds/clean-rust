//! Bounded independent probes against public core APIs. No production signer calls.
use crate::fixture::*;
use rp02_projection_synthetic::{model::*, output, *};
use serde_json::{json,Value};

pub fn run(case:&str)->Option<bool>{
    let f=Fixture::new();
    Some(match case {
        "A1"=> {
            let p=f.packet();
            p.entries().iter().all(|(_,b)|clean(b))
                && output::verify(&f.bound().ok()?,&p).is_ok()
        },
        "A2"=>[br#"{"AUDIT_SECRET_ROW_73":1,"AUDIT_SECRET_ROW_73":2}"#.as_slice(),
            br#"{"a":1,"\u0061":2}"#,br#"{"metadata":{"x":1,"x":2}}"#]
            .iter().all(|raw|parse_closed::<Value>(raw,MAX_SOURCE_BYTES)==Err(Refusal::DuplicateKey)),
        "A3"=> input_edits(&f,&[("","unapproved",json!(CANARIES[0])),
            ("/metadata","terms",json!([CANARIES[1]]))]),
        "A4"=> input_edits(&f,&[("","schema",json!(CANARIES[2])),
            ("/metadata","metadata_status",json!(CANARIES[0]))])
            && [b"\xff".as_slice(),br#"{"a":"\ud800"}"#,br#"{"a":1e999}"#]
                .iter().all(|r|parse_closed::<Value>(r,MAX_SOURCE_BYTES).is_err()),
        "A5"=>opaque_noninterference(),
        "C1"=>nullable_keys(&f),
        "C2"=>closed_layouts(&f),
        "C3"=>identity_membership(&f),
        "C4"=>duplicates_order(&f),
        "C5"=>whole_batch(&f),
        "C6"=>integrity_unicode(&f),
        "D1"=> { let a=f.packet(); let b=f.packet(); a==b
            && output::verify(&f.bound().ok()?,&a).is_ok() },
        "D2"=>payload_tamper(&f),
        "D3"=>receipt_tamper(&f),
        "D4"=>signature_tamper(&f),
        "D5"=>envelope_tamper(&f),
        "D6"=>noncanonical_wrong_key(&f),
        "E1"=>byte_limits(),
        "E2"=>count_limits(&f),
        "E3"=>nesting_output_batch(&f),
        "E4"=>whole_batch(&f) && refusal_confinement(&f),
        _=>return None,
    })
}
fn rejects(m:&Manifest)->bool { bind(m).is_err() }
fn edited_input(f:&Fixture,pointer:&str,key:&str,val:Value)->bool {
    let mut v=kammi_jcs::strict_json(&f.raw).expect("audit baseline parse");
    v.pointer_mut(pointer).expect("audit pointer").as_object_mut().expect("audit object")
        .insert(key.into(),val);
    let raw=bytes(&v); let mut m=f.manifest.clone(); m.sources[0].input_id=Some(id(&raw));
    match bind(&m) {
        Ok(b)=>collect(&b,&[SourceInput{source_key:1,bytes:&raw}]).is_err(),Err(_)=>true,
    }
}
fn input_edits(f:&Fixture,edits:&[(&str,&str,Value)])->bool {
    edits.iter().all(|(p,k,v)|edited_input(f,p,k,v.clone()))
}
fn opaque_noninterference()->bool {
    let mut f=Fixture::new(); let a=f.draft().expect("audit draft");
    let mut v=kammi_jcs::strict_json(&f.raw).expect("audit parse");
    v["opaque_body"]=json!("A DIFFERENT FORBIDDEN OPAQUE BODY"); f.replace_raw(bytes(&v));
    let b=f.draft().expect("audit second draft");
    let mut ap=kammi_jcs::strict_json(&a.payload).expect("audit payload");
    let mut bp=kammi_jcs::strict_json(&b.payload).expect("audit payload");
    let mut ar=kammi_jcs::strict_json(&a.receipt).expect("audit receipt");
    let mut br=kammi_jcs::strict_json(&b.receipt).expect("audit receipt");
    for p in ["/bindings/source_field_manifest_id","/bindings/collection_receipt_id"] {
        *ap.pointer_mut(p).expect("audit binding")=Value::Null;
        *bp.pointer_mut(p).expect("audit binding")=Value::Null;
    }
    ar["source_field_manifest_id"]=Value::Null;br["source_field_manifest_id"]=Value::Null;
    ap==bp && ar==br && clean(&b.payload) && clean(&b.receipt)
}
fn nullable_keys(f:&Fixture)->bool {
    let draft=f.draft().expect("audit draft");
    let p=kammi_jcs::strict_json(&draft.payload).expect("audit payload");
    let mut cases=Vec::new();
    for (pointer,fields) in [("/sources/1",vec!["approved_artifact_id","custodian_key"]),
        ("/obligations/0",vec!["source_key"])] {
        for field in fields { let mut v=p.clone();
            v.pointer_mut(pointer).expect("audit pointer").as_object_mut().expect("audit object").remove(field);
            cases.push(parse_closed::<Payload>(&bytes(&v),MAX_OUTPUT_BYTES).is_err());
        }
    }
    for (pointer,field) in [("/sources/1","input_id"),("/sources/1","approved_artifact_id"),
        ("/sources/1/expected_metadata","custodian_key"),("/obligations/0","source_key")] {
        let mut v=value(&f.manifest);v.pointer_mut(pointer).expect("audit pointer")
            .as_object_mut().expect("audit object").remove(field);
        cases.push(parse_closed::<Manifest>(&bytes(&v),MAX_MANIFEST_BYTES).is_err());
    }
    cases.into_iter().all(|v|v)
}
fn closed_layouts(f:&Fixture)->bool {
    let baseline=value(&f.manifest);
    let variants=[("","schema",json!("UNKNOWN")),("/sources/0","adapter",json!("UNKNOWN")),
        ("/sources/0","pointers",json!(["/opaque_body"])),("","unknown",json!(1)),
        ("/sources/0/expected_metadata","coverage_status",json!("UNKNOWN"))];
    variants.into_iter().all(|(p,k,v)| {
        let mut m=baseline.clone();m.pointer_mut(p).expect("audit pointer")
            .as_object_mut().expect("audit object").insert(k.into(),v);
        let raw=bytes(&m);bind_manifest(&raw,id(&raw)).is_err()
    })
}
fn identity_membership(f:&Fixture)->bool {
    let mut result=true;
    for i in 0..f.manifest.release_ids.len(){let mut m=f.manifest.clone();m.release_ids.remove(i);result&=rejects(&m);}
    let mut m=f.manifest.clone();m.sources[0].approved_artifact_id=Some(id(b"UNAPPROVED"));result&=rejects(&m);
    let mut m=f.manifest.clone();m.sources[0].expected_metadata.custodian_key=Some(999);result&=rejects(&m);
    let mut m=f.manifest.clone();m.sources[0].expected_metadata.relationships[0].source_key=2;result&=rejects(&m);
    let mut m=f.manifest.clone();m.sources[0].expected_metadata.relationships[0].relationship=RelationshipKind::RegisteredSealParent;result&=rejects(&m);
    let mut m=f.manifest.clone();m.sources[0].expected_metadata.relationships[0].to_ref.identity=id(b"UNAPPROVED");result&=rejects(&m);
    result
}
fn duplicates_order(f:&Fixture)->bool {
    let mut result=true;
    let mut m=f.manifest.clone();m.sources[1].source_key=1;result&=rejects(&m);
    let mut m=f.manifest.clone();m.required_source_keys.reverse();result&=rejects(&m);
    let mut m=f.manifest.clone();m.obligations.push(m.obligations[0].clone());result&=rejects(&m);
    let mut m=f.manifest.clone();m.approved_evidence.push(m.approved_evidence[0].clone());result&=rejects(&m);
    let mut m=f.manifest.clone();m.sources[0].expected_metadata.evidence_refs.push(m.sources[0].expected_metadata.evidence_refs[0].clone());result&=rejects(&m);
    let mut m=f.manifest.clone();m.release_ids.reverse();result&=rejects(&m);
    result
}
fn whole_batch(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");
    let mut changed=f.raw.clone();changed.push(b' ');
    let mut m=f.manifest.clone();m.sources.pop();
    let mut n=f.manifest.clone();n.obligations.clear();
    collect(&b,&[]).is_err() && collect(&b,&[SourceInput{source_key:2,bytes:&f.raw}]).is_err()
        && collect(&b,&[SourceInput{source_key:1,bytes:&f.raw},SourceInput{source_key:1,bytes:&f.raw}]).is_err()
        && collect(&b,&[SourceInput{source_key:1,bytes:&changed}]).is_err() && rejects(&m) && rejects(&n)
}
fn integrity_unicode(f:&Fixture)->bool {
    let raw=bytes(&value(&f.manifest));
    bind_manifest(&raw,id(b"WRONG")).is_err() && [br#"{"n":9007199254740992}"#.as_slice(),
        br#"{"s":"\ud800"}"#,br#"{"s":"\udc00"}"#,b"\xef\xbb\xbf{}",b"{}\0",b"\xff"]
        .iter().all(|r|parse_closed::<Value>(r,MAX_SOURCE_BYTES).is_err())
}
fn payload_tamper(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");let p=f.packet();let mut result=true;
    let mut bad=p.clone();bad.payload[0]^=1;result&=output::verify(&b,&bad).is_err();
    for pointer in ["/semantic_overlap_measured","/capacity_claim_authorized"] {
        let mut bad=p.clone();let mut v=kammi_jcs::strict_json(&bad.payload).expect("audit parse");
        *v.pointer_mut(pointer).expect("audit pointer")=json!(true);bad.payload=bytes(&v);
        result&=output::verify(&b,&bad).is_err();
    }result
}
fn receipt_tamper(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");let p=f.packet();
    [("status",json!("REFUSED")),("refusal_code",json!("SOURCE_UNAVAILABLE")),
        ("collection_grant_id",value(&id(b"WRONG"))), ("payload_artifact_id",json!("FORBIDDEN"))]
        .into_iter().all(|(k,v)|{let mut bad=p.clone();let mut r=kammi_jcs::strict_json(&bad.receipt).expect("audit parse");
            r[k]=v;bad.receipt=bytes(&r);output::verify(&b,&bad).is_err()})
}
fn signature_tamper(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");let mut p=f.packet();p.signature[0]^=1;
    output::verify(&b,&p).is_err() && [vec![],vec![0u8;63],vec![0u8;65]]
        .iter().all(|s|<[u8;64]>::try_from(s.as_slice()).is_err())
}
fn envelope_tamper(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");let p=f.packet();
    ["payload_artifact_id","signature_artifact_id","signature_scheme_manifest_id","collection_receipt_id","signer_key"]
        .into_iter().all(|field|{let mut bad=p.clone();let mut v=kammi_jcs::strict_json(&bad.envelope).expect("audit parse");
            v[field]=if field=="signer_key"{json!(999)}else{value(&id(b"WRONG"))};
            bad.envelope=bytes(&v);output::verify(&b,&bad).is_err()})
}
fn noncanonical_wrong_key(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");let p=f.packet();let mut bad=p.clone();bad.payload.push(b' ');
    let mut seed=[0u8;32];getrandom::getrandom(&mut seed).expect("audit entropy");
    let other=ed25519_dalek::SigningKey::from_bytes(&seed);seed.fill(0);
    let mut m=f.manifest.clone();m.signer_public_key=other.verifying_key().to_bytes();
    let different=bind(&m).expect("audit alternative key binding");
    output::verify(&b,&bad).is_err() && output::verify(&different,&p).is_err()
}
fn byte_limits()->bool {
    [MAX_SOURCE_BYTES,MAX_MANIFEST_BYTES].into_iter().all(|limit| {
        let mut exact=vec![b' ';limit];exact[..2].copy_from_slice(b"{}");
        let a=parse_closed::<Value>(&exact,limit).is_ok();exact.push(b' ');
        a && parse_closed::<Value>(&exact,limit)==Err(Refusal::ResourceLimit)
    })
}
fn count_limits(f:&Fixture)->bool {
    let mut result=true;
    for which in 0..5 {let mut m=f.manifest.clone();match which {
        0=>m.sources.resize(MAX_SOURCES+1,m.sources[0].clone()),
        1=>m.obligations.resize(MAX_OBLIGATIONS+1,m.obligations[0].clone()),
        2=>m.approved_evidence.resize(MAX_EVIDENCE+1,m.approved_evidence[0].clone()),
        3=>{let r=m.sources[0].expected_metadata.relationships[0].clone();m.sources[0].expected_metadata.relationships.resize(MAX_RELATIONSHIPS+1,r);},
        _=>{let r=m.sources[0].expected_metadata.evidence_refs[0].clone();m.sources[0].expected_metadata.evidence_refs.resize(MAX_REFS+1,r);},
    }result&=rejects(&m);}result
}
fn nesting_output_batch(f:&Fixture)->bool {
    let mut raw=vec![b'[';513];raw.extend(std::iter::repeat_n(b']',513));
    let deep=parse_closed::<Value>(&raw,MAX_SOURCE_BYTES)==Err(Refusal::ResourceLimit);
    let out=canonical_bytes(&json!("x".repeat(MAX_OUTPUT_BYTES))).is_err();
    let b=f.bound().expect("audit bound");let oversized=vec![0u8;MAX_BATCH_BYTES+1];
    deep&&out&&collect(&b,&[SourceInput{source_key:1,bytes:&oversized}]).is_err()
}
fn refusal_confinement(f:&Fixture)->bool {
    let b=f.bound().expect("audit bound");
    let codes=[Refusal::SourceUnavailable,Refusal::DuplicateKey,Refusal::ResourceLimit,Refusal::IncompleteBatch];
    codes.into_iter().all(|c| {
        let r=refusal_receipt(&b,c).expect("audit refusal");clean(&r)
            && !kammi_jcs::strict_json(&r).expect("audit parse").as_object().expect("audit object").contains_key("payload_artifact_id")
    })
}
