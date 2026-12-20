package syve_span
import "core:testing"
import "core:fmt"
import sw "../../syve-weave/src"
import ph "../../pharos-substrate/src"
import sy "../../syve/src"

@(test)
test_battery :: proc(t:^testing.T){
 st:=ph.source_table_init()
 defer ph.source_table_destroy(&st)
 sc:=ph.substrate_scratch_init()
 defer ph.substrate_scratch_destroy(&sc)
 sub:=ph.structural_substrate_init()
 defer ph.structural_substrate_destroy(&sub)
 ws,status:=span_workspace_init(1,128,256)
 assert(status==.Ok)
 defer span_workspace_destroy(&ws)
 doc:=sw.Weave_Doc_Input{acl_mask=1,fields={"","","","agent approved target was is by"}}
 wi:=sw.weave_build_index([]sw.Weave_Doc_Input{doc},{1,1,1,1},.O_LXQ_Plus)
 defer sw.weave_index_destroy(&wi)
 id:=0
 evaluate :: proc(w:^Span_Workspace,index:^sw.Weave_Index,s:^ph.Source_Table,scratch:^ph.Substrate_Scratch,structure:^ph.Structural_Substrate,i:^int,q,d:string)->Span_Structural_Score {
  i^+=1
  rev,_,ok:=ph.source_put_revision(s,ph.Source_Id(i^),transmute([]u8)d)
  assert(ok && ph.parse_structural_substrate(s,rev,ph.DEFAULT_CHUNKER_CONFIG,scratch,structure)==.Ok)
  b:=Span_Source_Binding{structure=structure}
  b.fields[BODY_FIELD]={rev_id=rev,end_byte=u32(len(d))}
  plan:=sw.weave_compile_query(index,q,sw.COV_LINEAR)
  assert(span_load_selected_text(w,index,s,&b,nil,{},&plan,q))
  return span_structural_score(w)
 }
 q:="agent approved target"
 passive:="target was approved by agent"
 for i in 0..<32 {
  mids:=([4]string{""," promptly"," after review"," despite delays"})
  mid:=mids[i%4]
  prefix:=fmt.tprintf("Report %d; ",i)
  pos:=evaluate(&ws,&wi,&st,&sc,&sub,&id,q,fmt.tprintf("%sagent%s approved target.",prefix,mid))
  neg:=evaluate(&ws,&wi,&st,&sc,&sub,&id,q,fmt.tprintf("%starget%s approved agent.",prefix,mid))
  testing.expect(t,pos.role_order==1 && neg.role_order<pos.role_order)
 }
 a:=evaluate(&ws,&wi,&st,&sc,&sub,&id,q,passive)
 b:=evaluate(&ws,&wi,&st,&sc,&sub,&id,passive,q)
 testing.expect(t,a.passive_found && a.role_order==1 && b.role_order==1)
 cases:=[10]string{"target was approved by noon","target was approved by 42","target sits by agent","target approved by agent","target was approved, by agent","target was approved; by agent","target was approved but by agent","target was approved while by agent","target was approved although by agent","target was approved whereas by agent"}
 for i in 0..<50 {
  x:=evaluate(&ws,&wi,&st,&sc,&sub,&id,q,fmt.tprintf("Record %d: %s.",i,cases[i%10]))
  testing.expect(t,!x.passive_found)
 }
 // F3: stripping the forbidden clause token must change the guard decision.
 _=evaluate(&ws,&wi,&st,&sc,&sub,&id,q,cases[4])
 for &tok in ws.tokens do tok.classes &= ~(u64(1)<<SPAN_CLASS_BREAK)
 testing.expect(t,span_structural_score(&ws).passive_found)
 // F1/F2: a later, smaller external ID wins the tie if actually visited.
 first:=sy.Scored_Hit{doc_id=9,score=1,order_key=sy.score_order_key(1)}
 late:=sy.Scored_Hit{doc_id=1,score=1,order_key=sy.score_order_key(1)}
 for fault in 0..<3 {
  clear(&ws.output)
  span_output_insert(&ws,first,1)
  ub:=span_two_ulp_up(1)-1e-3 if fault==1 else f32(1)
  theta:=span_output_theta(&ws)
  stop:=ub<=theta if fault==2 else should_stop(ub,theta)
  if !stop do span_output_insert(&ws,late,1)
  testing.expect(t,(ws.output[0].doc_id==late.doc_id)==(fault==0))
 }
}
