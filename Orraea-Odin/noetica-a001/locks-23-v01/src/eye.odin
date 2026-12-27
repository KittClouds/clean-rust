package eye

Status :: enum i32 {IDENTIFIED,EQUIVALENT,IMPOSSIBLE_UNDER_SCAR,REFUTED,ECONOMICALLY_DECLINED,UNRESOLVED_BUDGET}

@(export)
objective :: proc "c" (h, ones, penalty:i64)->i64 {
 if h<1 || h>1024 || ones<0 || ones>h || penalty<0 || penalty>1<<40 {return min(i64)}
 return ((ones*(h-ones))<<10) - ((h*h)<<1)*penalty
}

@(export)
pulse :: proc "c" (h,ones,l,b,rho,z,t,price,mode:i64)->i64 {
 if h<1 || h>1024 || ones<=0 || ones>=h || l<1 || l>64 || b<1 || b>128 || rho<0 || rho>64 || z<0 || z>=b || t<1 || t>64 || price<0 || price>1000000 || mode<0 || mode>2 {return -5}
 best:i64
 chosen:=i64(-2)
 for a:=i64(1);a<=l;a+=1 {
  if mode==2 && a!=l {continue}
  w:=z+a
  if w<l || w>=b || w>t*rho {continue}
  s:=w
  if mode!=0 {
   s=0
   for j:=i64(0);j<t;j+=1 {
    w=max(0,w-rho)
    s+=w
   }
  }
  if chosen== -2 {chosen= -4}
  score:=objective(h,ones,a*price+s)
  if score>best {best=score;chosen=a}
 }
 return chosen
}

parity :: proc "contextless" (x:i32)->i32 {
 a:=x ~ (x>>4)
 a=a ~ (a>>2)
 return (a ~ (a>>1)) & 1
}

Court :: struct {
 weights,active,coeff,keys,seen:[256]i32,
}
#assert(size_of(Court)+8192<=65536)

@(export)
spectrum :: proc "c" (m,bias:[^]i32,h:i32,out:[^]i32)->i32 {
 if h<2 || h>256 {return -1}
 c:Court
 a,k,updates,work:i32
 for i:=i32(0);i<h;i+=1 {
  if m[i]<0 || m[i]>255 || bias[i]<0 || bias[i]>1 {return -1}
  c.weights[m[i]]+=1-(bias[i]<<1)
 }
 for i:=i32(0);i<256;i+=1 {
  if c.weights[i]!=0 {c.active[a]=i;a+=1}
 }
 dc:=h*h
 fallback:=false
 for i:=i32(0);i<a;i+=1 {
  x:=c.active[i]
  dc-=c.weights[x]*c.weights[x]
  work+=1
  for j:=i32(0);j<i;j+=1 {
   y:=c.active[j]
   slot:=(x~y)&255
   if c.seen[slot]==0 {
    c.seen[slot]=1;c.keys[k]=slot;k+=1
   }
   c.coeff[slot]-=2*c.weights[x]*c.weights[y]
   updates+=1
   if k>=min(a,2) {fallback=true;break}
  }
  if fallback {break}
 }
 addr,terms,best:i32
 if !fallback {
  best=dc
  for i:=i32(0);i<k;i+=1 {
   u:=c.keys[i]
   work+=1
   if c.coeff[u]!=0 {
    terms+=1
    if c.coeff[u]<0 {addr=u & (-u)}
    best+=abs(c.coeff[u])
   }
  }
  if terms>1 {fallback=true}
 }
 scan:i32
 if fallback {
  best= -1
  for x:=i32(0);x<256;x+=1 {
   s:i32
   for j:=i32(0);j<a;j+=1 {
    u:=c.active[j]
    s+=c.weights[u]*(1-2*parity(u&x))
   }
   scan+=a+1
   d:=h*h-s*s
   if d>best {best=d;addr=x}
  }
 }
 out[0]=a;out[1]=k;out[2]=updates;out[3]=work;out[4]=scan
 out[5]=addr;out[6]=best;out[7]=i32(fallback);out[8]=terms
 // Independent diagnostic evaluations excluded from selector work.
 for x:=i32(0);x<256;x+=1 {
  ones,s:i32
  for i:=i32(0);i<h;i+=1 {ones+=parity(m[i]&x)~bias[i]}
  for j:=i32(0);j<a;j+=1 {
   u:=c.active[j]
   s+=c.weights[u]*(1-2*parity(u&x))
  }
  out[9+x]=4*ones*(h-ones)
  out[265+x]=h*h-s*s
 }
 return size_of(Court)
}

@(export)
infer :: proc "c" (bits,n,allowed,available,target,jitter:i32,masks,obs,out:[^]i32)->Status {
 if bits<1 || bits>8 || n<0 || n>16 || allowed<0 || allowed>available || available>16 || jitter<0 || jitter>n || target<0 || target>255 {return .UNRESOLVED_BUDGET}
 count:=i32(0)
 first:=i32(-1)
 varying,visible,possible:i32
 for x:=i32(0);x<(1<<u32(bits));x+=1 {
  errors:i32
  for i:=i32(0);i<n;i+=1 {
   if obs[i]<0 || obs[i]>1 || masks[i]<0 || masks[i]>255 {return .REFUTED}
   errors+=parity(masks[i]&x)~obs[i]
  }
  if errors>jitter {continue}
  if first<0 {first=x}
  count+=1
  varying|=first~x
  for j:=i32(0);j<available;j+=1 {
   d:=parity(masks[n+j]&(x~first))
   possible|=d
   if j<allowed {visible|=d}
  }
 }
 out[0]=count;out[1]= -1
 if count==0 {return .REFUTED}
 if varying&target==0 {out[1]=first&target;return .IDENTIFIED}
 if visible!=0 {return .UNRESOLVED_BUDGET}
 if possible!=0 {return .IMPOSSIBLE_UNDER_SCAR}
 return .EQUIVALENT
}
