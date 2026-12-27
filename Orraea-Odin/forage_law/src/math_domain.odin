package forage
POW2_BASE_Q16 := [16]u32{
	65536, 62757, 60097, 57549, 55109, 52773, 50535, 48393,
	46341, 44376, 42495, 40693, 38968, 37316, 35734, 34219,
}
POW2_NSLOPE_Q16 := [16]u32{
	2779, 2660, 2548, 2440, 2336, 2238, 2142, 2052,
	1965, 1881, 1802, 1725, 1652, 1582, 1515, 1451,
}

pow2_neg_q16 :: proc "contextless" (delta_q12: i64) -> u32 {
	if delta_q12 <= 0 { return 65536 }
	q := u64(delta_q12 >> 12)
	if q >= 17 { return 0 }
	f := u64(delta_q12 & 4095)
	idx := f >> 8
	rem := f & 255
	mant := u64(POW2_BASE_Q16[idx]) - ((u64(POW2_NSLOPE_Q16[idx]) * rem + 128) >> 8)
	if q == 0 { return u32(mant) }
	return u32((mant + (u64(1) << (q - 1))) >> q)
}



median3 :: proc(a,b,c:int)->int{return max(min(a,b),min(max(a,b),c))}
eval_atom :: proc(a:Atom,x0,x1,ctx:i32)->int{
 x:=int(x0 if a[1]==0 else x1)
 switch a[0] {
 case 0:if (x<a[3])==(a[2]==1){return x*a[4]+a[5]}
 case 1:if a[2]<=x&&x<a[3]{return a[4]}
 case 2:
  u:=int(ctx)&a[2]
  parity:=0
  for u!=0 {parity~=1;u&=u-1}
  if parity==a[3] {return x*a[4]+a[5]}
 }
 return 0
}
eval_hyp :: proc(h:Law_Hyp,x0,x1,ctx:i32)->int{
 y:=eval_atom(h.a,x0,x1,ctx)
 if h.pair {y+=eval_atom(h.b,x0,x1,ctx)}
 return y
}
subset_distinguishable_on_unquar :: proc(hyps:[]Law_Hyp,ids:[]int,pool:[]Probe_Coord,quar:[]bool)->bool{
 for p,i in pool {
  if len(quar)>0&&quar[i]{continue}
  first:=0
  for h,j in ids {
   v:=eval_hyp(hyps[h],p.x0,p.x1,p.ctx)
   if j==0 {first=v} else if v!=first {return true}
  }
 }
 return false
}
compute_hyp_weights_q16 :: proc(loss:[]int,pen:int,hard:bool,ws:[]int)->(int,int,int){
 best,second,total:=0,-1,0
 for l,i in loss {
  if i==0 {continue}
  if l<loss[best] {second=best;best=i}
  else if second<0||l<loss[second] {second=i}
 }
 for l,i in loss {
  ws[i]=65536*int(l==0) if hard else int(pow2_neg_q16(i64((l-loss[best])*pen)))
  total+=ws[i]
 }
 if !hard {best,second=0,-1;for w,i in ws[:len(loss)] {if i==0 {continue};if w>ws[best] {second=best;best=i} else if second<0||w>ws[second] {second=i}}}
 return total,best,second
}

