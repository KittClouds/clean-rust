import json, glob, os, sys
base=os.path.dirname(os.path.abspath(__file__))
bad=[]; ok=0; n=0
for f in sorted(glob.glob(os.path.join(base,"needs","needs_T*_v01.json"))):
    d=json.load(open(f,encoding="utf-8"))
    for nd in d["needs"]:
        n+=1
        txt=open(os.path.join(base,"text",nd["root"]+".txt"),encoding="utf-8").read()
        for q in nd["evidence_quotes"]:
            c=txt.count(q)
            if c!=1: bad.append((nd["need_id"],c,q[:70]))
            else: ok+=1
        if nd["expected"]=="SUPPORTED" and not nd["evidence_quotes"]:
            bad.append((nd["need_id"],"no-quote","SUPPORTED without evidence"))
print("needs",n,"quotes ok",ok)
for b in bad: print("FAIL",b)
