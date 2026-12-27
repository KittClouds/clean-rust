package dendraclave

Verdict :: enum i32 {IDENTIFIED,EQUIVALENT,UNDERDETERMINED,REFUTED,UNRESOLVED_BUDGET}
Basis :: struct {rows:[37]u64, values:[37]i32, rank,work:i32}

lift :: proc "contextless" (x,d,quad:i32)->u64 {
 z:=(u64(x)<<1)|1
 if quad==1 {
  k:=u32(d+1)
  for j:=u32(1);j<u32(d);j+=1 {
   for i:=u32(0);i<j;i+=1 {
    z|=u64((x>>i)&(x>>j)&1)<<k
    k+=1
   }
  }
 }
 return z
}

reduce :: proc "contextless" (p:^Basis,z:u64,y:i32,learn:bool)->i32 {
 row,v:=z,y
 for i:=u32(0);i<37;i+=1 {
  if row&(u64(1)<<i)==0 {continue}
  p.work+=1
  if p.rows[i]==0 {
   if !learn {return -1}
   p.rows[i]=row;p.values[i]=v;p.rank+=1
   return 0
  }
  row~=p.rows[i];v~=p.values[i]
 }
 return v
}

@(export)
fit :: proc "c" (d,quad,bij,n,t:i32,x,y,q,out:[^]i32)->Verdict {
 if d<1 || d>16 || quad<0 || quad>1 || quad==1 && d>8 || bij<0 || bij>1 || bij==1 && (quad!=0 || d!=1) || n<1 || n>64 || t<0 || t>256 {return .UNRESOLVED_BUDGET}
 cap:=i32(1)<<u32(d)
 p:Basis
 width:=d+1
 if quad==1 {width+=((d*(d-1))>>1)}
 if bij==1 {_=reduce(&p,2,1,true)}
 for i:=i32(0);i<n;i+=1 {
  if x[i]<0 || x[i]>=cap || y[i]<0 || y[i]>=cap {return .REFUTED}
  if reduce(&p,lift(x[i],d,quad),y[i],true)!=0 {return .REFUTED}
 }
 out[0]=p.rank;out[1]=p.work
 for i:=i32(0);i<t;i+=1 {
  if q[i]<0 || q[i]>=cap {return .REFUTED}
  out[2+i]=reduce(&p,lift(q[i],d,quad),0,false)
 }
 if p.rank<width {return .UNDERDETERMINED}
 return .IDENTIFIED
}

image :: proc "contextless" (m,x:i32)->i32 {return (m>>u32(x<<1))&3}

@(export)
court :: proc "c" (n,budget:i32,x,y,session,out:[^]i32)->Verdict {
 for i:=0;i<310;i+=1 {out[i]=0}
 if n<2 || n>8 || budget<276 {return .UNRESOLVED_BUDGET}
 // All permutations of four points are invertible affine maps in two dimensions.
 maps:[24]i32
 count:i32
 for m:=i32(0);m<256;m+=1 {
  bits:i32
  for j:=i32(0);j<4;j+=1 {bits|=1<<u32(image(m,j))}
  if bits==15 {maps[count]=m;count+=1}
 }
 for i:=i32(0);i<n;i+=1 {
  if x[i]<0 || x[i]>3 || y[i]<0 || y[i]>3 || session[i]<0 || session[i]>=8 {return .REFUTED}
 }
 tested,live,signature:i32
 same:=true
 images:[8][4]i32
 for i:=i32(0);i<24;i+=1 {
  for j:=i+1;j<24;j+=1 {
   if tested>=budget {return .UNRESOLVED_BUDGET}
   tested+=1
   a,b:=maps[i],maps[j]
   allow:[8]i32
   used:i32
   ok:=true
   for e:=i32(0);e<n;e+=1 {
    s:=session[e]
    if used&(1<<u32(s))==0 {used|=1<<u32(s);allow[s]=3}
    if image(a,x[e])!=y[e] {allow[s]&=2}
    if image(b,x[e])!=y[e] {allow[s]&=1}
    if allow[s]==0 {ok=false;break}
   }
   if !ok {continue}
   // A session can use one map iff a different session can witness the other.
   legal:[8]i32
   any_pair:=false
   for s:=0;s<8;s+=1 {
    for t:=0;t<8;t+=1 {
     if s!=t && allow[s]&1!=0 && allow[t]&2!=0 {
      legal[s]|=1;legal[t]|=2;any_pair=true
     }
    }
   }
   if !any_pair {continue}
   sig:i32
   for v:=i32(0);v<4;v+=1 {
    u,w:=image(a,v),image(b,v)
    sig|=(min(u,w)+(max(u,w)<<2))<<u32(v<<2)
    for s:=0;s<8;s+=1 {
     if legal[s]&1!=0 {images[s][v]|=1<<u32(u)}
     if legal[s]&2!=0 {images[s][v]|=1<<u32(w)}
    }
   }
   if live==0 {signature=sig}
   if sig!=signature {same=false}
   out[34+live]=a|(b<<8);live+=1
  }
 }
 out[0]=live;out[1]=tested
 for s:=0;s<8;s+=1 {for v:=0;v<4;v+=1 {out[2+(s<<2)+v]=images[s][v]}}
 if live==0 {return .REFUTED}
 if live==1 {return .IDENTIFIED}
 if same {return .EQUIVALENT}
 return .UNDERDETERMINED
}
