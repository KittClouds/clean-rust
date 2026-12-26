package credit

pop :: proc(n:int)->int{
 x:=n
 c:=0
 for x!=0 {x&=x-1;c+=1}
 return c
}

shapley_credit_exact_int :: proc(organ_preds:[][]i32,ys:[]i32,phi:[]int,prev:Receipt={})->Receipt{
 k:=len(organ_preds)
 assert(k>=1&&k<=8&&len(ys)<=256&&len(phi)==k)
 fact:=[9]int{1,1,2,6,24,120,720,5040,40320}
 values:[256]int
 count:=1<<uint(k)
 for pred in organ_preds {assert(len(pred)==len(ys))}
 for mask in 1..<count {
  for y,i in ys {
   residual:=int(y)
   for pred,j in organ_preds {
    if mask&(1<<uint(j))!=0 {residual-=int(pred[i])}
   }
   values[mask]+=abs(int(y))-abs(residual)
  }
 }
 total:=0
 for &score,j in phi {
  score=0
  bit:=1<<uint(j)
  for mask in 0..<count {
   if mask&bit!=0 {continue}
   s:=pop(mask)
   score+=fact[s]*fact[k-1-s]*(values[mask|bit]-values[mask])
  }
  total+=score
 }
 expected:=fact[k]*values[count-1]
 assert(total==expected)
 return seal(prev,SHAPLEY_EXACT,0,BELNAP_TRUE,OK_EXACT,255,total,fact[k],expected,values[count-1],count)
}
