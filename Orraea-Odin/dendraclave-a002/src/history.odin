package dendraclave

Law :: [16]u8
Ball :: [14]Law
Chronicle :: struct {parent,choice:[128]u8, root:u8}
Session :: struct {
 archive:[8]Law,
 log:[64][2]u8,
 active,count,length:i32,
}
#assert(size_of(Session)+size_of(Chronicle)+size_of(Ball)+size_of(Basis)+16384+8192<65536)

valid :: proc "contextless" (x:i32)->bool {return x>=0 && x<16}

@(export)
footprint :: proc "c" ()->i32 {
 return size_of(Session)+size_of(Chronicle)+size_of(Ball)+size_of(Basis)
}

@(export)
observe :: proc "c" (p:^Session,x,y:i32)->Verdict {
 if !valid(x) || !valid(y) {return .REFUTED}
 if p.length>=64 {return .UNRESOLVED_BUDGET}
 p.log[p.length]={u8(x),u8(y)}
 p.length+=1
 if p.count==0 {return .UNDERDETERMINED}
 if p.archive[p.active][x]!=u8(y) {return .REFUTED}
 return .IDENTIFIED
}

// Explicit request to fit a new public persistence window. Never called inside observe.
@(export)
commit_frame :: proc "c" (p:^Session,start:i32)->Verdict {
 if start<0 || start>=p.length {return .UNRESOLVED_BUDGET}
 b:Basis
 for i:=start;i<p.length;i+=1 {
  xy:=p.log[i]
  if reduce(&b,lift(i32(xy[0]),4,0),i32(xy[1]),true)!=0 {return .REFUTED}
 }
 if b.rank<5 {return .UNDERDETERMINED}
 table:Law
 for i:=i32(0);i<16;i+=1 {table[i]=u8(reduce(&b,lift(i,4,0),0,false))}
 for i:=i32(0);i<p.count;i+=1 {
  if p.archive[i]==table {p.active=i;return .IDENTIFIED}
 }
 if p.count>=8 {return .UNRESOLVED_BUDGET}
 p.archive[p.count]=table;p.active=p.count;p.count+=1
 return .IDENTIFIED
}

@(export)
inspect :: proc "c" (p:^Session,out:[^]i32)->i32 {
 out[0]=p.count;out[1]=p.active;out[2]=p.length
 for i:=i32(0);i<p.count;i+=1 {
  for j:=i32(0);j<16;j+=1 {out[3+(i<<4)+j]=i32(p.archive[i][j])}
 }
 for i:=i32(0);i<p.length;i+=1 {out[131+i]=i32(p.log[i][0])|(i32(p.log[i][1])<<4)}
 return size_of(Session)
}

@(export)
compose :: proc "c" (maps,obs,out:[^]i32,n:i32)->Verdict {
 if n<1 || n>16 {return .UNRESOLVED_BUDGET}
 ball:Ball
 for i:=i32(0);i<32;i+=1 {
  if !valid(maps[i]) {return .REFUTED}
  ball[i>>4][i&15]=u8(maps[i])
 }
 for j:=2;j<14;j+=1 {
  for x:=0;x<16;x+=1 {ball[j][x]=ball[j&1][ball[(j-2)>>1][x]]}
 }
 live:=i32(16383)
 unique,tests,reads:i32
 for x:=i32(0);x<n;x+=1 {
  if !valid(obs[x]) {return .REFUTED}
  reads+=1
  for j:=u32(0);j<14;j+=1 {
   if live&(1<<j)==0 {continue}
   tests+=1
   if i32(ball[j][x])!=obs[x] {live&=~(1<<j)}
  }
  unique=0
  for j:=u32(0);j<14;j+=1 {
   if live&(1<<j)==0 {continue}
   dup:=false
   for k:=u32(0);k<j;k+=1 {
    if live&(1<<k)!=0 && ball[j]==ball[k] {dup=true;break}
   }
   if !dup {unique+=1}
  }
  if unique<=1 {break}
 }
 out[0]=live;out[1]=tests;out[2]=reads;out[3]=size_of(Ball)
 if live==0 {return .REFUTED}
 if unique>1 {return .UNDERDETERMINED}
 for j:=u32(0);j<14;j+=1 {
  if live&(1<<j)!=0 {
   for x:=0;x<16;x+=1 {out[4+x]=i32(ball[j][x])}
   break
  }
 }
 if live&(live-1)!=0 {return .EQUIVALENT}
 return .IDENTIFIED
}

@(export)
fiber :: proc "c" (maps:[^]i32,k,y:i32,out:[^]i32)->Verdict {
 if k<1 || k>2 {return .UNRESOLVED_BUDGET}
 if !valid(y) {return .REFUTED}
 states,events:i32
 for i:=i32(0);i<(k<<4);i+=1 {
  if !valid(maps[i]) {return .REFUTED}
  if maps[i]==y {states|=1<<u32(i&15);events|=1<<u32(i>>4)}
 }
 out[0]=states;out[1]=events
 if states==0 {return .REFUTED}
 if states&(states-1)!=0 {return .UNDERDETERMINED}
 return .IDENTIFIED
}

// Infer event from observed endpoints only. Reject collisions.
@(export)
archive :: proc "c" (maps,parents,states,out:[^]i32)->Verdict {
 inv:[2]Law
 log:Chronicle
 if !valid(states[0]) {return .REFUTED}
 log.root=u8(states[0])
 for j:=i32(0);j<2;j+=1 {
  seen:i32
  for x:=i32(0);x<16;x+=1 {
   y:=maps[(j<<4)+x]
   if !valid(y) || seen&(1<<u32(y))!=0 {return .REFUTED}
   seen|=1<<u32(y);inv[j][y]=u8(x)
  }
 }
 for i:=i32(0);i<128;i+=1 {
  parent:=parents[i]
  if parent<0 || parent>i || !valid(states[i+1]) {return .REFUTED}
  x,y:=states[parent],states[i+1]
  a,b:=maps[x]==y,maps[16+x]==y
  if a && b {return .UNDERDETERMINED}
  if !a && !b {return .REFUTED}
  log.parent[i]=u8(parent);log.choice[i]=u8(b)
 }
 out[0]=i32(log.root)
 for i:=0;i<128;i+=1 {
  p,j:=log.parent[i],log.choice[i]
  out[i+1]=maps[(int(j)<<4)+int(out[p])]
  out[129+i]=i32(inv[j][out[i+1]])
  out[257+i]=i32(j);out[385+i]=i32(p)
 }
 out[513]=size_of(Chronicle)+size_of(inv)+32
 return .IDENTIFIED
}
