package forage

separates :: proc(f:^Frame,ids:[]int,count:int,include_masked:bool)->bool {
 for i in 0..<count {
  if !include_masked&&f.quar[i] {continue}
  reference:=f.pred[i][ids[0]]
  for h in ids[1:] {if f.pred[i][h]!=reference {return true}}
 }
 return false
}

value :: proc(f:^Frame,i:int)->int{
 a:=f.last[i]
 return median3(a[0],a[1],a[2]) if f.visits[i]>=3 else a[2]
}
refresh :: proc(f:^Frame,pool:[]Probe_Coord,n:int,o:Options){
 f.loss,f.hits,f.active={},{},{}
 quiet:=0
 for p,i in pool {
  if !f.quar[i]&&f.visits[i]>0&&f.storm[p.ctx&15]<2 {quiet+=1}
 }
 f.coords=0
 for p,i in pool {
  if f.quar[i]||f.visits[i]==0 {continue}
  if quiet>=4&&f.storm[p.ctx&15]>=2 {f.flags|=8;continue}
  f.coords+=1
  y:=value(f,i)
  for v,h in f.pred[i][:n] {
   if v==y {f.hits[h]+=1;f.active[h]+=int(v!=0)}
   else {f.loss[h]+=min(12,abs(y-v))}
  }
 }
 f.total,f.best,f.second=compute_hyp_weights_q16(f.loss[:n],o.pen_q12,false,f.ws[:n])
}
verify_winner_v3 :: proc(f:^Frame,pool:[]Probe_Coord,o:Options)->(bool,int,int){
 b:=f.best
 if !o.noisy {return f.loss[b]==0&&f.coords>=o.min_clean_coords&&f.active[b]>0,f.active[b],0}
 signal:=0
 w,l,e,z,a,u,v:=0,0,0,0,0,0,0
 veto:=false
 quiet:=0
 for p,i in pool {if f.visits[i]>0&&!f.quar[i]&&f.storm[p.ctx&15]<2 {quiet+=1}}
 for p,i in pool {
  if f.visits[i]==0||f.quar[i]||quiet>=4&&f.storm[p.ctx&15]>=2 {continue}
  y:=value(f,i)
  x:=f.pred[i][b]
  signal=max(signal,abs(x))
  d:=abs(x-y)
  a+=int(x!=0)
  if x==0&&f.visits[i]>=3&&d>8&&d<24&&f.storm[p.ctx&15]<2 {veto=true}
  u+=int(d<=4);v+=int(d<=8)
  e+=min(12,d);z+=min(12,abs(y))
  if f.second>=0 {r:=abs(y-f.pred[i][f.second]);w+=int(d<r);l+=int(d>r)}
 }
 k:=f.coords
 return signal>2&&!veto&&k>=4&&a>=2&&(f.second<0||w>=l+3||w>=2&&l==0)&&(z>0&&2*e<=z||2*u>k)&&2*v>k,a,v
}

challenge :: proc(f:^Frame,pool:[]Probe_Coord,o:Options,n,selected,score:int,multi:bool)->int{
 pick:=selected
 seen,neg,mag,alt:=0,false,-1,-1
 for p,i in pool {
  if f.visits[i]>0 {seen+=1;neg=neg||p.x0<0;continue}
  if f.quar[i]||f.storm[p.ctx&15]>=2 {continue}
  if abs(f.pred[i][f.best])>mag {mag=abs(f.pred[i][f.best]);pick=i}
  if p.x0<0&&(alt<0||p.x0<pool[alt].x0||p.x0==pool[alt].x0&&abs(int(p.x1))>abs(int(pool[alt].x1))) {alt=i}
 }
 if seen<3||f.visits[selected]==0&&score!=0 {pick=selected}
 if multi&&seen>=3&&seen<=4&&!neg&&alt>=0 {pick=alt}
 if o.allow_quarantine {
  for j in f.trace[:f.spent] {
   if f.quar[j]||f.visits[j]<3||f.visits[j]>=5 {continue}
   lo,hi:=1<<60,-1<<60
   for t,k in f.trace[:f.spent] {if t==j {lo=min(lo,f.observations[k]);hi=max(hi,f.observations[k])}}
   far:=true
   for y in f.pred[j][:n] {if abs(y-value(f,j))<24 {far=false}}
   if hi-lo>=24&&far {return j}
  }
 }
 return pick
}
finish :: proc(f:^Frame,prev:Receipt,st:int,d:=0)->Receipt{
 win:=f.best if st==1 else -1
 return seal(prev,FORAGE_SESSION,st,win,d,f.spent,f.cost,f.flags,f.qcount,f.active[f.best],f.spent)
}
run_forage_session_v3 :: proc(f:^Frame,H:[]Law_Hyp,P:[]Probe_Coord,q:[]bool,o:Options,read:Oracle,prev:=Receipt{},ticket:=Ticket{ATTENTION,BELNAP_UNKNOWN})->Receipt{
 f.state={}
 n:=len(H)
 if n<1||n>64||len(P)==0||len(P)>128||len(q)!=len(P)||o.budget<=0||o.budget>128||o.min_clean_coords<1||o.quar_thresh<2||o.pen_q12<=0||o.pen_q12>65536||read==nil||ticket.source<0||ticket.source>4||ticket.tag!=0&&ticket.tag!=3 {return finish(f,prev,6)}
 for h in H {
  atoms:=[2]Atom{h.a,h.b};for a in atoms {for k in a {if k< -1000000||k>1000000 {return finish(f,prev,6)}};if a[0]<0||a[0]>2 {return finish(f,prev,6)}}
 }
 multi:=false
 for p,i in P {
  if p.cost<1 {return finish(f,prev,6)}
  for t in P[:i] {if t.x0==p.x0&&t.x1==p.x1&&t.ctx==p.ctx {return finish(f,prev,6)}}
  multi=multi||p.ctx!=P[0].ctx
  f.quar[i]=q[i];f.qcount+=int(q[i])
  for h,j in H {f.pred[i][j]=eval_hyp(h,p.x0,p.x1,p.ctx)}
 }
 f.flags=int(o.noisy)*5+int(o.use_costs)*2
 burst:=-1
 misses:[128]int
 fails:=0
 refresh(f,P,n,o)
 for s in 0..<o.budget {
  if 2*f.qcount>=len(P){return finish(f,prev,5)}
  ids:[dynamic;64]int
  for h in 0..<n {if (o.noisy&&f.ws[h]>=4096)||(!o.noisy&&f.loss[h]==0){append(&ids,h)}}
  if len(ids)>1&&!separates(f,ids[:],len(P),false) {
   return finish(f,prev,5 if separates(f,ids[:],len(P),true) else 3)
  }
  if o.min_clean_coords==1&&!o.noisy {
   f.total,f.best,f.second=compute_hyp_weights_q16(f.loss[:n],o.pen_q12,true,f.ws[:n])
   if f.total==0{return finish(f,prev,4)}
  }
  i:=burst
  b,r:=f.best,f.second
  if !o.noisy&&o.allow_quarantine&&f.active[b]>0 {
   for j in f.trace[:s] {if f.marked[j]&&!f.quar[j]&&f.visits[j]<o.quar_thresh {i=j;break}}
  }
  if i<0 {
   confirm:=n==1||!o.noisy&&(len(ids)==1||f.active[b]==0&&(r<0||f.ws[b]>=4*f.ws[r]))
   score:int
   i,score=pick_probe_v3(f,P,n,o,confirm)
   if i<0||score==0&&!confirm&&f.qcount>0 {return finish(f,prev,5)}
   if o.noisy {i=challenge(f,P,o,n,i,score,multi);burst=i}
  }
  p:=P[i]
  y:=int(read(i,s,p))
  f.trace[s],f.observations[s]=i,y
  f.spent+=1;f.cost+=int(p.cost)
  flicker:=f.visits[i]>0&&f.last[i][2]!=y
  f.streak[i]=1 if flicker else f.streak[i]+1
  f.visits[i]+=1
  f.last[i]=[3]int{f.last[i][1],f.last[i][2],y}
  match,far,support:=false,true,false
  for x,h in f.pred[i][:n] {
   support=support||f.active[h]>0
   if f.ws[h]>=4096 {match=match||x==y;far=far&&abs(value(f,i)-x)>=10}
  }
  if !match {fails+=int(misses[i]==0);misses[i]+=1}
  if o.noisy {
   a:=f.last[i]
   if f.visits[i]==3&&far&&max(a[0],a[1],y)-min(a[0],a[1],y)>=24 {f.storm[p.ctx&15]+=1}
   if f.visits[i]>=3&&!(o.allow_quarantine&&f.streak[i]==3&&!match&&f.visits[i]<4){burst=-1}
   if o.allow_quarantine&&f.streak[i]>=4&&!match&&2*(f.qcount+1)<len(P){f.quar[i]=true;f.qcount+=1;burst=-1}
  } else if o.allow_quarantine {
   f.marked[i]=!match
   if flicker||!match&&misses[i]>=o.quar_thresh&&support {f.quar[i]=true;f.qcount+=1}
  }
  refresh(f,P,n,o)
  b=f.best
  if !o.noisy&&o.allow_quarantine&&f.active[b]>0&&f.hits[b]>=2&&f.hits[b]+1==f.coords {
   for j in f.trace[:f.spent] {
    if !f.quar[j]&&f.pred[j][b]!=f.last[j][2] {
     if f.visits[j]>=o.quar_thresh {f.quar[j]=true;f.qcount+=1;refresh(f,P,n,o)}
     else {f.marked[j]=true}
     break
    }
   }
  }
  ok,active,in8:=verify_winner_v3(f,P,o)
  b,r=f.best,f.second
  if o.noisy {
   if ok&&burst<0&&f.coords>=(6 if multi else 4)&&(r<0||f.ws[b]>=16*f.ws[r]) {f.active[b]=active;return finish(f,prev,1,f.coords)}
  } else {
   viable,any,queued:=0,false,false
   for h in 0..<n {viable+=int(f.loss[h]==0);any=any||f.active[h]>0}
   for j in f.trace[:f.spent] {queued=queued||f.marked[j]&&!f.quar[j]&&f.visits[j]<o.quar_thresh}
   if viable==1&&!queued&&ok{return finish(f,prev,1,f.coords)}
   if viable==0&&fails>=4&&!any {return finish(f,prev,4,fails)}
   if n==1&&f.coords-f.hits[0]>=2&&!queued {return finish(f,prev,4,f.coords)}
  }
  if f.spent==o.budget {
   if 2*f.qcount>=len(P){return finish(f,prev,5)}
   if ok&&(r<0||f.ws[b]>=8*f.ws[r]) {f.active[b]=active;return finish(f,prev,1,f.coords)}
   if !o.noisy&&f.active[b]==0&&f.hits[b]>0 {return finish(f,prev,2,f.coords)}
   count:=in8
   unsupported:=true
   if !o.noisy {
    for a in f.active[:n] {if a>0 {unsupported=false}}
    for j in 0..<len(P) {if f.visits[j]>0&&!f.quar[j]&&abs(f.last[j][2]-f.pred[j][b])<=8 {count+=1}}
   }
   if f.coords>=3&&2*count<=f.coords||!o.noisy&&f.loss[b]>0&&unsupported {return finish(f,prev,4,f.coords)}
  }
 }
 return finish(f,prev,2,f.coords)
}





