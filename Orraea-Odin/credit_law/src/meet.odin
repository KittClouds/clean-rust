package credit

meet_in_middle_2stage_repair :: proc(p:[]Rev_Stage,x,y:[]int,prev:Receipt={})->Receipt{
 assert(len(x)==len(y)&&len(x)<=256&&len(p)<=6)
 for s,i in p {
  if s[0]==4||s[0]==2&&odd_inv(s[1])==0 {
   return seal(prev,BOUNDARY_REFUSAL,6,2,REFUSED_NON_INVERT,i,0,0,0,0,0)
  }
 }
 err:=mismatches(p,x,y)
 if len(x)<4||err==0 {return seal(prev,REV_MEET_MIDDLE,0,0,OK_NO_FAULT,255,0,0,err,err,0)}
 before,after:[7][4]int
 for i in 0..<4 {
  before[0][i]=x[i]
  after[len(p)][i]=y[i]
  for s,j in p {before[j+1][i]=rev_stage_fwd(s,before[j][i])}
  for j:=len(p)-1;j>=0;j-=1 {_,after[j][i]=rev_stage_inv(p[j],after[j+1][i])}
 }
 winner,temp:[6]Rev_Stage
 copy(temp[:],p)
 mask,ops:=0,0
 for a in 0..<len(p)-1 {
  for fa in fields(p[a]) {
   if fa==0 {continue}
   for k in 0..<256 {
    if k==p[a][fa] {continue}
    first:=p[a]
    first[fa]=k
    mid:[4]int
    for &v,i in mid {v=rev_stage_fwd(first,before[a][i])}
    for b in a+1..<len(p) {
     for fb in fields(p[b]) {
      if fb==0 {continue}
      ops+=1
      second:=p[b]
      second[fb]=infer(second,fb,mid[0],after[b+1][0])
      if second==p[b] {continue}
      match:=true
      for i in 1..<4 {
       if rev_stage_fwd(second,mid[i])!=after[b+1][i] {match=false;break}
      }
      if !match {continue}
      temp[a],temp[b]=first,second
      if mismatches(temp[:len(p)],x,y)==0 {
       if mask==0 {winner=temp}
       mask|=1<<uint(a)|1<<uint(b)
      }
      temp[a],temp[b]=p[a],p[b]
     }
     for &v in mid {v=rev_stage_fwd(p[b],v)}
    }
   }
  }
 }
 if mask==0 {return seal(prev,REV_MEET_MIDDLE,0,0,OK_NO_FAULT,255,0,0,err,err,ops)}
 if pop(mask)>2 {return seal(prev,REV_MEET_MIDDLE,5,3,OK_CONTESTED,255,0,mask,err,err,ops)}
 copy(p,winner[:len(p)])
 return seal(prev,REV_MEET_MIDDLE,7,1,OK_REPAIRED,255,mask,0,err,0,ops)
}
