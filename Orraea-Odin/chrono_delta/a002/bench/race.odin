package main
import c "../src"
import b "../../src"
import "core:fmt"
import "core:time"
import "core:os"

x,y:[1024]c.Elem
a,d:[1024]b.Elem
pool:c.Scan_Pool
sink:u64

measure :: proc(k,n,count:int)->i64{
    h:u64
    start:=time.tick_now()
    for _ in 0..<count {
        switch k {
        case 0:h+=b.scan_sequential(a[:n],d[:n]).origin_root
        case 1:h+=c.scan_sequential(x[:n],y[:n]).origin_root
        case 2:h+=b.scan_parallel_blelloch(a[:n],d[:n]).origin_root
        case 3:h+=c.scan_parallel_blelloch(x[:n],y[:n]).origin_root
        case 4:h+=c.scan_reused(&pool,x[:n],y[:n]).origin_root
        }
    }
    elapsed:=time.duration_nanoseconds(time.tick_since(start))
    sink+=h
    return elapsed/i64(count)
}
check :: proc(n:int){
    assert(b.scan_sequential(a[:n],d[:n]).status_u8==0)
    expected:=d
    for k in 0..<5 {
        if k==0||k==2 {d={}} else {y={}}
        measure(k,n,1)
        for v,i in expected[:n] {
            if k==0||k==2 {assert(d[i]==v)}
            else {assert(y[i]==c.Elem{v.q_rot,v.u_re,v.u_im})}
        }
    }
}
main :: proc(){
    load()
    for &v,i in x {
        v=cases[0].elems[i&511]
        a[i]={v.q_rot,v.u_re,v.u_im}
    }
    assert(c.open_scan(&pool))
    defer c.close_scan(&pool)
    for n in ([]int{1,2,3,32,128,317,512,1024,7}) {check(n)}
    save:=x
    before:=y
    x[1].q_rot=7
    assert(c.scan_reused(&pool,x[:4],y[:4]).status_u8==8&&before==y)
    x[0]={0,1<<63-1,0}
    x[1]={0,1,0}
    assert(c.scan_reused(&pool,x[:4],y[:4]).status_u8==8&&before==y)
    x=save
    check(512)
    for p in 2..=8 {
        for v in ([]i64{0,-1,1,1<<58,-(1<<58),1<<59,-(1<<59),1<<63-1,-(1<<63)}) {
            for q in 0..<4 {
                for back in ([]bool{true,false}) {
                    one,ok:=b.transform({v,v},{{u8(q),v,v},p,true},back)
                    two,valid:=c.transform({v,v},{{u8(q),v,v},p,true},back)
                    assert(ok==valid&&one==two)
                }
            }
        }
    }
    fmt.eprintln("prefix and boundary controls passed")
    i,t:=cpu()
    time.sleep(time.Second)
    j,u:=cpu()
    pre:=10000-10000*(j-i)/(u-t)
    fmt.eprintfln("pre_bp=%d",pre)
    if (j-i)*100<(u-t)*85&&len(os.args)==1 {fmt.eprintln("QUIET_HOST_BLOCKED");return}
    sizes:=[5]int{32,128,317,512,1024}
    rows:[6][41][5]i64
    for rep in 0..<43 {
        for z in 0..<5 {
            k:=(z+rep)%5
            l,r:i64
            h,g:u64
            if rep&1==0 {l,h=old_test(k,rep);r,g=test(k,rep)}
            else {r,g=test(k,rep);l,h=old_test(k,rep)}
            assert(h==g)
            sink+=g
            if rep>=2 {rows[5][rep-2][k]=l}
            if rep>=2 {new_rows[rep-2][k]=r}
        }
        for n,idx in sizes {
            for z in 0..<5 {
                k:=(z+rep+idx)%5
                ns:=measure(k,n,32 if k<2 else 1)
                if rep>=2 {rows[idx][rep-2][k]=ns}
            }
        }
    }
    time.sleep(time.Second)
    l,v:=cpu()
    fmt.eprintfln("post_bp=%d sink=%d",10000-10000*(l-j)/(v-u),sink)
    if (l-j)*100<(v-u)*85||(j-i)*100<(u-t)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
    for row,idx in rows {
        for sample,rep in row {
            fmt.printfln("%d,%d,%d,%d,%d,%d,%d",idx,rep,sample[0],sample[1],sample[2],sample[3],sample[4])
        }
    }
    for sample,rep in new_rows {
        fmt.printfln("6,%d,%d,%d,%d,%d,%d",rep,sample[0],sample[1],sample[2],sample[3],sample[4])
    }
}
new_rows:[41][5]i64
