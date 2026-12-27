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

sizes:=SIZES
ks:=KS
// Controlled recency inversion after eligibility and key scoring.
oldest :: proc(r:^Reader,key,k:int,prior:bool)->Answer{
    s:=Search{q=features(key)}
    for &x in s.ids {x= -1}
    for e in r.entries[:r.count] {
        v:=features(int(r.log[e.pos+1]))
        weights:=[1]i32{1}
        sc,_:=exact_multihead_key_score(s.q[:],weights[:],v[:],1,4)
        if sc!=4 {continue}
        for d:=r.depth;d>=0;d-=1 {
            if r.stack[d]==e.anchor {
                topk_insert(s.scores[:],s.ids[:],k,(i64(d+1)<<20)-i64(e.pos),int(e.pos))
                break
            }
        }
    }
    for pos,j in s.ids[:k] {
        if pos<0 {break}
        if !prior||r.log[pos+2]!=r.log[s.ids[0]+2] {return {pos,int(r.log[pos+2]),j+1,0}}
    }
    return none
}

Batch :: [8]Answer
Decisions :: [8]Decision
observe :: proc(r:^Reader,mode,arm,k:int,commands:[]u8)->Batch{
    result:Batch
    for &ans,q in result {
        key:=int(commands[4*q+1])
        prior:=commands[4*q]=='P'
        if mode==10 {ans=oldest(r,key,k,prior)}
        else {ans=query(r,arm,key,k,prior)}
    }
    return result
}
repair :: proc(p:^Probe,m:Monitor,k:int,commands:[]u8,before:Batch,tmp:[]Patch)->Decisions{
    result:Decisions
    for &d,q in result {
        d=diagnose(p,m,int(commands[4*q+1]),k,commands[4*q]=='P',before[q],tmp)
    }
    return result
}
elapsed :: proc(start:time.Tick)->i64{return time.duration_nanoseconds(time.tick_since(start))}
session :: proc(src:[]u8,mode,id:int){
    arm:=3 if mode==10 else (4 if mode==11 else mode)
    log:=src[:len(src)-32]
    commands:=src[len(log):]
    n:=len(log)>>2
    start:=time.tick_now()
    reader:Reader
    if arm==4 {reader.patches=make([]Patch,n)}
    else if arm!=2 {reader.entries=make([]Entry,n)}
    defer if reader.entries!=nil {delete(reader.entries)}
    defer if reader.patches!=nil {delete(reader.patches)}
    build(&reader,log,arm)
    if mode==11 {
        for &piece in reader.patches[:reader.count] {piece.mask&=0xaaaa}
    }
    source_ns:=elapsed(start)
    initial:=reader.bank
    start=time.tick_now()
    ordered:Reader
    if arm!=4 {
        ordered.entries=make([]Entry,n)
        build(&ordered,log,6)
    }
    defer if ordered.entries!=nil {delete(ordered.entries)}
    masks:=make([]u16,len(reader.patches))
    tmp:=make([]Patch,len(reader.patches))
    defer delete(masks)
    defer delete(tmp)
    p:=inspect(&reader,&ordered,masks)
    inspect_ns:=elapsed(start)
    start=time.tick_now()
    table:Reader
    build(&table,log,7)
    monitor_ns:=elapsed(start)
    alloc:=size_of(Reader)*3+size_of(Entry)*(len(ordered.entries)+len(reader.entries))+size_of(Patch)*(len(reader.patches)+len(tmp))+2*len(masks)
    for z in 0..<3 {
        k:=ks[(id+z)%3]
        start=time.tick_now()
        before:=observe(&reader,mode,arm,k,commands)
        read_ns:=elapsed(start)
        slow,fast:Decisions
        clock:[2]i64
        for u in 0..<2 {
            which:=(id+z+u)&1
            start=time.tick_now()
            if which==0 {slow=repair(&p,{&table,true},k,commands,before,tmp)}
            else {fast=repair(&p,{&table,false},k,commands,before,tmp)}
            clock[which]=elapsed(start)
        }
        assert(fast==slow&&reader.bank==initial)
        assert(observe(&reader,mode,arm,k,commands)==before)
        start=time.tick_now()
        reference:=observe(&table,7,7,k,commands)
        direct_ns:=elapsed(start)
        for d,q in fast {
            if d.code==Clean {assert(before[q]==d.strict&&before[q]==d.expanded)}
            if d.code<N {assert(same(d.expanded,reference[q]))}
            fmt.printfln("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
                id,mode,k,q,before[q].pos,before[q].value,d.strict.pos,d.strict.value,
                d.expanded.pos,d.expanded.value,d.code,d.mask,d.credit[0],d.credit[1],d.credit[2],
                d.credit[3],d.credit[4],d.root,int(p.displaced),source_ns,read_ns,inspect_ns,
                monitor_ns,clock[0],clock[1],direct_ns,alloc,reference[q].pos,reference[q].value)
        }
    }
}
main :: proc(){
    assert(len(os.args)==3)
    if os.args[1]=="gate" {gate();return}
    mode:=0
    for digit in transmute([]u8)os.args[1] {mode=mode*10+int(digit-'0')}
    reps:=16 if os.args[2]=="original" else 4
    file,err:=os.open("streams.bin",os.O_RDONLY)
    assert(err==nil)
    defer os.close(file)
    test:[N]Answer
    for &trial,jj in test {trial={jj,jj,1,0}}
    for m in 0..<32 {
        d:=attribute(none,test,m)
        if m==0 {assert(d.code==Unresolved&&d.strict==none)}
        else if m&(m-1)!=0 {assert(d.code==Contested&&d.strict==none&&d.expanded==none)}
        else {assert(d.code<N&&d.credit[d.code]==120)}
    }
    buf:=make([]u8,131072)
    defer delete(buf)
    i,a:=cpu()
    time.sleep(time.Second)
    j,b:=cpu()
    for id in 0..<12*reps {
        n:=sizes[(id>>uint(4 if reps==16 else 2))&3]
        read,problem:=os.read(file,buf[:n])
        assert(problem==nil&&read==n)
        when #config(COMPACT,false) {race(buf[:n],id)} else when #config(BLIND,false) {blind_session(buf[:n],mode,id)} else {session(buf[:n],mode,id)}
    }
    time.sleep(time.Second)
    l,d:=cpu()
    fmt.eprintfln("pre_bp=%d post_bp=%d masks=32",10000-10000*(j-i)/(b-a),10000-10000*(l-j)/(d-b))
    if (j-i)*100<(b-a)*85||(l-j)*100<(d-b)*85 {fmt.eprintln("QUIET_HOST_BLOCKED")}
}

