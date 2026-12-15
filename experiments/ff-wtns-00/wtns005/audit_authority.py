"""Compare the frozen parent and hardened CLI with signed sandbox records."""
import argparse
from copy import deepcopy
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

DOMAIN=b"WTNS governing-envelope v1\0"


def sha(data):
    return sha256(data).hexdigest()


def encode(value):
    return json.dumps(value,separators=(",",":"),ensure_ascii=False).encode()


def openssl(prog,*args):
    return subprocess.check_output([str(prog),*map(str,args)],stderr=subprocess.PIPE)


def issuer(prog,root,name):
    key=root/f"{name}.pem"
    openssl(prog,"genpkey","-algorithm","ED25519","-out",key)
    der=openssl(prog,"pkey","-in",key,"-pubout","-outform","DER")
    if len(der)!=44 or der[:12]!=bytes.fromhex("302a300506032b6570032100"):
        raise ValueError("unexpected test public key")
    return key,der[-32:].hex()


def signed(prog,key,payload,root):
    data=payload if isinstance(payload,bytes) else encode(payload)
    p=root/"payload"
    p.write_bytes(DOMAIN+data)
    sig=openssl(prog,"pkeyutl","-sign","-inkey",key,"-rawin","-in",p)
    return {"payload":data.decode(),"signature":sig.hex()}


def node_digest(item):
    return sha(item["payload"].encode()+b"\0"+item["signature"].encode())


def observed(proc):
    if proc.returncode:
        return ("rejected_input",None)
    state=json.loads(proc.stdout)["governing"]
    return state["outcome"],state["state"]


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("parent","candidate","openssl","output"):
        p.add_argument(name,type=Path)
    args=p.parse_args()
    root=args.output.resolve()
    root.mkdir(exist_ok=False,parents=True)
    pins={}
    for side,raw in (("before","Decision α was recorded.\r\n"),("after","Decision β was recorded.\r\n")):
        path=root/f"{side}.txt"
        bytes_=raw.encode()
        path.write_bytes(bytes_)
        pins[side]={"path":str(path),"source_id":"sandbox-ledger","version_id":side,"sha256":sha(bytes_)}
    pin=pins["after"]
    witness={"source_id":pin["source_id"],"version_id":pin["version_id"],"source_sha256":pin["sha256"],
             "byte_start":0,"byte_end":Path(pin["path"]).stat().st_size,"span_sha256":pin["sha256"]}
    scope={"subject":"Authority fixture","scope":"sandbox","jurisdiction":"development"}
    default_date="2026-11-10"
    def record(identifier,when,action,**extra):
        return {**scope,"id":identifier,"issuer":"board","effective_from":when,"action":action,
                "witnesses":[{"role":"decision","evidence":witness}],**extra}
    def adopt(identifier,when,value,**extra):
        return record(identifier,when,{"kind":"adopt","value":value},**extra)
    def revoke(identifier,when,target,**extra):
        return record(identifier,when,{"kind":"revoke","target":target},**extra)
    with TemporaryDirectory(prefix="wtns005-sandbox-keys-") as tmp:
        scratch=Path(tmp)
        key,public=issuer(args.openssl,scratch,"board")
        minor,minor_pub=issuer(args.openssl,scratch,"delegate")
        mint=lambda body:signed(args.openssl,key,body,scratch)
        base=mint(adopt("old","2026-10-01","V1"))
        next_body=adopt("next","2026-11-02","V2",supersedes=["old"],effective_until="2026-11-30")
        successor=mint(next_body)
        stop=mint(revoke("stop","2026-11-12","next"))
        repeat=mint(revoke("stop-again","2026-11-13","next"))
        revrev=mint(revoke("undo-stop","2026-11-14","stop"))
        concurrent=mint(adopt("other","2026-11-05","V3",effective_until="2026-12-01"))
        future=mint(adopt("other","2026-11-30","V3",effective_until="2026-12-02"))
        malformed=mint({**next_body,"effective_until":"2026-11-02"})
        wrong_scope=mint({**next_body,"scope":"production"})
        missing_witness=mint({**next_body,"witnesses":[{"role":"draft","evidence":witness}]})
        bad_pin=mint({**next_body,"witnesses":[{"role":"decision","evidence":{**witness,"byte_start":1}}]})
        forged=signed(args.openssl,minor,next_body,scratch)
        lower=signed(args.openssl,minor,{**next_body,"issuer":"delegate"},scratch)
        wrong_key=signed(args.openssl,minor,{**next_body,"issuer":"unknown"},scratch)
        ambiguous=encode(next_body)
        bad_json=[
            ("duplicate-top",ambiguous.replace(b'"scope":"sandbox"',b'"scope":"sandbox","scope":"sandbox"')),
            ("duplicate-action-escaped",ambiguous.replace(b'"value":"V2"',br'"value":"V2","\u0076alue":"V3"')),
            ("duplicate-action-kind",ambiguous.replace(b'"kind":"adopt"',b'"kind":"adopt","kind":"revoke"')),
            ("duplicate-nested-span",ambiguous.replace(b'"byte_start":0',b'"byte_start":0,"byte_start":2')),
            ("unexpected-top",ambiguous[:-1]+b',"extra":1}'),
            ("unexpected-action",ambiguous.replace(b'"value":"V2"',b'"value":"V2","target":"old"')),
            ("unexpected-witness",ambiguous.replace(b'"role":"decision"',b'"role":"decision","extra":1')),
            ("unexpected-span",ambiguous.replace(b'"byte_start":0',b'"byte_start":0,"extra":1')),
        ]
        checked_payloads=[(label,mint(payload)) for label,payload in bad_json]
        dup_edge=mint({**next_body,"supersedes":["old","old"]})
    def configured(name,pub,priority,capabilities):
        return {"id":name,"public_key":pub,**scope,"priority":priority,
                "required_witnesses":["decision"],"capabilities":capabilities}
    allowed=["adopt","supersede","revoke"]
    U=("authority_unresolved",None)
    F=("conflict",None)
    R=("rejected_input",None)
    V1=("established","V1")
    V2=("established","V2")
    V3=("established","V3")
    tests=[]
    def check(label,nodes,expected,*,date=default_date,**settings):
        tests.append((label,nodes,expected,date,settings))
    check("prior-only",[base],V1)
    check("cutover-before-effective",[base,successor],V1,date="2026-11-01")
    check("cutover-effective",[base,successor],V2,date="2026-11-02")
    check("revocation-before-effective",[base,successor,stop],V2,date="2026-11-11")
    check("revoked-no-revival",[base,successor,stop],U,date="2026-11-12")
    check("repeated-distinct-revocations",[base,successor,stop,repeat],U,date="2026-11-13")
    check("duplicate-revocation-delivery",[base,successor,stop,stop],U,date="2026-11-13")
    check("revoke-revocation",[base,successor,stop,revrev],U,date="2026-11-14")
    check("expired-cutover-no-revival",[base,successor],U,date="2026-11-30")
    check("overlap-equal-precedence",[base,successor,concurrent],F)
    check("touching-right-open-intervals",[base,successor,future],V3,date="2026-11-30")
    check("invalid-interval",[base,malformed],U)
    check("wrong-scope-signed-successor",[base,wrong_scope],U)
    check("missing-witness-successor",[base,missing_witness],U)
    check("bad-witness-pin-successor",[base,bad_pin],U)
    check("forged-successor",[base,forged],U)
    check("untrusted-issuer-successor",[base,wrong_key],U)
    check("lower-priority-successor",[base,lower],U)
    check("adopt-only-cannot-supersede",[base,successor],U,caps=["adopt"],
          expected_reason="issuer_action_not_permitted")
    check("no-revoke-grant",[base,successor,stop],U,date="2026-11-12",caps=["adopt","supersede"],
          expected_reason="issuer_action_not_permitted")
    check("no-adopt-grant",[base],U,caps=["revoke"],expected_reason="issuer_action_not_permitted")
    check("duplicate-supersession-edge",[base,dup_edge],U)
    check("snapshot-omits-revocation",[base,successor],U,date="2026-11-13",snapshot=[base,successor,stop])
    check("snapshot-wrong-date",[base,successor],U,snapshot_date="2026-11-09")
    check("snapshot-wrong-scope",[base,successor],U,snapshot_scope="production")
    check("issuer-wrong-jurisdiction",[base],U,issuer_jurisdiction="elsewhere")
    check("wrong-out-of-band-pin",[base],R,wrong_digest=True)
    check("duplicate-request-key",[base],R,request_duplicate=True)
    check("duplicate-registry-key",[base],R,trust_duplicate=True)
    check("unexpected-request-key",[base],R,request_extra=True)
    for label,node in checked_payloads:
        check(label,[base,node],U)

    rows=[]
    for label,nodes,expected,date,settings in tests:
        request={**pins,**scope,"question":"Which test adoption governs?","as_of":date,"authority":nodes}
        if settings.get("request_extra"):
            request["extra"]="unknown"
        request_raw=encode(request)
        if settings.get("request_duplicate"):
            request_raw=request_raw.replace(b'"scope":"sandbox"',b'"scope":"sandbox","scope":"sandbox"')
        request_file=root/f"{label}.request.json"
        request_file.write_bytes(request_raw)
        board=configured("board",public,100,settings.get("caps",allowed))
        board["jurisdiction"]=settings.get("issuer_jurisdiction",scope["jurisdiction"])
        trusted={"issuers":[board,configured("delegate",minor_pub,10,allowed)],"snapshot":{
            **scope,"scope":settings.get("snapshot_scope",scope["scope"]),
            "as_of":settings.get("snapshot_date",date),
            "envelope_digests":[node_digest(r) for r in settings.get("snapshot",nodes)]}}
        outputs={}
        for arm,binary in (("wtns004",args.parent),("hardened",args.candidate)):
            registry=deepcopy(trusted)
            if arm=="wtns004":
                for signer in registry["issuers"]:
                    signer.pop("capabilities")
            trust_raw=encode(registry)
            if settings.get("trust_duplicate"):
                trust_raw=trust_raw.replace(b'"as_of":',b'"as_of":"2026-11-10","as_of":')
            trust_path=root/f"{label}.{arm}.trust.json"
            trust_path.write_bytes(trust_raw)
            pin="0"*64 if settings.get("wrong_digest") else sha(trust_raw)
            command=[str(binary.resolve()),"verify",str(request_file),str(trust_path),pin]
            result=subprocess.run(command,capture_output=True,check=False)
            replay=subprocess.run(command,capture_output=True,check=False)
            assert (result.returncode,result.stdout,result.stderr)==(replay.returncode,replay.stdout,replay.stderr),label
            actual=observed(result)
            parsed=json.loads(result.stdout)["governing"] if result.returncode==0 else {}
            output_path=root/f"{label}.{arm}.output.json"
            output_path.write_bytes(result.stdout if result.returncode==0 else
                                    encode({"returncode":result.returncode,"stderr":result.stderr.decode()}))
            reason=parsed.get("reason")
            passed=actual==expected and reason==settings.get("expected_reason",reason)
            if expected in (U,R):
                passed=passed and not parsed.get("retired_records")
            outputs[arm]={"actual":actual,"pass":passed,"sha256":sha(output_path.read_bytes()),
                          "reason":parsed.get("reason"),"retired":parsed.get("retired_records",[]),
                          "byte_exact_replay":True}
        rows.append({"id":label,"expected":expected,"expected_reason":settings.get("expected_reason"),
                     "outputs":outputs})
    receipt={"synthetic_ephemeral_issuer_keys":True,"parent_sha256":sha(args.parent.read_bytes()),
             "candidate_sha256":sha(args.candidate.read_bytes()),"cases":rows}
    (root/"receipt.json").write_bytes(json.dumps(receipt,indent=2).encode())
    for arm in ("wtns004","hardened"):
        fail=[row["id"] for row in rows if not row["outputs"][arm]["pass"]]
        print(arm,len(rows)-len(fail),"/",len(rows),"failed:",fail)
    if not all(row["outputs"]["hardened"]["pass"] for row in rows):
        raise SystemExit(1)


if __name__=="__main__":
    main()
