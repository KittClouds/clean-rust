package synapse

winners :: proc(scores:[]int,k:int)->(u64,int){
 mask:u64
 kth:=0
 for _ in 0..<k {
  top:=-1
  for s,i in scores {
   if mask&(u64(1)<<uint(i))==0&&(top<0||s>scores[top]){top=i}
  }
  kth=top;mask|=u64(1)<<uint(top)
 }
 return mask,kth
}
moe_route_topk_certified :: proc(rows:[]Dyadic2_BP,k:int,x:[]int,w:=8)->Receipt{
 if k<1||k>len(rows)||len(rows)>64{return seal(2,5)}
 bp,st:=encode_int_bitplanes_checked(x,w)
 if st!=0{return seal(2,st)}
 low,high,s,neg,pos:[64]int
 for d,i in rows {
  if !valid(d,len(x)){return seal(2,5)}
  neg[i],pos[i]=bounds(d)
 }
 dropped:u64
 used:=0
 for j:=w-1;j>=0;j-=1 {
  for d,i in rows {
   if dropped&(u64(1)<<uint(i))!=0{continue}
   used+=1
   v:=dot_plane_dyadic2(d,bp.p[j])
   s[i]+=(-v if j==w-1 else v)<<uint(j)
   low[i]=s[i]-((neg[i]<<uint(j))-neg[i])
   high[i]=s[i]+((pos[i]<<uint(j))-pos[i])
  }
  mask,last:=winners(low[:len(rows)],k)
  done:=true
  for _,i in rows {
   bit:=u64(1)<<uint(i)
   if mask&bit!=0 {continue}
   if high[i]<low[last]||high[i]==low[last]&&i>last {dropped|=bit}
   else {done=false}
  }
  if done {return seal(2,0,int(mask),dropped,used,len(rows)*w,k,w,used)}
 }
 return seal(2,5)
}
moe_eval_certified :: proc(rows:[]Dyadic2_BP,experts:[]Bank,k:int,x:[]int,w:=8)->Receipt{
 if len(rows)!=len(experts){return seal(2,5)}
 r:=moe_route_topk_certified(rows,k,x,w)
 if r.status_u8!=0{return r}
 y:=0
 for _,i in experts {
  if r.result_u64&(u64(1)<<uint(i))!=0 {
   a:=eval_layer_certified_checked(experts[i][:],x,w)
   if a.status_u8!=0{return a}
   y+=int(a.result_u64)
  }
 }
 return seal(2,0,y,r.result_u64,int(r.metric_a_i64),int(r.metric_b_i64),k,w)
}
moe_route_interval_audit :: proc(rows:[]Dyadic2_BP,k:int,l,h:[]int)->Receipt{
 if st:=box(l,h);st!=0{return seal(2,st)}
 if k<1||k>len(rows)||len(rows)>64{return seal(2,5)}
 low,high:[64]int
 for d,i in rows {
  if !valid(d,len(l)){return seal(2,5)}
  low[i],high[i]=dot_interval_exact(d,l,h)
 }
 mask,last:=winners(low[:len(rows)],k)
 overlap:u64
 for _,i in rows {
  bit:=u64(1)<<uint(i)
  if mask&bit==0&&high[i]>=low[last]{overlap|=bit}
 }
 return seal(2,2 if overlap!=0 else 0,int(mask),overlap)
}
