package cold
import l "../src"
import "core:crypto/sha2"
import "core:mem"
import "core:slice"

seal :: proc(data:[]u8){
 c:sha2.Context_256
 sha2.init_256(&c)
 sha2.update(&c,data[:len(data)-32])
 sha2.final(&c,data[len(data)-32:])
}
encode :: proc(rs:[]l.Receipt,out:[]u8)->[]u8{
 b:=mem.slice_to_bytes(rs)
 copy(out,b)
 a:=out[:len(b)+32]
 seal(a)
 return a
}
reload :: proc(data:[]u8,expected_root:u64)->bool{
 n:=len(data)-32
 if n<64||n&63!=0{return false}
 digest:[32]u8
 c:sha2.Context_256
 sha2.init_256(&c)
 sha2.update(&c,data[:n])
 sha2.final(&c,digest[:])
 if !slice.equal(data[n:],digest[:]){return false}
 prev:u64
 for i:=0;i<n;i+=64{
  r:l.Receipt
  copy(mem.slice_to_bytes((cast(^[1]l.Receipt)&r)[:]),data[i:i+64])
  if r.state_epoch!=u64(i>>6)+1||l.chain(prev,r)!=r.origin_root{return false}
  prev=r.origin_root
 }
 return prev==expected_root
}


