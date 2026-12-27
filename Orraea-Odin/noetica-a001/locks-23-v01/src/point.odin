package eye

// Only the publicly promised affine domain uses this nine-answer frame.
@(export)
frame :: proc "c" (answers:[^]i32)->i32 {
 if answers[0]<0 || answers[0]>1 {return -1}
 packed:=answers[0]<<8
 for i:=i32(1);i<=8;i+=1 {
  if answers[i]<0 || answers[i]>1 {return -1}
  packed|=(answers[i]~answers[0])<<u32(i-1)
 }
 return packed
}

// Evaluate a finite public menu. Each row has a common public physics
// envelope valid in every survivor. Last column: -1 opaque, 0 readable.
@(export)
select_probe :: proc "c" (rows:[^]i64,n:i32)->i32 {
 if n<0 || n>256 {return -5}
 best:i64
 winner:=i32(-2)
 for i:=i32(0);i<n;i+=1 {
  j:=i*9
  h,u,l,b,r,t,a,cost,opaque:=rows[j],rows[j+1],rows[j+2],rows[j+3],rows[j+4],rows[j+5],rows[j+6],rows[j+7],rows[j+8]
  if h<2 || h>1024 || u<0 || u>h || l<1 || l>64 || b<1 || b>128 || r<0 || r>64 || t<1 || t>64 || a<0 || a>64 || cost<0 || cost>1<<32 || opaque< -1 || opaque>0 {return -5}
  if opaque!=0 || u==0 || u==h || a<l || a>=b || a>t*r {continue}
  if winner== -2 {winner= -4}
  v:=objective(h,u,cost+a)
  if v>best {best=v;winner=i}
 }
 return winner
}
