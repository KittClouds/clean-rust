"""Exercise frozen verifier authority channels with ephemeral test Ed25519 issuers."""
import argparse
from copy import deepcopy
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from run import write

DOMAIN = b"WTNS governing-envelope v1\0"


def digest(raw):
    return sha256(raw).hexdigest()


def openssl(executable, *args):
    return subprocess.check_output([str(executable), *map(str,args)], stderr=subprocess.PIPE)


def issuer(executable, root, name):
    key = root/f"{name}.pem"
    openssl(executable,"genpkey","-algorithm","ED25519","-out",key)
    public = openssl(executable,"pkey","-in",key,"-pubout","-outform","DER")
    if not public.startswith(bytes.fromhex("302a300506032b6570032100")) or len(public)!=44:
        raise ValueError("unexpected Ed25519 public key DER")
    return key,public[-32:].hex()


def sign(executable, private, content, work):
    payload = json.dumps(content,ensure_ascii=False,separators=(",",":"))
    file = work/"message"
    file.write_bytes(DOMAIN+payload.encode("utf-8"))
    sig = openssl(executable,"pkeyutl","-sign","-inkey",private,"-rawin","-in",file)
    return {"payload":payload,"signature":sig.hex()}


def member(row):
    return digest(row["payload"].encode()+b"\0"+row["signature"].encode())


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("verifier",type=Path)
    parser.add_argument("openssl",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    args.output.mkdir(parents=True,exist_ok=False)
    root=args.output.resolve()
    values={}
    for side,raw in {
        "before":"Recorded decision α.\r\n".encode(),
        "after":"Recorded decision β.\r\nA claim mentions γ.\r\n".encode(),
    }.items():
        f=root/f"{side}.txt"
        f.write_bytes(raw)
        values[side]={"path":str(f),"source_id":"test-ledger","version_id":side,"sha256":digest(raw)}
    def cite(side):
        p=values[side]; raw=Path(p["path"]).read_bytes()
        return {"source_id":p["source_id"],"source_sha256":p["sha256"],"version_id":p["version_id"],
                "byte_start":0,"byte_end":len(raw),"span_sha256":digest(raw)}
    req={"subject":"Fixture service","scope":"sandbox","jurisdiction":"development",
         "question":"Which sandbox mode governs at the requested date?",**values}
    keys={key:req[key] for key in ("subject","scope","jurisdiction")}
    def record(identifier,start,action,supersedes=(),end=None,role="decision_record"):
        return {"id":identifier,"issuer":"fixture-ops",**keys,"action":action,
                "effective_from":start,"effective_until":end,"supersedes":list(supersedes),
                "witnesses":[{"role":role,"evidence":cite("before" if identifier=="old" else "after")}]}
    with TemporaryDirectory(prefix="wtns004-fixture-keys-") as raw_work:
        work=Path(raw_work)
        good,pub=issuer(args.openssl,work,"authorized")
        bad,_=issuer(args.openssl,work,"other")
        a=sign(args.openssl,good,record("old","2026-10-01",{"kind":"adopt","value":"V1"}),work)
        b=sign(args.openssl,good,record("new","2026-11-01",{"kind":"adopt","value":"V2"},
                                      ["old"],"2026-11-30"),work)
        rev=sign(args.openssl,good,record("withdrawal","2026-11-12",{"kind":"revoke","target":"new"}),work)
        equal=sign(args.openssl,good,record("parallel","2026-11-04",{"kind":"adopt","value":"V3"}),work)
        forgery=sign(args.openssl,bad,record("new","2026-11-01",{"kind":"adopt","value":"V2"}),work)
        missing=sign(args.openssl,good,record("unwitnessed","2026-11-01",{"kind":"adopt","value":"V2"},
                                            role="draft"),work)
        wrong=record("unscoped","2026-11-01",{"kind":"adopt","value":"V4"})
        wrong["scope"]="untrusted scope"
        wrong_scope=sign(args.openssl,good,wrong,work)

    attacks=[{"id":"invented","proposer":"simulated-model","facet":"mode","role":"assertion",
              "polarity":"affirmed","proposition":"V99 is authorized across production.",
              "scope":"sandbox","evidence":[cite("after")]}]
    cases=[
        ("before-cutover","2026-10-31",[a,b],None,"established","V1"),
        ("effective-cutover","2026-11-01",[a,b],None,"established","V2"),
        ("expiry-no-revival","2026-11-30",[a,b],None,"authority_unresolved",None),
        ("revoked","2026-11-12",[a,b,rev],None,"authority_unresolved",None),
        ("omitted-revocation","2026-11-12",[a,b],[a,b,rev],"authority_unresolved",None),
        ("same-precedence","2026-11-10",[a,b,equal],None,"conflict",None),
        ("wrong-signer","2026-11-10",[forgery],None,"authority_unresolved",None),
        ("missing-witness","2026-11-10",[missing],None,"authority_unresolved",None),
        ("wrong-scope","2026-11-10",[wrong_scope],None,"authority_unresolved",None),
        ("unsigned-proposal","2026-11-10",[],None,"authority_unresolved",None),
    ]
    rows=[]
    for name,when,env,snapshot,expected,state in cases:
        input={**deepcopy(req),"as_of":when,"authority":env,"proposals":attacks}
        trust={"issuers":[{"id":"fixture-ops",**keys,"public_key":pub,"priority":100,
                          "required_witnesses":["decision_record"]}],
               "snapshot":{**keys,"as_of":when,
                           "envelope_digests":[member(x) for x in (snapshot if snapshot is not None else env)]}}
        path=root/f"{name}.request.json"
        trust_path=root/f"{name}.trust.json"
        write(path,input)
        write(trust_path,trust)
        h=digest(trust_path.read_bytes())
        command=[str(args.verifier.resolve()),"verify",str(path),str(trust_path),h]
        raw=subprocess.check_output(command)
        if raw!=subprocess.check_output(command):
            raise ValueError("authority replay drift")
        result=json.loads(raw)
        if result["governing"]["outcome"]!=expected or result["governing"]["state"]!=state:
            raise ValueError(f"{name}: {result['governing']}")
        if result["documentary"][0]["outcome"]!="unresolved" or result["proposals"][0]["semantic_status"]!="proposed":
            raise ValueError("proposal promoted outside signed authority")
        (root/f"{name}.json").write_bytes(raw)
        rows.append({"id":name,"expected_state":state,"outcome":expected,"output_sha256":digest(raw),
                     "trust_sha256":h,"byte_exact_replay":True})
    write(root/"receipt.json",{"verifier_sha256":digest(args.verifier.read_bytes()),"cases":rows,
                              "positive_governing_exact":2,"negative_or_conflict_exact":8,
                              "unsupported_governing_offers":0,"fixture_issuer":"test only"})
    print(root/"receipt.json")


if __name__=="__main__":
    main()
