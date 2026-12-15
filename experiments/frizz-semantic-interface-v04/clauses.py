"""Scoped clause records retain original source spans and attachment evidence."""
import re
from syntax import goal_body,reach_goal,policy_condition
MARKERS=re.compile(r'^(?:and|but|although|nevertheless|however|meanwhile)\b[ ,]*',re.I)
CURRENT=re.compile(r'^At the moment\b[ ,]*',re.I)

def structure(text):
    index=0
    for sentence_id,m in enumerate(re.finditer(r'[^.!?;\n]+',text)):
        raw=m[0];clean=raw.strip();offset=m.start()+len(raw)-len(raw.lstrip())
        protected=re.match(r'^(?:Possible actions:|If |Unknown:|It is unknown whether |No observation establishes whether |We do not know whether |Nobody has established whether |It is not true that |The goal is that |The objective is that |Desired outcome:|Our goal:|Our aim:|We need that )',clean,re.I) or ' is permitted only if ' in clean.lower() or re.search(r'\b(?:if|unless|once|provided that|would|were)\b',clean,re.I) or re.fullmatch(r'.+? and .+? (?:are present|spoke to .+)',clean,re.I)
        pieces=[(offset,clean,None)]
        if not protected:
            pieces=[];begin=0;last_marker=None
            for cut in re.finditer(r',\s*|\s+(?:and|but|although|however|nevertheless|meanwhile)\s+',raw,re.I):
                pieces.append((m.start()+begin,raw[begin:cut.start()],last_marker));begin=cut.end();last_marker=cut[0].strip(' ,') or 'comma'
            pieces.append((m.start()+begin,raw[begin:],last_marker))
        prefix=[];previous=None
        for start,s,marker in pieces:
            start+=len(s)-len(s.lstrip());s=s.strip()
            if not s:continue
            original=s;mods=[]
            for pat,kind in ((MARKERS,'DISCOURSE'),(CURRENT,'CURRENT_SNAPSHOT')):
                found=pat.match(s)
                if found:mods.append(dict(kind=kind,surface=found[0]));s=s[found.end():]
            if not s:
                prefix.extend(mods);continue
            mods=prefix+mods;prefix=[]
            span=dict(start=start,end=start+len(original),quote=original)
            record=dict(index=index,sentence_id=sentence_id,body=s,source_span=span,modifiers=mods,
                dependency=marker or 'ROOT',parent=previous,attachment='PREVIOUS_CLAUSE_SUBJECT' if previous is not None else None)
            previous=index;index+=1;yield record
        if prefix:raise ValueError('DANGLING_DISCOURSE_MARKER')
