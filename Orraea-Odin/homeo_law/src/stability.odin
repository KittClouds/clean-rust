package homeo

M2 :: [4]int
M3 :: [9]int
S :: 1024
Margins :: [4]i128

schur_stable_2x2_q10 :: proc(a,b,c,d:int)->(bool,Margins){
 tr:=(i128(a)+i128(d))*S
 det:=i128(a)*i128(d)-i128(b)*i128(c)
 q:=Margins{1<<20-tr+det,1<<20+tr+det,1<<20-det,0}
 return min(q[0],q[1],q[2])>0,q
}
jury_stable_3x3_q10 :: proc(m:M3)->(bool,Margins){
 w:[9]i128
 for v,i in m {assert(v>= -32768&&v<=32767);w[i]=i128(v)}
 a,b,c,d,e,f,g,h,j:=w[0],w[1],w[2],w[3],w[4],w[5],w[6],w[7],w[8]
 t:= -(a+e+j)
 u:=a*e-b*d+a*j-c*g+e*j-f*h
 v:= -(a*(e*j-f*h)-b*(d*j-f*g)+c*(d*h-e*g))
 q:=Margins{(1<<30)+t*(1<<20)+u*S+v,(1<<30)-t*(1<<20)+u*S-v,
            (1<<30)-abs(v),(1<<60)-v*v-abs(v*t*(1<<20)-u*(1<<40))}
 return min(q[0],q[1],q[2],q[3])>0,q
}
simulate :: proc(m:[]int,n,ticks:int)->int{
 x:=[3]int{512,256,-256}
 for _ in 0..<ticks {
  next:[3]int
  for i in 0..<n {
   t:=0
   for j in 0..<n {t+=m[i*n+j]*x[j]}
   next[i]=clamp(t>>10,-(1<<24),1<<24)
  }
  x=next
 }
 return max(abs(x[0]),abs(x[1]),abs(x[2]))
}
simulate_2d_q10 :: proc(m:M2,ticks:int=200)->int{a:=m;return simulate(a[:],2,ticks)}
simulate_3d_q10 :: proc(m:M3,ticks:int=200)->int{a:=m;return simulate(a[:],3,ticks)}

damp :: proc(m:[]int,n,threshold:int){
 diag,off:=false,false
 for i in 0..<n {for j in 0..<n {
  v:=abs(m[i*n+j])
  if i==j {diag=diag||v>=threshold} else {off=off||v>16}
 }}
 for i in 0..<n {for j in 0..<n {
  if (i==j)==diag||!diag&&!off {
   a:=m[i*n+j]
   m[i*n+j]= -(abs(a)>>1) if a<0 else a>>1
  }
 }}
}
governed :: proc(m:[]int,k,org:int,prev:Receipt)->Receipt{
 h:u64
 for a in m {h=mix(h,u64(a))}
 return seal(prev,org,ST_STABILITY_THROTTLED if k>0 else ST_OK,int(h),k,0,0,k+1)
}
schur_govern_gains_v2_q10 :: proc(m:^M2,prev:Receipt={})->Receipt{
 for k in 0..=32 {
  _,q:=schur_stable_2x2_q10(m[0],m[1],m[2],m[3])
  if min(q[0],q[1],q[2])>=65536 {return governed(m[:],k,SCHUR_2D,prev)}
  damp(m[:],2,896)
 }
 panic("Schur limit")
}
jury_govern_3x3_q10 :: proc(m:^M3,prev:Receipt={})->Receipt{
 for k in 0..=32 {
  _,q:=jury_stable_3x3_q10(m^)
  if min(q[0],q[1],q[2])>=1<<26&&q[3]>=1<<56 {return governed(m[:],k,JURY_3D,prev)}
  damp(m[:],3,832)
 }
 panic("Jury limit")
}

