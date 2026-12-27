package tropical_plan
rshift_sym :: proc(x:i64,k:int)->i64 {
 return -(i64(-u64(x))>>uint(k)) if x<0 else x>>uint(k)
}
mul_shift_add_pos :: proc(x,y:i64)->i64 {
 a,b,s:=x,y,i64(0)
 for b>0 {
  if b&1!=0 {s+=a}
  b>>=1
  a<<=1
 }
 return s
}
rat_lt :: proc(a,b,c,d:i64)->bool {return mul_shift_add_pos(a,d)<mul_shift_add_pos(c,b)}
rat_gt :: proc(a,b,c,d:i64)->bool {return rat_lt(c,d,a,b)}
gcd_sub :: proc(x,y:i64)->i64 {
 a,b:=x,y
 if a==0 {return b}
 if b==0 {return a}
 k:=uint(0)
 for (a|b)&1==0 {a>>=1;b>>=1;k+=1}
 for a&1==0 {a>>=1}
 for b!=0 {
  for b&1==0 {b>>=1}
  if a>b {a,b=b,a}
  b-=a
 }
 return a<<k
}
div_exact_pos :: proc(x,y:i64)->i64 {
 assert(y>0 && x>=0)
 a,q:=x,i64(0)
 for i:=62;i>=0;i-=1 {
  if a>>uint(i)>=y {a-=y<<uint(i);q|=1<<uint(i)}
 }
 assert(a==0)
 return q
}
is_square_nonempty :: proc(m:Rows)->bool {
 if len(m)<1 || len(m)>MAX_STATES {return false}
 for row in m {if len(row)!=len(m) {return false}}
 return true
}
load :: proc(m:Rows,inf:i64,out:^Matrix)->bool {
 if !is_square_nonempty(m) {return false}
 for row,i in m {for x,j in row {
  if x!=inf && !valid(x) {return false}
  out[i][j]=x
 }}
 return true
}
trop_identity_max :: proc(n:int,out:^Matrix){
 for i in 0..<n {for j in 0..<n {out[i][j]=0 if i==j else NEG_INF}}
}
trop_matmul_max :: proc(a,b:^Matrix,n:int,out:^Matrix){
 for i in 0..<n {
  for j in 0..<n {out[i][j]=NEG_INF}
  for k in 0..<n {
   x:=a[i][k]
   if x==NEG_INF {continue}
   for j in 0..<n {
    y:=b[k][j]
    if y!=NEG_INF {out[i][j]=max(out[i][j],x+y)}
   }
  }
 }
}
trop_matvec_max :: proc(m:^Matrix,x:^Vec,n:int,out:^Vec){
 for i in 0..<n {
  out[i]=NEG_INF
  for j in 0..<n {
   if m[i][j]!=NEG_INF && x[j]!=NEG_INF {out[i]=max(out[i],m[i][j]+x[j])}
  }
 }
}
checksum :: proc(m:^Matrix,n:int)->i64 {
 h:=u64(0)
 for i in 0..<n {for j in 0..<n {h=(h<<7|h>>57)~u64(m[i][j])}}
 return i64(h)
}
trop_matpow_max_checked :: proc(m:Rows,h:int,out:^Matrix,prev:=Receipt{})->Receipt {
 b,tmp:Matrix
 if h<0 || h>MAX_T || !load(m,NEG_INF,&b) {return seal(prev,MATPOW_MAX,ST_REFUSED_INVALID)}
 n,e,count:=len(m),h,0
 trop_identity_max(n,out)
 for e>0 {
  if e&1!=0 {trop_matmul_max(out,&b,n,&tmp);out^=tmp;count+=1}
  e>>=1
  if e>0 {trop_matmul_max(&b,&b,n,&tmp);b=tmp;count+=1}
 }
 return seal(prev,MATPOW_MAX,ST_OK,checksum(out,n),u64(count),n=n,t=h,ops=count)
}
