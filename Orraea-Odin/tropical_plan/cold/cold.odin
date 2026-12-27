package cold
import p "../src"
import "core:crypto/sha2"
import "core:mem"

digest :: proc(data:[]byte)->[32]byte {
 c:sha2.Context_256
 sha2.init_256(&c)
 sha2.update(&c,data)
 d:[32]byte
 sha2.final(&c,d[:])
 return d
}
seal :: proc(data:[]byte){
 n:=len(data)-32
 d:=digest(data[:n])
 copy(data[n:],d[:])
}
encode :: proc(records:[]p.Receipt,buf:[]byte)->[]byte{
 n:=len(records)<<6
 if len(records)==0 || len(buf)<n+32 {return nil}
 mem.copy(raw_data(buf),raw_data(records),n)
 seal(buf[:n+32])
 return buf[:n+32]
}
reload :: proc(data:[]byte,root:u64,out:[]p.Receipt)->bool {
 n:=len(data)-32
 if n<64 || n&63!=0 || n>>6!=len(out) {return false}
 d:=digest(data[:n])
 for x,i in d {if data[n+i]!=x {return false}}
 last:=u64(0)
 for i in 0..<len(out) {
  r:p.Receipt
  mem.copy(&r,&data[i<<6],64)
  if r.pad!=0 || r.state_epoch!=u64(i+1) || p.chain(last,r)!=r.origin_root {return false}
  last=r.origin_root
 }
 if last!=root {return false}
 mem.copy(raw_data(out),raw_data(data),n)
 return true
}
