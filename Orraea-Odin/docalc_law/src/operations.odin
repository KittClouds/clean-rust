package law
trace_hash :: proc(s:[]Step)->u64{
 h:=u64(len(s))
 for a in s {h=mix(h,u64(a.act_id)<<32|u64(a.path))}
 return h
}
probe :: proc(w:int,prev:Receipt={})->Receipt{
 return receipt(AXIOM_PROBE,w,1,0,OK_CERTIFIED,u64(probe_world_axioms(w)),11,0,0,prev)
}
canonical :: proc(s:[]Step,w:int,prev:Receipt={})->Receipt{
 canonicalize_trace(s)
 return receipt(CANON_TRACE,w,1,0,OK_CERTIFIED,trace_hash(s),u64(len(s)),len(s),0,prev)
}
discover :: proc(ts:[]Trace,wt:[]int,vocab:[]Word,w:int,out:^Pool,prev:Receipt={})->Receipt{
 out^=mine_words_canonical_hardened(ts,wt,vocab,probe_world_axioms(w)&MASK_DIRECTED_FILTER)
 h:u64
 saving:=0
 for &c in out^ {h=mix(h,trace_hash(c.word[:]));saving+=c.saving}
 return receipt(WORD_MINE,w,1,0,OK_MINED,h,u64(len(out)),len(ts),saving,prev)
}
prove :: proc(t,r,w:int,vocab:[]Word,guided:bool,out:^Trace,prev:Receipt={})->Receipt{
 m:=probe_world_axioms(w)
 ok,tr,ex:=prove_best_first(t,r,m,vocab,guided)
 out^=tr
 if !ok{return receipt(PROVE_SEARCH,w,0,0,REFUSED_LIMIT,0,u64(ex),0,0,prev)}
 check:=verify_certificate(t,r,w,m,tr[:],vocab,prev)
 if check.fault_code_u8!=0{return check}
 return receipt(PROVE_SEARCH,w,1,0,OK_PROVED,trace_hash(tr[:]),u64(ex),len(tr),stage_cost(r),prev)
}
sweep :: proc(t,w:int,ids:[]u16,vocab:[]Word,out:^Trace,prev:Receipt={})->Receipt{
 m:=probe_world_axioms(w)
 z,tr,n:=apply_sweep_normalize(t,ids,vocab,m)
 out^=tr
 if n<0{return receipt(SWEEP_NORM,w,0,0,REFUSED_LIMIT,0,0,0,0,prev)}
 c:=verify_certificate(t,z,w,m,tr[:],vocab,prev)
 if c.fault_code_u8!=0{return c}
 return receipt(SWEEP_NORM,w,1,0,OK_CERTIFIED,hash_term(z),u64(len(tr)),n,stage_cost(z),prev)
}
prune :: proc(words:[]Word,eqs:[][2]int,w:int,out:^Vocab,prev:Receipt={})->Receipt{
 out^=prune_vocab_by_holdout_utility(words,eqs,probe_world_axioms(w)&MASK_DIRECTED_FILTER)
 h:u64
 for &q in out^ {h=mix(h,trace_hash(q[:]))}
 return receipt(UTILITY_PRUNE,w,1,0,OK_MINED,h,u64(len(words)-len(out)),len(out),0,prev)
}
audit :: proc(t,r,w:int,prev:Receipt={})->Receipt{
 n:=errors(t,r,w)
 return receipt(BOUNDARY_AUDIT,w,2 if n>0 else 0,0,REFUSED_UNPROVABLE if n>0 else REFUSED_LIMIT,hash_term(t),u64(n),stage_cost(t),stage_cost(r),prev)
}
