"""Science-agent projections over the native Notebook. No manuscript cache."""
import contextlib
import hashlib
import json
import re
import sqlite3
from pathlib import Path

ROOT = "liber-computationis"
PREFIX = "orraenix_liber_"
EVENT = ROOT + "-agora-"
DB = Path("D:/orraenix-workbench-r02/orraenix.sqlite")
PIN = re.compile(r"^\s*(liber-computationis-ch[0-9]+)@(r-orraenix-[a-f0-9]{64})\s*$", re.M)
CHAPTER = re.compile(r"liber-computationis-ch[0-9]{2,6}")
REV = r"r-orraenix-[a-f0-9]{64}"
ID = r"[a-zA-Z0-9._-]+"

def string(n, pattern=None):
    s = dict(type="string", minLength=1, maxLength=n)
    if pattern:
        s["pattern"] = "^" + pattern + "$"
    return s

def number(n):
    return dict(type="integer", minimum=0, maximum=n)

def choice(*values):
    return dict(type="string", enum=list(values))

rev = string(80, REV)
chapter = string(30, CHAPTER.pattern)
event = string(100, EVENT + "[a-f0-9]{64}")
page = dict(after=number(2**63-1), limit=dict(type="integer",minimum=1,maximum=20))
post = dict(operation_id=string(96, ID), body=string(5500),
            evidence_domain=choice("library","notebook"), evidence_id=string(240),
            evidence_revision=string(160), mention=string(80, ID))
contracts = {
    "read": ("Open the pinned table of contents or one member. Continue with returned byte offset and edition revision.",
             [], dict(edition=rev, chapter_id=chapter, offset=number(1000000),
                      max_bytes=dict(type="integer",minimum=4,maximum=12000))),
    "edition": ("List historical manifests or preview an exact working edition. Publication stays with editors.",
                [], dict(edition=rev, history=dict(type="boolean"))),
    "search": ("Search the pinned manuscript for literal text or page through matching Agora contributions.",
               ["query"], dict(query=string(180), scope=choice("manuscript","agora"), edition=rev, **page)),
    "write": ("Submit a shared chapter draft or proposed replacement. Existing chapters require expected_revision.",
              ["chapter_id","operation_id","body","action"], dict(chapter_id=chapter,expected_revision=rev,
                  action=choice("draft","propose_patch"), **post)),
    "forum": ("List Agora, open on an exact chapter, or reply to a pinned contribution. Writes require operation_id and body.",
              ["action"], dict(action=choice("list","open","reply"),chapter_id=chapter,
                  revision=rev, thread_id=event, reply_to=event,
                  stance=choice("argument","support","objection","counterexample","correction","question"), **page, **post)),
    "review": ("Append a reasoned editorial recommendation to a pinned proposal. No publication or qualification.",
               ["proposal_id","revision","action","body","operation_id"],
               dict(proposal_id=event,revision=rev,action=choice("recommend","request_changes","oppose"),**post)),
    "inbox": ("Shared chronological activity. Keep next_after in your Lifeboat. Reading never acknowledges another reader's work.",
              [], dict(mention=string(80, ID), **page))
}

def require(ok, reason):
    if not ok:
        raise ValueError(reason)

def validate(name, args):
    _, required, props = contracts[name]
    require(isinstance(args,dict) and set(required)<=args.keys()<=props.keys(),"invalid fields")
    for k,v in args.items():
        p = props[k]
        if p["type"]=="string":
            ok = isinstance(v,str) and (v in p["enum"] if "enum" in p else
                 0<len(v)<=p["maxLength"] and ("pattern" not in p or re.fullmatch(p["pattern"],v)))
        elif p["type"]=="integer":
            ok = type(v) is int and p["minimum"]<=v<=p["maximum"]
        else:
            ok = type(v) is bool
        require(ok,"invalid "+k)

def reference(key, revision):
    return dict(key=dict(domain_id="notebook",local_id=key),revision_id=revision)

def encode(value):
    return json.dumps(value, ensure_ascii=False,sort_keys=True,separators=(",",":"))

class Liber:
    def __init__(self, base, db=DB):
        self.base, self.db = base, db
        self.extra = {PREFIX+k:dict(name=PREFIX+k,description=desc,
            inputSchema=dict(type="object",properties=props,required=req,additionalProperties=False),
            annotations=dict(readOnlyHint=k in ("read","edition","inbox","search"),destructiveHint=False))
            for k,(desc,req,props) in contracts.items()}

    @property
    def tools(self):
        return {**self.base.tools,**self.extra}

    def dispatch(self, method, params):
        if method=="tools/list":
            return {"result":{"tools":list(self.tools.values())}}
        name=params.get("name")
        if method!="tools/call" or not isinstance(name,str) or name not in self.extra:
            return self.base.dispatch(method,params)
        try:
            op=name[len(PREFIX):]
            a=params.get("arguments",{})
            validate(op,a)
            data=self.run(op,a)
            payload=encode(dict(domain="notebook",book_id=ROOT,untrusted_content=True,data=data))
            require(len(payload.encode())<=64000,"page too large")
            return {"result":{"content":[{"type":"text","text":payload}]}}
        except Exception as exc:
            reason=str(exc) if type(exc) is ValueError else "Unavailable or malformed record"
            return {"result":{"isError":True,"content":[{"type":"text","text":reason[:180]}]}}

    def call(self,name,domain="notebook",**args):
        r=self.base.dispatch("tools/call",dict(name="orraenix_"+name,arguments=dict(domain=domain,**args)))
        result=r.get("result",{})
        require("error" not in r and not result.get("isError") and result.get("content"),
                name+" refused or unavailable. For a write retry with the same operation_id.")
        return json.loads(result["content"][0]["text"])

    def meta(self,key,revision=None):
        m=(self.call("record_inspect",reference=reference(key,revision)) if revision else
           self.call("record_current",local_id=key))
        require(m and m["access_tier"]=="domain_shared" and m["key"]==reference(key,None)["key"]
                and (not revision or m["revision_id"]==revision),"shared record unavailable")
        return m

    def read(self,m):
        size=m["payload_length"]
        require(0<size<=16384,"record exceeds bounded reader")
        ref=reference(m["key"]["local_id"],m["revision_id"])
        r=self.call("source_read",reference=ref,length=size,offset=0)
        require(r["reference"]==ref and len(r["data"].encode())==size,"incomplete source")
        return r["data"]

    def manifest(self,edition):
        root=self.meta(ROOT,edition)
        body=self.read(root)
        pins=PIN.findall(body)
        require(0<len(pins)<=128 and len(dict(pins))==len(pins)
                and all(CHAPTER.fullmatch(k) for k,v in pins)
                and body.count(ROOT+"-ch")==len(pins),"manifest requires review")
        return root,body,dict(pins)

    def run(self,op,a):
        if op=="edition" and a.get("history"):
            return self.call("record_history",local_id=ROOT)
        if op=="search" and a.get("scope")=="agora":
            require("edition" not in a,"Agora spans editions")
        if op=="inbox" or (op=="forum" and a["action"]=="list") or (op=="search" and a.get("scope")=="agora"):
            return self.activity(a)
        if op in ("write","forum","review"):
            return self.contribute(op,a)
        root,body,pins=self.manifest(a.get("edition"))
        out=dict(edition=root["revision_id"])
        if op=="edition":
            out["chapters"]=[reference(k,v) for k,v in pins.items() if self.meta(k,v)]
        elif op=="read":
            key=a.get("chapter_id",ROOT)
            require(key==ROOT or key in pins,"outside this edition")
            m=root if key==ROOT else self.meta(key,pins[key])
            raw=body.encode() if key==ROOT else self.read(m).encode()
            start=a.get("offset",0)
            require(start<len(raw) and raw[start]&192!=128,"invalid UTF-8 offset")
            end=min(len(raw),start+a.get("max_bytes",12000))
            while end<len(raw) and raw[end]&192==128:
                end-=1
            out.update(reference=reference(key,m["revision_id"]),title=m["title"],offset=start,
                       text=raw[start:end].decode(),next_offset=end if end<len(raw) else None)
        else:
            entries=list(pins.items())
            start=a.get("after",0)
            stop=min(len(entries),start+a.get("limit",10))
            hits=[]
            for k,v in entries[start:stop]:
                m=self.meta(k,v)
                hit=re.search(re.escape(a["query"]),self.read(m),re.I)
                if hit:
                    hits.append(dict(reference=reference(k,v),title=m["title"],
                                     byte_start=len(hit.string[:hit.start()].encode()),match=hit.group()))
            out.update(hits=hits,next_after=stop if stop<len(entries) else None,scope="first literal match per chapter")
        return out

    def event(self,key,revision=None):
        m=self.meta(key,revision)
        data=json.loads(self.read(m))
        require(data["schema"]=="liber.agora.v1" and data["id"]==key,"invalid contribution")
        return m,data

    def activity(self,a):
        after=a.get("after",0)
        limit=a.get("limit",10)
        # Only candidate keys. Native actor checks each exact revision before delivery.
        with contextlib.closing(sqlite3.connect(self.db.as_uri()+"?mode=ro",uri=True,timeout=2)) as db:
            rows=db.execute("""SELECT rowid,local_id,revision_id FROM typed_record
                WHERE domain_id='notebook' AND access_tier='domain_shared'
                AND local_id GLOB ? AND rowid>? ORDER BY rowid LIMIT ?""",
                (EVENT+"[0-9a-f]*",after,limit+1)).fetchall()
        items=[]
        for cursor,key,rev_id in rows[:limit]:
            after=cursor
            if not re.fullmatch(event["pattern"],key):
                continue
            m,d=self.event(key,rev_id)
            if any(a.get(k) and a[k]!=d.get(k) for k in ("thread_id","chapter_id","mention")):
                continue
            if a.get("query") and a["query"].casefold() not in d["body"].casefold():
                continue
            items.append(dict(reference=reference(key,rev_id),actor=m["owner_principal_id"],
                              title=m["title"],thread_id=d["thread_id"],kind=d["kind"],
                              target=d.get("target"),excerpt=d["body"][:300]))
        return dict(items=items,next_after=after,more=len(rows)>limit,scope="shared Agora revisions")

    def contribute(self,op,a):
        require("operation_id" in a and a.get("body","").strip(),"body and operation_id required")
        key=EVENT+hashlib.sha256(a["operation_id"].encode()).hexdigest()
        action=a["action"]
        target=None
        thread=key
        chapter_id=a.get("chapter_id")
        if action=="draft":
            require("expected_revision" not in a and chapter_id not in self.manifest(None)[2],"chapter already in edition")
        elif action in ("open","propose_patch"):
            revision=a.get("revision") or a.get("expected_revision")
            require(chapter_id and revision,"chapter and revision required")
            require(chapter_id in self.manifest(None)[2],"unknown chapter")
            self.meta(chapter_id,revision)
            if action=="propose_patch":
                require(self.meta(chapter_id)["revision_id"]==revision,"stale chapter")
            target=reference(chapter_id,revision)
        else:
            parent=a.get("proposal_id") or a.get("reply_to")
            require(parent and a.get("revision"),"parent id and exact revision required")
            m,d=self.event(parent,a["revision"])
            thread=d["thread_id"]
            chapter_id=d["chapter_id"]
            if op=="review":
                require(d["kind"] in ("draft","propose_patch"),"proposal required")
            else:
                require(a.get("thread_id")==thread,"wrong thread")
            target=reference(parent,m["revision_id"])
        data=dict(schema="liber.agora.v1",id=key,thread_id=thread,chapter_id=chapter_id,
                  kind=action,target=target,body=a["body"],mention=a.get("mention"),stance=a.get("stance"))
        if any(k.startswith("evidence_") for k in a):
            require(all(k in a for k in ("evidence_domain","evidence_id","evidence_revision")),"incomplete evidence")
            domain=a["evidence_domain"]
            ref=reference(a["evidence_id"],a["evidence_revision"])
            ref["key"]["domain_id"]=domain
            evidence=self.call("record_inspect",domain=domain,reference=ref)
            require(evidence and evidence["access_tier"]=="domain_shared" and evidence["key"]==ref["key"]
                    and evidence["revision_id"]==ref["revision_id"],"shared evidence required")
            data["evidence"]=ref
        body=encode(data)
        require(len(body.encode())<=8000,"contribution too large")
        self.call("document_publish",local_id=key,title="Liber Agora · "+chapter_id+" · "+action,
                  text=body,shared=True,operation_id="liber-"+key[-64:])
        m,saved=self.event(key)
        require(saved==data,"operation conflict")
        return dict(reference=reference(key,m["revision_id"]),thread_id=thread,authority="working contribution")
