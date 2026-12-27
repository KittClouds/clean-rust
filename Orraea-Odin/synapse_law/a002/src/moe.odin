package synapse_a002

winners :: proc(scores:[]int,k:int)->(u64,int){
 if k==2&&len(scores)>=2 {
  first,second:=0,1
  if scores[1]>scores[0] {first,second=1,0}
  for i:=2;i<len(scores);i+=1 {
   if scores[i]>scores[first] {second,first=first,i}
   else if scores[i]>scores[second] {second=i}
  }
  return u64(1)<<uint(first)|u64(1)<<uint(second),second
 }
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
 if len(rows)==8&&k==2 {return route_eight(rows,&bp)}
 if len(rows)<=8 {return route_impl(rows,k,w,&bp,8)}
 return route_impl(rows,k,w,&bp,64)
}
route_impl :: proc(rows:[]Dyadic2_BP,k,w:int,bp:^Planes,$N:int)->Receipt{
 low,high,s,neg,pos:[N]int
 for d,i in rows {
  if !valid(d,bp.dim){return seal(2,5)}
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





route_eight :: proc(rows:[]Dyadic2_BP,bp:^Planes)->Receipt{
 neg,pos,sum,upper:[8]int
 for d,i in rows {
  if !valid(d,bp.dim){return seal(2,5)}
  neg[i],pos[i]=bounds(d)
 }
 dropped:u64
 used:=0
 w:=bp.width
 for j:=w-1;j>=0;j-=1 {
  first,second:= -1<<60,-1<<60
  for d,i in rows {
   if dropped&(u64(1)<<uint(i))!=0 {continue}
   v:=dot_plane_dyadic2(d,bp.p[j])
   used+=1
   sum[i]+=(-v if j==w-1 else v)<<uint(j)
   lo:=sum[i]-((neg[i]<<uint(j))-neg[i])
   hi:=sum[i]+((pos[i]<<uint(j))-pos[i])
   key:=(lo<<3)|(7-i)
   upper[i]=(hi<<3)|(7-i)
   second=max(second,min(first,key))
   first=max(first,key)
  }
  #unroll for i in 0..<8 {
   dropped|=u64(upper[i]<second)<<uint(i)
  }
  if pop(dropped)==6 {return seal(2,0,int(255~dropped),dropped,used,w<<3,2,w,used)}
 }
 return seal(2,5)
}
