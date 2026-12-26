package credit

eval_law :: proc(a:Law_Atom,p:Point)->int{
 x:=p.x if a[1]==0 else p.y
 switch a[0] {
 case C0_HALFSPACE:
  if (x<a[3])==(a[2]==1) {return a[4]*x+a[5]}
 case C1_INTERVAL:
  if a[2]<=x&&x<a[3] {return a[4]}
 case C2_PARITY:
  if pop(p.ctx&a[2])&1==a[3] {return a[4]*x+a[5]}
 }
 return 0
}
eval_bnd :: proc(b:Bnd_Atom,p:Point)->int{
 if b[0]==BND_B1_OBLIQUE {return b[1]*p.x+b[2]*p.y-b[3]}
 x:=p.x if b[1]==0 else p.y
 return b[3]-1-x if b[2]==1 else x-b[3]
}
eval_graph :: proc(g:Graph,p:Point)->int{
 switch g.mode {
 case MODE_SWITCH:return eval_law(g.b,p) if eval_bnd(g.bnd,p)>=0 else eval_law(g.a,p)
 case MODE_ADD:return eval_law(g.a,p)+eval_law(g.b,p)
 case MODE_CHAIN_AB:q:=p;q.x=eval_law(g.a,p);return eval_law(g.b,q)
 case MODE_CHAIN_BA:q:=p;q.x=eval_law(g.b,p);return eval_law(g.a,q)
 }
 panic("unknown graph mode")
}
l1 :: proc(g:Graph,pts:[]Point,split:int)->int{
 e:=0
 for i:=split;i<len(pts);i+=2 {e+=abs(pts[i].target-eval_graph(g,pts[i]))}
 return e
}
holdout_repair_certified_v2 :: proc(g,q:Graph,pts:[]Point)->(bool,int){
 wins,losses,gain,dmg,cur,rep:=0,0,0,0,0,0
 for i:=1;i<len(pts);i+=2 {
  p:=pts[i]
  a,b:=abs(p.target-eval_graph(g,p)),abs(p.target-eval_graph(q,p))
  cur+=a
  rep+=b
  if a>b {wins+=1;gain+=a-b}
  if a<b {losses+=1;dmg+=b-a}
 }
 ds,nd:=wins-losses,wins+losses
 if ds<=0||gain<=dmg*2 {return false,rep}
 if nd>=5&&(ds*ds>=nd*16||losses==0) {return true,rep}
 if wins<3||rep>=cur {return false,rep}
 total:=cur+l1(g,pts,0)
 saved:=total-rep-l1(q,pts,0)
 return len(pts)*saved>=6*total,rep
}
fit :: proc(g:Graph,pts:[]Point,f:int)->Graph{
 best:=g
 loss:=l1(g,pts,0)
 if loss==0 {return best}
 q:=g
 if f<=2 {
  a:=&q.a if f==1 else &q.b
  for m in -5..=5 {
   for b in -8..=8 {
    if a[0]==C1_INTERVAL&&b!=0 {continue}
    a[4],a[5]=m,b
    e:=l1(q,pts,0)
    if e<loss {loss=e;best=q}
   }
  }
 } else if f==3&&g.mode==MODE_SWITCH {
  for th in -10..=10 {
   q.bnd[3]=th
   e:=l1(q,pts,0)
   if e<loss {loss=e;best=q}
  }
 } else if f==4 {
  for m in 0..<4 {
   q.mode=m
   e:=l1(q,pts,0)
   if e<loss {loss=e;best=q}
  }
 }
 return best
}
localize_single_graph_step :: proc(g:^Graph,pts:[]Point,prev:Receipt={})->Receipt{
 base:=l1(g^,pts,1)
 best:=base
 winner:=g^
 mask,code:=0,0
 for f in 1..=4 {
  patch:=fit(g^,pts,f)
  if patch==g^ {continue}
  ok,err:=holdout_repair_certified_v2(g^,patch,pts)
  if !ok||err>best {continue}
  if err<best {best=err;mask=0;winner=patch;code=f}
  mask|=1<<uint(f)
 }
 if mask==0 {return seal(prev,GRAPH_1FAULT,0,0,OK_NO_FAULT,255,0,0,base,base,4)}
 if pop(mask)>1 {return seal(prev,GRAPH_1FAULT,5,3,OK_CONTESTED,255,0,mask,base,base,4)}
 g^=winner
 return seal(prev,GRAPH_1FAULT,code,1,OK_REPAIRED,255,mask,0,base,best,4)
}
localize_and_repair_graph_compound :: proc(g:^Graph,pts:[]Point,prev:Receipt={},max_steps:int=2)->Receipt{
 base:=l1(g^,pts,1)
 q:=g^
 mask,f,n:=0,0,0
 for _ in 0..<min(max_steps,2) {
  step:=localize_single_graph_step(&q,pts)
  n+=1
  if step.belnap_u8==3 {return seal(prev,GRAPH_2FAULT,5,3,OK_CONTESTED,255,0,int(step.aux_u64),base,base,n*4)}
  if step.belnap_u8!=1 {break}
  mask|=int(step.result_u64)
  f=int(step.fault_code_u8)
  if step.metric_b_i64==0 {break}
 }
 g^=q
 return seal(prev,GRAPH_2FAULT,7 if pop(mask)>1 else f,1 if mask!=0 else 0,OK_REPAIRED if mask!=0 else OK_NO_FAULT,255,mask,0,base,l1(q,pts,1),n*4)
}
