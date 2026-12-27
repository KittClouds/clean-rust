package main
import "core:time"
import "core:fmt"
import c "../../chrono_delta/a002/src"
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



sizes :: [?]int{1024,8192,32768,131072,524288,CAP}
fixture :: proc(src:[]u8,f:int){
    text:=[]u8{65,66,89,83,83,32,194,183,32,230,188,162,229,173,151,32,240,159,166,138,10}
    seed:=u64(2026122631)
    j:=0
    for &v,i in src {
        seed=seed*6364136223846793005+1442695040888963407
        switch f {
        case 0:v=u8(i) if i<256 else u8(seed>>56)
        case 1:v=text[j];j+=1;if j==len(text){j=0}
        case 2:v=255 if i&1==1 else 0
        case 3:v=65
        }
    }
}
oracle :: proc(src:[]u8,all,ends:[]State)->int{
    a,b:i64
    p,last:=0,0
    q:u8
    for v,i in src {
        for _ in 0..<int(v>>6){a,b= -b,a}
        q=(q+(v>>6))&3
        a+=i64(v)-128
        b+=i64(v&15)-8
        all[i]={i32(a),i32(b),u32(q),u32(i+1)}
        if i+1==len(src)||i+1-last==16||(int(v)-128)*(int(src[i+1])-128)+4096<0 {
            ends[p]=all[i]
            p+=1
            last=i+1
        }
    }
    return p
}
digest :: proc(row:[]State)->u64{
    h:u64
    for v in row {h=c.mix(c.mix(c.mix(c.mix(h,u64(v.x)),u64(v.y)),u64(v.q)),u64(v.end))}
    return h
}
check :: proc(t:^Team,src:[]u8,dst,tmp,all,ends:[]State,f:int){
    n:=len(src)
    p:=oracle(src,all,ends)
    for k in 0..<len(Arms) {
        for &v in dst[:n] {v.q=7}
        used:=run(t,k,src,dst,tmp)
        expect:=all[:n]
        if Tasks[k]==ENDS {expect=ends[:p]}
        if Tasks[k]==FINAL {expect=all[n-1:n]}
        assert(used==len(expect))
        for v,i in expect {assert(v==dst[i])}
    }
    fmt.printfln("%d,%d,%d,%d,%d",f,n,p,digest(all[:n]),digest(ends[:p]))
}
main :: proc(){
    src:=make([]u8,CAP)
    dst:=make([]State,CAP)
    tmp:=make([]State,CAP)
    all:=make([]State,CAP)
    ends:=make([]State,CAP)
    defer delete(src)
    defer delete(dst)
    defer delete(tmp)
    defer delete(all)
    defer delete(ends)
    team:Team
    open_team(&team)
    defer close(&team)
    fixture(src,0)
    p:=oracle(src,all,ends)
    arms:=[10]int{0,14,15,2,3,5,10,6,16,17}
    good:=0
    for rep in 0..<44 {
        i,a:=cpu()
        time.sleep(time.Second)
        j,b:=cpu()
        assert(b>a)
        pre:=10000-10000*(j-i)/(b-a)
        if (j-i)*100<(b-a)*85 {fmt.eprintfln("blocked,%d,%d",rep,pre);continue}
        values:[10]i64
        for offset in 0..<10 {
            z:=(offset+rep)%10
            k:=arms[z]
            start:=time.tick_now()
            count:=run(&team,k,src,dst,tmp)
            values[z]=time.duration_nanoseconds(time.tick_since(start))
            expect:=all[:]
            if Tasks[k]==ENDS {expect=ends[:p]}
            if Tasks[k]==FINAL {expect=all[CAP-1:]}
            assert(count==len(expect))
            for v,l in expect {assert(v==dst[l])}
        }
        time.sleep(time.Second)
        l,d:=cpu()
        assert(d>b)
        post:=10000-10000*(l-j)/(d-b)
        pass:=(l-j)*100>=(d-b)*85
        for k,z in arms {fmt.printfln("%d,%d,%d,%t,%s,%d",rep,pre,post,pass,Arms[k],values[z])}
        if pass {good+=1}
        if good>=15 {break}
    }
    fmt.eprintfln("quiet_pairs=%d",good)
}
