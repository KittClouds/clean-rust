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

Sensor :: struct {source:^Reader,profile:int, prior:bool,calls:int}
observe_once :: proc(s:^Sensor,pool:^Pool,t:Ticket,key:int)->int{
    assert(s.calls==0&&permitted(pool,t,key))
    s.calls+=1
    return respond(s.source,s.profile,key,s.prior).value
}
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
    grid,reference:Predictions
    timings:[2]i64
    for i in 0..<2 {
        arm:=(id+i)&1
        start=time.tick_now()
        if arm==0 {
            for &row,key in reference {
                for &v,h in row {v=respond(&w[h],h,key,prior)}
            }
        } else {compile_grid(&w,prior,&grid)}
        timings[arm]=ns(start)
    }
    for row,key in grid {
        for v,h in row {
            assert(same(v,reference[key][h]))
            fmt.printfln("G,%d,%d,%d,%d,%d,%d",id,key,h,v.pos,v.value,pool[key].cost)
        }
    }
    start=time.tick_now()
    partitions:=classes(&grid)
    compile_ns:=ns(start)
    fmt.printfln("S,%d,%d,%d,%d,%d",id,prep,timings[0],timings[1],compile_ns)
    frame:f.Frame
    for h in 0..<H {
        // Independent instrument instance. Only the initial response and
        // at most one other value are exposed in each policy trial.
        device:Reader
        construct(&device,log,h)
        for q in 0..<8 {
            key:=int(src[len(log)+4*q+1])
            observed:=respond(&device,h,key,prior)
            t:=Ticket{key,observed,65535,8}
            initial_set:=initial(&grid,t)
            assert(initial_set&bit(h)!=0)
            base,picks:Choices
            costs:[2]i64
            for j in 0..<2 {
                arm:=(j+id+q)&1
                start=time.tick_now()
                if arm==0 {base=choose(&grid,&pool,initial_set,t,&frame)}
                else {picks=compact(&grid,&partitions,&pool,initial_set,t)}
                costs[arm]=ns(start)
            }
            assert(base==picks)
            // Adverse scope controls with no legal probe.
            for neg in 0..<2 {
                restricted:=t
                if neg==0 {restricted.allowed=bit(key)} else {restricted.budget=0}
                assert(choose(&grid,&pool,initial_set,restricted,&frame)==Choices{-1,-1,-1,-1})
            }
             // Repair objective only. When healthy is still possible, leave the
            // answer alone without asserting that the device is healthy.
            repair_pin:=picks[1] if initial_set&bit(0)==0 else -1
            schedule:=[5]int{picks[0],picks[1],picks[2],picks[3],repair_pin}
            for ix in 0..<5 {
                arm:=(ix+q+id)%5
                pin:=schedule[arm]
                sensor:=Sensor{&device,h,prior,0}
                keep:=initial_set
                y,cost:=-2,0
                start=time.tick_now()
                if pin>=0 {
                    y=observe_once(&sensor,&pool,t,pin)
                    cost=int(pool[pin].cost)
                    keep=refine(&grid,initial_set,pin,y)
                    assert(refine(&grid,initial_set,pin,999)==0)
                }
                obs_ns:=ns(start)
                predicted:=unique(keep)
                start=time.tick_now()
                decision:=apply_choice(&w,&ordered,masks,tmp,predicted,t,prior)
                fix_ns:=ns(start)
                assert(sensor.calls<=1&&keep&bit(h)!=0)
                if predicted<0 {assert(same(observed,decision.strict))}
                fmt.printfln("T,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
                    id,q,key,h,arm,observed.pos,observed.value,initial_set,pin,y,sensor.calls,cost,keep,
                    predicted,decision.code,decision.strict.pos,decision.strict.value,costs[0],costs[1],obs_ns,fix_ns,ix)
            }
        }
        dispose(&device)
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

