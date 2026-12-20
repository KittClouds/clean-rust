package main
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:time"
import "core:mem"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import ph "../../pharos-substrate/src"
import r "../src"

Packet :: struct {docs:[][4]string, queries:[]string, n:int, reps:int, fuzz:bool}
Counter :: struct {base:mem.Allocator, allocs,reallocs,bytes:int}
count :: proc(data:rawptr, mode:mem.Allocator_Mode,size,alignment:int, old:rawptr, oldsize:int,loc:=#caller_location)->([]byte,mem.Allocator_Error){
 c:=(^Counter)(data)
 if mode==.Alloc || mode==.Alloc_Non_Zeroed {c.allocs+=1;c.bytes+=size}
 if mode==.Resize || mode==.Resize_Non_Zeroed {c.reallocs+=1;c.bytes+=size}
 return c.base.procedure(c.base.data,mode,size,alignment,old,oldsize,loc)
}
main :: proc(){
 raw,err:=os.read_entire_file(os.args[1],context.allocator)
 assert(err==nil)
 defer delete(raw)
 p:Packet
 assert(json.unmarshal(raw,&p)==nil)
 defer {for d in p.docs do for f in d do delete(f); for q in p.queries do delete(q);delete(p.docs);delete(p.queries)}
 st:=ph.source_table_init()
 defer ph.source_table_destroy(&st)
 sc:=ph.substrate_scratch_init()
 defer ph.substrate_scratch_destroy(&sc)
 n:=p.n
 m:=len(p.docs)
 docs:=make([]sw.Weave_Doc_Input,n)
 bindings:=make([]r.Span_Source_Binding,n)
 inputs:=make([]r.Span_Doc_Input,m)
 subs:=make([]ph.Structural_Substrate,4*m)
 defer {for &sub in subs do ph.structural_substrate_destroy(&sub);delete(subs);delete(inputs);delete(bindings);delete(docs)}
 for i in 0..<n {
  j:=i%m
  docs[i]={ext_doc_id=u32(i),acl_mask=1,fields=p.docs[j]}
  if p.fuzz {docs[i].acl_mask=1<<u64(i%64)}
  if i<m {
   inputs[i].index_doc=docs[i]
   for field,f in p.docs[j] {
    if len(field)==0 do continue
    id:=4*i+f
    rev,_,ok:=ph.source_put_revision(&st,ph.Source_Id(id+1),transmute([]u8)field)
    assert(ok)
    inputs[i].fields[f]={rev_id=rev,end_byte=u32(len(field))}
    subs[id]=ph.structural_substrate_init()
    assert(ph.parse_structural_substrate(&st,rev,ph.DEFAULT_CHUNKER_CONFIG,&sc,&subs[id])==.Ok)
    bindings[i].field_structures[f]=&subs[id]
   }
   bindings[i].fields=inputs[i].fields
  } else {bindings[i]=bindings[j]}
  bindings[i].ext_doc_id=u32(i)
 }
 idx:r.Span_Index
 idx.weave=sw.weave_build_index(docs,{4,2,1.5,1},.O_LXQ_Plus)
 defer r.span_index_destroy(&idx)
 bytes:=len(idx.weave.core.arena)+len(idx.weave.core.blocks)*size_of(sy.Posting_Block_Header)
 assert(r.quantum_sidecar_build(&idx.weave,&st,inputs,&idx.quantum)==.Ok)
 // Scale fixture: repeated revisions, independent masks and descriptors per ID.
 if len(idx.quantum.long_docs)>0 {
  reserve(&idx.quantum.long_docs,n)
  for i in m..<n {
   src,ok:=r.quantum_doc_for_id(&idx.quantum,u32(i%m))
   if !ok do continue
   d:=src^
   d.ext_doc_id=u32(i)
   d.masks=make([dynamic]r.Quantum_Mask,0,len(src.masks))
   d.spans=make([dynamic]r.Quantum_Span,0,len(src.spans))
   append(&d.masks,..src.masks[:])
   append(&d.spans,..src.spans[:])
   idx.quantum.long_by_id[u32(i)]=u32(len(idx.quantum.long_docs))
   append(&idx.quantum.long_docs,d)
  }
 }
 side:=cap(idx.quantum.long_docs)*size_of(r.Quantum_Doc)
 for d in idx.quantum.long_docs do side+=cap(d.masks)*size_of(r.Quantum_Mask)+cap(d.spans)*size_of(r.Quantum_Span)
 fmt.println("size",n,bytes,side,len(idx.quantum.long_docs))
 diag:r.Quantum_Sidecar
 defer r.quantum_sidecar_destroy(&diag)
 if !p.fuzz && p.reps==1 do assert(r.quantum_sidecar_build(&idx.weave,&st,inputs,&diag,true)==.Ok)
 ctx:=r.Span_Search_Context{sources=&st,bindings=bindings,diagnostic=&diag}
 ws,status:=r.span_workspace_init(u32(n),256,16384)
 assert(status==.Ok)
 defer r.span_workspace_destroy(&ws)
 hits:=make([dynamic]sy.Scored_Hit,0,256)
 ref:=make([dynamic]sy.Scored_Hit,0,256)
 defer {delete(hits);delete(ref)}
 cnt:=Counter{base=context.allocator}
 certs:=0
 for rep in 0..<p.reps {
  for q,qi in p.queries {
   for profile in 0..<2 {
    if p.fuzz && profile!=qi%2 do continue
    scorer:=sy.Scorer_Kind.O_LXQ_Plus if profile==0 else sy.Scorer_Kind.ZF_BXQ_Plus
    cfg:=sw.COV_LINEAR if profile==0 else sw.COV_RIDF_LIN
    plan:=sw.weave_compile_query(&idx.weave,q,cfg)
    if p.fuzz {
     acl:=max(u64)>>u64(qi%64) if qi<5000 else max(u64)
     k:=1+qi%10
     if qi>=100 && qi<150 do context.allocator=mem.Allocator{procedure=count,data=&cnt}
     s:=r.span_search_plan(&idx,&ws,&ctx,&plan,q,acl,k,scorer,cfg,.Group_TAAT,.R3_C,&hits)
     context.allocator=cnt.base
     assert(s.structural_load_failures==0 && len(hits)>0)
     depth:=128 if qi<5000 else n
     o:=r.span_search_plan(&idx,&ws,&ctx,&plan,q,acl,k,scorer,cfg,.Group_TAAT,.R3_C,&ref,depth)
     assert(o.structural_load_failures==0 && o.spanner_evaluated==o.candidate_pool)
     if qi>=5000 && !s.corpus_exact do continue
     if qi>=5000 do certs+=1
     assert(len(hits)==len(ref))
     for h,j in hits do assert(h.doc_id==ref[j].doc_id && h.order_key==ref[j].order_key && transmute(u32)h.score==transmute(u32)ref[j].score)
     continue
    }
    arms:=6 if p.reps==1 else 2
    for a in 0..<arms {
     arm:=a if arms==6 else ((a+rep+qi)%2)*3
     t:=time.tick_now()
     s:=r.span_search_plan(&idx,&ws,&ctx,&plan,q,1,10,scorer,cfg,.Group_TAAT,r.Span_Ablation(arm),&hits)
     ns:=time.duration_nanoseconds(time.tick_since(t))
     assert(s.structural_load_failures==0 && !s.unsupported_ablation)
     fmt.print("row ",rep," ",qi," ",profile," ",arm," ",ns," ",s.spanner_evaluated," ",s.candidate_pool," ",int(s.certificate.scope)," ",plan.visible_groups)
     for h in hits do fmt.printf(" %d",h.doc_id)
     fmt.println()
    }
   }
  }
 }
 if p.fuzz {
  fmt.println("oracle",certs,cnt.allocs,cnt.reallocs,cnt.bytes,ws.spanner_compile_count)
  assert(cnt.bytes==0 && ws.spanner_compile_count==1)
 }
}
