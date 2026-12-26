package law
apply_rule_root :: proc(t:int,r:u16)->int{
 a:=node(t)
 b,c:=node(a.l),node(a.r)
 if a.tag==2 {
  if r==1&&b.tag==3{return op(inv(b.r),inv(b.l))}
  if r==3&&b.tag==2{return b.l}
  if r==8&&b.tag==0{return a.l}
 }
 if a.tag!=3{return 0}
 switch r {
 case 2: if b.tag==2&&c.tag==2{return inv(op(c.l,b.l))}
 case 4: if b.tag==3{return op(b.l,op(b.r,a.r))}
 case 5: if c.tag==3{return op(op(a.l,c.l),c.r)}
 case 6: if b.tag==0{return a.r}
 case 7: if c.tag==0{return a.l}
 case 9: if b.tag==2&&b.l==a.r{return unit()}
 case 10: if c.tag==2&&c.l==a.l{return unit()}
 case 11:return op(a.r,a.l)
 }
 return 0
}
apply_prim_step :: proc(t:int,s:Step,m:int)->int{
 if s.act_id<1||s.act_id>11||m&(1<<s.act_id)==0{return 0}
 z:=apply_rule_root(get_at_path(t,s.path),s.act_id)
 if z==0{return 0}
 return set_at_path(t,s.path,z)
}
expand_action_to_prims :: proc(s:Step,w:[]Word,out:^Trace,d:int=0)->bool{
 if d>4||s.path==0||len(out)>=128{return false}
 if s.act_id>0&&s.act_id<=11 {append(out,s);return true}
 i:=int(s.act_id)-100
 if i<0||i>=len(w)||len(w[i])==0{return false}
 for a in w[i] {if !expand_action_to_prims({a.act_id,compose_path(s.path,a.path)},w,out,d+1){return false}}
 return true
}
word_axiom_mask_rec :: proc(s:Step,w:[]Word)->int{
 tr:Trace
 if !expand_action_to_prims(s,w,&tr){return -1}
 m:=0
 for a in tr {m|=1<<a.act_id}
 return m
}
apply_action :: proc(t:int,s:Step,w:[]Word,m:int)->int{
 if s.act_id<100{return apply_prim_step(t,s,m)}
 tr:Trace
 if !expand_action_to_prims(s,w,&tr){return 0}
 z:=t
 for a in tr {z=apply_prim_step(z,a,m);if z==0{return 0}}
 return z
}
apply_sweep_normalize :: proc(t:int,ids:[]u16,w:[]Word,m:int,max_iters:int=16)->(int,Trace,int){
 z:=t
 tr:Trace
 rounds:=0
 for rounds<max_iters {
  ps:Paths
  all_paths(z,&ps)
  found:=false
  for id in ids {
   for p in ps {
    a:=Step{id,p}
    q:=apply_action(z,a,w,m)
    if q!=0&&term_size(q)<term_size(z){
     tmp:=tr
     if !expand_action_to_prims(a,w,&tmp){return z,tr,-1}
     tr=tmp
     z=q
     found=true
     break
    }
   }
   if found{break}
  }
  if !found{break}
  rounds+=1
 }
 return z,tr,rounds
}
