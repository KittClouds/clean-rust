package tropical_plan
bounds :: proc(m:^Model,s,h:int,prev:Receipt)->Receipt {
 l,u:=m.lo,m.hi
 mask:=u64(0)
 ops:=0
 for t in 0..<h {
  x,y:Vec
  for i in 0..<m.n {
   x[i],y[i]=NEG_INF,NEG_INF
   upper:[MAX_ACTIONS]i64
   for a in 0..<m.a {
    e:=m.edges[i][a][0]
    upper[a]=NEG_INF
    if e.ns<0 {continue}
    ops+=1
    if l[e.ns]!=NEG_INF && e.lo!=NEG_INF {x[i]=max(x[i],e.lo+l[e.ns])}
    if u[e.ns]!=NEG_INF && e.hi!=NEG_INF {
     upper[a]=e.hi+u[e.ns]
     y[i]=max(y[i],upper[a])
    }
   }
   if t==h-1 && i==s {
    for a in 0..<m.a {if upper[a]!=NEG_INF && upper[a]>=x[i] {mask|=1<<uint(a)}}
   }
  }
  l,u=x,y
 }
 st:=choice(mask)
 if h==0 && u[s]!=NEG_INF {st=ST_OK}
 if u[s]!=NEG_INF && l[s]==NEG_INF {st=ST_CONTESTED_TIE}
 action:=i64(-1)
 if st==ST_OPTIMAL_UNIQUE {
  for a in 0..<m.a {if mask==1<<uint(a) {action=i64(a)}}
 }
 return seal(prev,INTERVAL_BELLMAN,st,action,mask,l[s],u[s],m.n,h,ops)
}
bellman_interval_hardened :: proc(m:^Model,s,h:int,prev:=Receipt{})->Receipt {
 if m.d!=1 || !check(m,s,h,true) {return seal(prev,INTERVAL_BELLMAN,ST_REFUSED_INVALID)}
 return bounds(m,s,h,prev)
}
forage_pick_highest_voi_edge :: proc(m:^Model,s,h:int,prev:=Receipt{})->Receipt {
 base:=bellman_interval_hardened(m,s,h)
 if base.status_u8==ST_REFUSED_INVALID {return seal(prev,FORAGE_VOI,ST_REFUSED_INVALID)}
 work:=m^
 picked,gain,ops:=i64(-1),i64(0),int(base.ops_u32)
 after:=base
 if base.status_u8==ST_CONTESTED_TIE {
  for i in 0..<m.n {for a in 0..<m.a {
   e:=m.edges[i][a][0]
   if e.ns<0 || e.lo==NEG_INF || e.lo==e.hi {continue}
   mid:=e.lo+((e.hi-e.lo)>>1)
   work.edges[i][a][0]=Edge{e.ns,mid,mid}
   trial:=bounds(&work,s,h,{})
   work.edges[i][a][0]=e
   ops+=int(trial.ops_u32)
   score:=base.metric_b_i64-trial.metric_b_i64+trial.metric_a_i64-base.metric_a_i64
   removed:=base.aux_u64 &~ trial.aux_u64
   for removed!=0 {removed&=removed-1;score+=1<<52}
   if trial.status_u8==ST_OPTIMAL_UNIQUE {score+=1<<57}
   if score>gain {gain=score;picked=i64(i<<8|a);after=trial}
  }}
 }
 return seal(prev,FORAGE_VOI,int(base.status_u8),picked,after.aux_u64,after.metric_a_i64,after.metric_b_i64,m.n,h,ops)
}
