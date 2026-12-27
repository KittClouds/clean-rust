package main
import "core:os"
import "core:time"
import "core:fmt"
import win "core:sys/windows"
foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign kernel32 {
 GetSystemTimes :: proc(i,k,u:^win.FILETIME)->win.BOOL ---
}
cpu :: proc()->(u64,u64){
 i,k,u:win.FILETIME
 assert(GetSystemTimes(&i,&k,&u)!=false)
 ticks :: proc(t:win.FILETIME)->u64{return u64(t.dwHighDateTime)<<32|u64(t.dwLowDateTime)}
 return ticks(i),ticks(k)+ticks(u)
}



SIZES :: [?]int{1024,8192,32768,131072}
KS :: [?]int{1,4,8}
main :: proc(){
    assert(len(os.args)==2)
    arm:=int(os.args[1][0]-'0')
    file,err:=os.open("streams.bin",os.O_RDONLY)
    assert(err==nil)
    defer os.close(file)
    src:=make([]u8,131072)
    defer delete(src)
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    assert(b>a)
    pos:=0
    for id in 0..<192 {
        n:=sizes[(id>>4)&3]
        read,read_err:=os.read(file,src[:n])
        assert(read_err==nil&&read==n)
        log:=src[:n-32]
        pos+=n
        for rep in 0..<3 {
            start:=time.tick_now()
            r:Reader
            if arm==8 {r.packed=make([]u64,len(log)>>2)}
            if arm==4 {r.patches=make([]Patch,len(log)>>2)}
            if arm==1||arm==3||arm==5||arm==6 {r.entries=make([]Entry,len(log)>>2)}
            build(&r,log,arm)
            build_ns:=time.duration_nanoseconds(time.tick_since(start))
            unit:=8 if arm==8 else size_of(Entry)
            retained:=size_of(Reader)+unit*(len(r.entries)+len(r.patches)+len(r.packed))
            live:=size_of(Reader)+unit*r.count
            for z in 0..<3 {
                k:=ks[(z+rep)%3]
                got:[8]Answer
                clock:=time.tick_now()
                for &ans,q in got {
                    offset:=n-32+4*q
                    ans=query(&r,arm,int(src[offset+1]),k,src[offset]=='P')
                }
                ns:=time.duration_nanoseconds(time.tick_since(clock))
                for ans,q in got {
                    fmt.printfln("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",id,arm,k,rep,q,ans.pos,ans.value,ans.seen,ans.bytes,build_ns,ns,retained,live,r.count)
                }
            }
            if r.packed!=nil {delete(r.packed)}
            if r.entries!=nil {delete(r.entries)}
            if r.patches!=nil {delete(r.patches)}
        }
    }
    time.sleep(time.Second)
    l,d:=cpu()
    assert(d>b)
    fmt.eprintfln("pre_bp=%d post_bp=%d bytes=%d reader=%d",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b),pos,size_of(Reader))
    if (j-i)*100<(b-a)*85||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}
sizes:=SIZES
ks:=KS


