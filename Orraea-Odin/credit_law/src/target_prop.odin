package credit

rot :: proc(x,n:int)->int{
 r:=uint(n&7)
 return (x<<r|x>>(8-r))&255
}
odd_inv :: proc(m:int)->int{
 table:=[8]int{1,171,205,183,57,163,197,239}
 if m<1||m>15||m&1==0 {return 0}
 return table[m>>1]
}
rev_stage_fwd :: proc(s:Rev_Stage,x:int)->int{
 switch s[0] {
 case STAGE_XOR_ADD:return ((x~s[1])+s[2])&255
 case STAGE_ROT_ADD:return (rot(x,s[1])+s[2])&255
 case STAGE_MUL_XOR:return ((x*s[1]+s[2])&255)~s[3]
 case STAGE_NIB_ADD:return (rot(x,4)+s[1])&255
 case STAGE_CLAMP:return max(0,x-s[1])
 }
 panic("invalid stage")
}
rev_stage_inv :: proc(s:Rev_Stage,y:int)->(bool,int){
 switch s[0] {
 case STAGE_XOR_ADD:return true,((y-s[2])&255)~s[1]
 case STAGE_ROT_ADD:return true,rot((y-s[2])&255,-s[1])
 case STAGE_MUL_XOR:
  k:=odd_inv(s[1])
  return k!=0,((y~s[3])-s[2])*k&255
 case STAGE_NIB_ADD:return true,rot((y-s[1])&255,4)
 case STAGE_CLAMP:if y>0&&y+s[1]<=255 {return true,y+s[1]}
 }
 return false,0
}
eval_pipeline :: proc(stages:[]Rev_Stage,x:int)->int{
 y:=x
 for s in stages {y=rev_stage_fwd(s,y)}
 return y
}
histogram_mode_vote :: proc(keys:[]int)->(bool,int,int,int){
 bins:[256]int
 for x in keys {bins[x]+=1}
 k,a,b:=0,0,0
 for n,i in bins {
  if n>a {b=a;a=n;k=i} else if n>b {b=n}
 }
 return len(keys)>=8&&a>=(len(keys)>>1)+2&&a>=b*4,k,a,b
}
fields :: proc(s:Rev_Stage)->[2]int{
 switch s[0] {
 case 0:return {2,1}
 case 1:return {2,0}
 case 2:return {3,2}
 }
 return {1,0}
}
infer :: proc(s:Rev_Stage,f,x,y:int)->int{
 switch s[0] {
 case 0:return (y-(x~s[1]))&255 if f==2 else ((y-s[2])&255)~x
 case 1:return (y-rot(x,s[1]))&255
 case 2:return y~((x*s[1]+s[2])&255) if f==3 else ((y~s[3])-x*s[1])&255
 case 3:return (y-rot(x,4))&255
 }
 return x-y
}
rev_stage_vote_local_repair :: proc(s:Rev_Stage,x,y:[]int)->(bool,Rev_Stage,int){
 assert(len(x)==len(y)&&len(x)<=256)
 best:=s
 votes:=0
 keys:[256]int
 for f in fields(s) {
  if f==0 {continue}
  n:=0
  for a,i in x {
   if s[0]==4&&(y[i]==0||a<y[i]) {continue}
   keys[n]=infer(s,f,a,y[i])
   n+=1
  }
  ok,k,count,_:=histogram_mode_vote(keys[:n])
  if !ok {continue}
  q:=s
  q[f]=k
  if s[0]==4 {
   count=0
   for a,i in x {if rev_stage_fwd(q,a)==y[i] {count+=1}}
   if count*4<3*len(x) {continue}
  }
  if count>votes {votes=count;best=q}
 }
 return votes>0,best,votes
}
mismatches :: proc(p:[]Rev_Stage,x,y:[]int)->int{
 n:=0
 for a,i in x {if eval_pipeline(p,a)!=y[i] {n+=1}}
 return n
}
strict_reversible_target_prop :: proc(p:[]Rev_Stage,x,y:[]int,prev:Receipt={})->Receipt{
 return propagate(p,x,y,prev,true)
}
selective_target_prop_localize_and_repair :: proc(p:[]Rev_Stage,x,y:[]int,prev:Receipt={})->Receipt{
 return propagate(p,x,y,prev,false)
}
propagate :: proc(p:[]Rev_Stage,x,y:[]int,prev:Receipt,strict:bool)->Receipt{
 n,l:=len(x),len(p)
 assert(n==len(y)&&n<=256&&l<=6&&l>0)
 clamp:=false
 for s,i in p {
  if s[0]==4 {clamp=true}
  if strict&&clamp||s[0]==2&&odd_inv(s[1])==0 {
   return seal(prev,BOUNDARY_REFUSAL,6,2,REFUSED_NON_INVERT,i,0,0,0,0,0)
  }
 }
 org:=HYBRID_CLAMP_TP if clamp else REV_TARGET_PROP
 u,t:[7][256]int
 valid:[7][256]bool
 active,err:=0,0
 for a,i in x {
  u[0][i]=a
  t[l][i]=y[i]
  valid[l][i]=true
  for s,j in p {u[j+1][i]=rev_stage_fwd(s,u[j][i])}
  if u[l][i]!=y[i] {err+=1}
  for j:=l-1;j>=0;j-=1 {
   if !valid[j+1][i] {break}
   valid[j][i],t[j][i]=rev_stage_inv(p[j],t[j+1][i])
  }
  if valid[0][i] {active+=1}
 }
 if clamp&&active<8 {return seal(prev,org,8,0,REFUSED_SATURATED,255,0,active,err,err,n*l)}
 if err==0&&n>=8 {return seal(prev,org,0,1,OK_NO_FAULT,255,0,active,0,0,n*l)}
 a,b:[256]int
 best,mask,idx:=0,0,0
 patch:Rev_Stage
 for s,j in p {
  count:=0
  for i in 0..<n {
   if valid[j+1][i] {a[count],b[count]=u[j][i],t[j+1][i];count+=1}
  }
  ok,q,votes:=rev_stage_vote_local_repair(s,a[:count],b[:count])
  if !ok||q==s||votes<best {continue}
  if votes>best {mask=0;idx=j;patch=q;best=votes}
  mask|=1<<uint(j)
 }
 if mask==0 {return seal(prev,org,0,0,OK_NO_FAULT,255,0,active,err,err,n*l)}
 if pop(mask)>1 {return seal(prev,org,5,3,OK_CONTESTED,255,0,mask,err,err,n*l)}
 old:=p[idx]
 p[idx]=patch
 after:=mismatches(p,x,y)
 if after>=err {p[idx]=old;return seal(prev,org,0,0,OK_NO_FAULT,255,0,active,err,err,n*l)}
 key:=0
 for val,i in patch {if old[i]!=val {key=val}}
 return seal(prev,org,1,1,OK_REPAIRED,idx,key,best,err,after,n*l)
}
