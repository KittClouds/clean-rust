package tropical_plan
box :: proc(l,h:i64)->bool {
 return l<=h && (l==NEG_INF || valid(l)) && (h==NEG_INF || valid(h))
}
check :: proc(m:^Model,s,h:int,interval:=false)->bool {
 if m.n<1 || m.n>MAX_STATES || s<0 || s>=m.n || h<0 || h>MAX_T ||
    m.a<1 || m.a>MAX_ACTIONS || m.d<1 || m.d>MAX_DISTURB {return false}
 for i in 0..<m.n {
  if !box(m.lo[i],m.hi[i] if interval else m.lo[i]) {return false}
  for a in 0..<m.a {for d in 0..<m.d {
   e:=m.edges[i][a][d]
   if e.ns== -1 {continue}
   if e.ns<0 || e.ns>=m.n {return false}
   if interval {
    if !box(e.lo,e.hi) {return false}
   } else if e.lo>NEG_INF && !valid(e.lo) {return false}
  }}
 }
 return true
}
solve :: proc(m:^Model,s,h,k,org:int,path:[]u8,prev:Receipt)->Receipt {
 if !check(m,s,h) || k<0 || k>50 || (org==BELLMAN_PLAN && m.d!=1) ||
    (org==BELLMAN_PLAN && len(path)!=h) {return seal(prev,org,ST_REFUSED_INVALID)}
 policy:[MAX_T][MAX_STATES]u8
 v:=m.lo
 w:Vec
 mask:=u64(0)
 ops:=0
 for t:=h-1;t>=0;t-=1 {
  for i in 0..<m.n {
   best,bits:=NEG_INF,u64(0)
   for a in 0..<m.a {
    worst:=POS_INF
    for d in 0..<m.d {
     e:=m.edges[i][a][d]
     if e.ns<0 {continue}
     ops+=1
     y:=v[e.ns]
     if e.lo<=NEG_INF || y<=NEG_INF {worst=NEG_INF;break}
     if k>0 {y-=rshift_sym(y,k)}
     worst=min(worst,e.lo+y)
    }
    if worst==POS_INF || worst==NEG_INF {continue}
    if worst>best {best=worst;bits=0;policy[t][i]=u8(a)}
    if worst==best {bits|=1<<uint(a)}
   }
   w[i]=best
   if i==s {mask=bits}
  }
  v=w
 }
 st:=choice(mask)
 if h==0 && v[s]!=NEG_INF {st=ST_OK}
 first:=i64(-1)
 if mask!=0 {
  first=i64(policy[0][s])
  i:=s
  for &a,t in path {a=policy[t][i];i=m.edges[i][a][0].ns}
 }
 return seal(prev,org,st,v[s],mask,first,v[s],m.n,h,ops)
}
bellman_plan_checked :: proc(m:^Model,s,h:int,path:[]u8,damp_shift:=0,prev:=Receipt{})->Receipt {
 return solve(m,s,h,damp_shift,BELLMAN_PLAN,path,prev)
}
minimax_plan_hardened :: proc(m:^Model,s,h:int,prev:=Receipt{})->Receipt {
 return solve(m,s,h,0,MINIMAX_GAME,nil,prev)
}
