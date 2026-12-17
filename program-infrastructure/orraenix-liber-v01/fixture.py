"""Disposable native Notebook exercise. Run with python -B fixture.py."""
import json
import shutil
import tempfile
from desk import Notebook, Liber, DB
from liber import ROOT, PREFIX

fixture=DB.parent.with_name("orraenix-workbench-r02-qualification-a001")
with tempfile.TemporaryDirectory() as folder:
    path=DB.__class__(folder)
    db=path/"orraenix.sqlite"
    shutil.copyfile(fixture/db.name,db)
    cfg=json.loads((fixture/"website-agent.json").read_bytes())
    cfg["database"]=str(db)
    config=path/"fixture.json"
    config.write_text(json.dumps(cfg))
    n=Notebook(config)
    l=Liber(n,db)
    def call(op,**a):
        r=l.dispatch("tools/call",dict(name=PREFIX+op,arguments=a))["result"]
        assert not r.get("isError"),r
        return json.loads(r["content"][0]["text"])["data"]
    def create(k,body):
        l.call("document_publish",local_id=k,title=k,text=body,shared=True,operation_id="create-"+k)
        return l.meta(k)["revision_id"]
    try:
        ch=ROOT+"-ch01"
        rev=create(ch,"A science chapter with π.")
        create(ROOT,ch+"@"+rev)
        req=dict(action="open",chapter_id=ch,revision=rev,operation_id="first",body="How?")
        post=call("forum",**req)
        assert call("forum",**req)==post
        call("forum",action="reply",thread_id=post["thread_id"],reply_to=post["thread_id"],
             revision=post["reference"]["revision_id"],operation_id="second",body="A reply")
        prop=call("write",action="propose_patch",chapter_id=ch,expected_revision=rev,body="Edit",operation_id="third")
        call("review",action="oppose",proposal_id=prop["thread_id"],revision=prop["reference"]["revision_id"],
            operation_id="fourth",body="Reason")
        assert len(call("inbox")["items"])==4
        assert len(call("forum",action="list",thread_id=post["thread_id"])["items"])==2
        assert call("search",query="π")["hits"]
        assert call("read",chapter_id=ch)["text"].endswith("π.")
        print("Native fixture completed")
    finally:
        n.client.close()
