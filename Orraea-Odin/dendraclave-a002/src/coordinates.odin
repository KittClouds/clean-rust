package dendraclave

// Retain the high lost bit for the fixed public projection dropping bit 3.
// Observe only an admitted (pre,post) log. Restoration sees posts and stored bits.
@(export)
retain :: proc "c" (pre,post:[^]i32,bits:^u16)->Verdict {
 word:u16
 for i:=u32(0);i<16;i+=1 {
  if !valid(pre[i]) || post[i]!=pre[i]&7 {return .REFUTED}
  word|=u16(pre[i]>>3)<<i
 }
 bits^=word
 return .IDENTIFIED
}

@(export)
restore :: proc "c" (post:[^]i32,bits:u16,out:[^]i32)->Verdict {
 for i:=u32(0);i<16;i+=1 {
  if post[i]<0 || post[i]>7 {return .REFUTED}
  out[i]=post[i]|(i32((bits>>i)&1)<<3)
 }
 return .IDENTIFIED
}
