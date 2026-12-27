package main
import "core:os"
import f "../forage_law/v02/src"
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

sizes:=SIZES
ks:=KS

apply_choice :: proc(w:^Worlds,ordered:^Reader,masks:[]u16,tmp:[]Patch,who:int,t:Ticket,prior:bool)->Decision{
    if who<=0 {return Decision{strict=t.observed,code=Clean if who==0 else Contested}}
    r:=&w[who]
    p:=inspect(r,ordered,masks)
    return structural(&p,t.key,1 if who==6 else 4,prior,t.observed,tmp)
}
session :: proc(src:[]u8,id:int){
    log:=src[:len(src)-32]
    prior:=src[len(log)]=='P'
    pool:=tariffs(id)
    w:Worlds
    n:=len(log)>>2
    start:=time.tick_now()
    for &r,h in w {construct(&r,log,h)}
    ordered:Reader
    ordered.entries=make([]Entry,n)
    build(&ordered,log,6)
    defer delete(ordered.entries)
    defer {for &r in w {dispose(&r)}}
    masks:=make([]u16,n)
    tmp:=make([]Patch,n)
    defer delete(masks)
    defer delete(tmp)
    prep:=ns(start)

    grid:Predictions
    compile_grid(&w,prior,&grid)
    partitions:=classes(&grid)
    order:=audit_order(&pool,&partitions)
    monitor:Reader
    build(&monitor,log,7)
    frame:f.Frame
    for q in 0..<8 {
        key:=int(src[len(log)+4*q+1])
        check:=query(&monitor,7,key,4,prior)
        assert(same(check,direct(log,key,prior)))
        proposals:[H]Answer
        for v,h in grid[key] {
            ticket:=Ticket{key,v,65535,8}
            proposals[h]=apply_choice(&w,&ordered,masks,tmp,h,ticket,prior).strict
        }
        for kind in 0..<9 {
            for h in 0..<(H if kind<4 else 1) {
                before,d:=scenario(&grid,key,kind,h,(id+q*3)&15)
                t:=Ticket{key,before,65535,8}
                m:=initial(&grid,t)
                pin:=compact(&grid,&partitions,&pool,m,t)[1]
                if kind==0 {assert(pin==choose(&grid,&pool,m,t,&frame)[1])}
                if kind==0&&h==0 {
                    denied:=t
                    denied.allowed=bit(key)
                    assert(compact(&grid,&partitions,&pool,m,denied)[1]== -1)
                    assert(investigate(&grid,&pool,denied,&d,m,-1,5,order,&partitions).mask==m&&d.calls==0)
                }
                for arm in 0..<10 {
                    device:=d
                    verdict:=investigate(&grid,&pool,t,&device,m,pin,arm,order,&partitions)
                    candidate:=unique(verdict.mask)
                    answer:=before
                    if candidate>=0 {
                        proposal:=proposals[candidate]
                        if arm==0||!same(before,check)&&same(proposal,check) {answer=proposal}
                    }
                    if arm>0&& !same(answer,before) {assert(same(answer,check))}
                    fmt.printfln("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
                        id,q,key,kind,h,arm,before.pos,before.value,m,device.first,device.calls,device.cost,
                        device.changed,verdict.mask,int(verdict.conflict),answer.pos,answer.value,prep)
                }
            }
        }
    }
}
main :: proc(){
    file,err:=os.open("streams.bin",os.O_RDONLY)
    assert(err==nil)
    defer os.close(file)
    reps:=16 if os.args[1]=="original" else 4
    buf:=make([]u8,131072)
    defer delete(buf)
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    for id in 0..<12*reps {
        n:=sizes[(id>>uint(4 if reps==16 else 2))&3]
        read,problem:=os.read(file,buf[:n])
        assert(problem==nil&&read==n)
        session(buf[:n],id)
    }
    time.sleep(time.Second)
    l,d:=cpu()
    fmt.eprintfln("pre_bp=%d post_bp=%d",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b))
    if (j-i)*100<(b-a)*85||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}




