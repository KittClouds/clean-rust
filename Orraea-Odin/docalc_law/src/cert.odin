package law
check_step :: proc(t:int,s:Step)->int{
 i:=get_at_path(t,s.path)
 if i==0{return 0}
 a:=node(i)
 x,y:=a.l,a.r
 b,c:=node(x),node(y)
 z:=0
 switch s.act_id {
 case 1:if a.tag==2&&b.tag==N_OP {z=op(inv(b.r),inv(b.l))}
 case 2:if a.tag==3&&b.tag==2&&c.tag==2{z=inv(op(c.l,b.l))}
 case 3:if a.tag==2&&b.tag==2 {z=b.l}
 case 4:if a.tag==3&&b.tag==3 {z=op(b.l,op(b.r,y))}
 case 5:if a.tag==3&&c.tag==3 {z=op(op(x,c.l),c.r)}
 case 6:if a.tag==3&&x==unit(){z=y}
 case 7:if a.tag==3&&y==unit(){z=x}
 case 8:if i==inv(unit()){z=unit()}
 case 9:if a.tag==3&&x==inv(y){z=unit()}
 case 10:if a.tag==3&&y==inv(x){z=unit()}
 case 11:if a.tag==3{z=op(y,x)}
 }
 return set_at_path(t,s.path,z)
}
verify_certificate :: proc(t,r,wid,m:int,tr:[]Step,w:[]Word,prev:Receipt={})->Receipt{
 flat:Trace
 fault:=0
 z:=t
 digest:=mix(hash_term(t),hash_term(r))
 if wid<0||wid>6 {fault=1}
 for a in tr {if !expand_action_to_prims(a,w,&flat){fault=1;break}}
 if fault==0{
  legal:=m&probe_world_axioms(wid)
  for a in flat {
   digest=mix(digest,u64(a.path)<<16|u64(a.act_id))
   if legal&(1<<a.act_id)==0{fault=2;break}
  }
 }
 if fault==0 {
  for a in flat {
   q:=check_step(z,a)
   if q==0||errors(z,q,wid)!=0{fault=3;break}
   z=q
  }
 }
 if fault==0&&z!=r{fault=4}
 return receipt(CERT_CHECK,wid,1 if fault==0 else 2,fault,OK_CERTIFIED if fault==0 else (REFUSED_AXIOM if fault==2 else REFUSED_FORGERY),digest,u64(len(flat)),len(tr),stage_cost(z),prev)
}

