package tropical_plan
viterbi_decode_checked :: proc(tr,em:Rows,path:[]u8,prev:=Receipt{})->Receipt {
 n,t:=len(tr),len(em)
 bad:=seal(prev,VITERBI_MIN,ST_REFUSED_INVALID)
 a:Matrix
 if t<1 || t>MAX_T || len(path)!=t || !load(tr,POS_INF,&a) {return bad}
 back:[MAX_T][MAX_STATES]u8
 v,w:Vec
 ties,next:[MAX_STATES]bool
 ops:=0
 for row,b in em {
  if len(row)!=n {return bad}
  for cost,j in row {
   if !valid(cost) && cost!=POS_INF {return bad}
   if b==0 {w[j]=cost;continue}
   best:=POS_INF
   next[j]=false
   for i in 0..<n {
    if v[i]==POS_INF || a[i][j]==POS_INF {continue}
    ops+=1
    z:=v[i]+a[i][j]
    if z<best {best=z;back[b][j]=u8(i);next[j]=ties[i]}
    else if z==best {next[j]=true}
   }
   w[j]=POS_INF if best==POS_INF || cost==POS_INF else best+cost
  }
  v=w
  ties=next
 }
 best,j,mask,tie:=POS_INF,0,u64(0),false
 for i in 0..<n {
  if v[i]==POS_INF {continue}
  if v[i]<best {best=v[i];mask=0;j=i;tie=ties[i]}
  if v[i]==best {mask|=1<<uint(i)}
 }
 st:=choice(mask)
 if mask!=0 {
  if tie {st=ST_CONTESTED_TIE}
  for b:=t-1;b>=0;b-=1 {path[b]=u8(j);j=int(back[b][j])}
 }
 return seal(prev,VITERBI_MIN,st,best,mask,n=n,t=t,ops=ops)
}

star :: proc(m:Rows,out:^Matrix,low:bool,prev:Receipt)->Receipt {
 inf:=POS_INF if low else NEG_INF
 org:=KLEENE_MIN if low else KLEENE_MAX
 a:Matrix
 if !load(m,inf,&a) {return seal(prev,org,ST_REFUSED_INVALID)}
 n,ops,mask:=len(m),0,u64(0)
 for s in 0..<n {
  v:Vec
  for i in 0..<n {v[i]=inf}
  v[s]=0
  for t in 1..=n {
   w:=v
   for i in 0..<n {
    if v[i]==inf {continue}
    for j in 0..<n {
     if a[i][j]==inf {continue}
     ops+=1
     z:=v[i]+a[i][j]
     w[j]=min(w[j],z) if low else max(w[j],z)
    }
   }
   if t==n {
    if w[s]!=0 {mask|=1<<uint(s)}
   } else {v=w}
  }
  out[s]=v
 }
 st:=ST_KLEENE_EXACT
 if mask!=0 {st=ST_NEGATIVE_CYCLE_COST if low else ST_POSITIVE_CYCLE_WIREHEAD}
 return seal(prev,org,st,checksum(out,n),mask,n=n,ops=ops)
}
kleene_star_max_plus_checked :: proc(m:Rows,out:^Matrix,prev:=Receipt{})->Receipt {return star(m,out,false,prev)}
kleene_star_min_plus_checked :: proc(m:Rows,out:^Matrix,prev:=Receipt{})->Receipt {return star(m,out,true,prev)}

karp_max_cycle_mean_exact :: proc(m:Rows,prev:=Receipt{})->Receipt {
 a:Matrix
 if !load(m,NEG_INF,&a) {return seal(prev,KARP_EIG,ST_REFUSED_INVALID)}
 f:[MAX_STATES+1]Vec
 n,ops:=len(m),0
 for t in 1..=n {
  for j in 0..<n {
   f[t][j]=NEG_INF
   for i in 0..<n {
    if a[i][j]!=NEG_INF && f[t-1][i]!=NEG_INF {
     f[t][j]=max(f[t][j],f[t-1][i]+a[i][j])
     ops+=1
    }
   }
  }
 }
 p,q:=NEG_INF,i64(1)
 for j in 0..<n {
  if f[n][j]==NEG_INF {continue}
  r,b:=POS_INF,i64(1)
  for t in 0..<n {
   if f[t][j]==NEG_INF {continue}
   x,y:=f[n][j]-f[t][j],i64(n-t)
   if rat_lt(x,y,r,b) {r,b=x,y}
  }
  if rat_gt(r,b,p,q) {p,q=r,b}
 }
 if p==NEG_INF {return seal(prev,KARP_EIG,ST_ACYCLIC_NO_CYCLE,n=n,ops=ops)}
 g:=gcd_sub(abs(p),q)
 r:=div_exact_pos(abs(p),g)
 if p<0 {r= -r}
 return seal(prev,KARP_EIG,ST_POSITIVE_CYCLE_WIREHEAD if p>0 else ST_OK,r,u64(div_exact_pos(q,g)),n=n,ops=ops)
}
