package main
import "core:time"
import "core:fmt"

// Reachability of a different witness under each visible structural repair.
// No full interpreter, expected value, arm identifier or injection label.
structural :: proc(p:^Probe,key,k:int,prior:bool,before:Answer,tmp:[]Patch)->Decision{
    if prior&&k==1&&before.pos<0 {
        // K=4 is a distinct evaluation. No additional read in this contract.
        return Decision{strict=before,expanded=before,code=Budget}
    }
    r:=p.observed
    candidates:[N]Answer
    eligible:[N]bool
    if r.bank.dv>0 {
        candidates[Eviction],eligible[Eviction]=recover_slot(p,key,prior,k)
    }
    if r.entries!=nil {
        index:=Context if p.misbound else Ranking
        candidates[index]=query(p.ordered,6,key,k,prior)
        eligible[index]=true
    }
    if r.patches!=nil {
        candidates[Coverage],eligible[Coverage]=repair_mask(p,key,k,prior,tmp)
    }
    mask:=0
    for item,i in candidates {
        if eligible[i]&&!same(item,before) {mask|=1<<uint(i)}
    }
    if mask==0 {return Decision{strict=before,expanded=before,code=Clean}}
    return attribute(before,candidates,mask)
}

blind_session :: proc(src:[]u8,mode,id:int){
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
    masks:=make([]u16,reader.count if arm==4 else 0)
    tmp:=make([]Patch,len(masks))
    defer delete(masks)
    defer delete(tmp)
    p:=inspect(&reader,&ordered,masks)
    inspect_ns:=elapsed(start)
    alloc:=size_of(Reader)*2+size_of(Entry)*(len(ordered.entries)+len(reader.entries))+size_of(Patch)*(len(reader.patches)+len(tmp))+2*len(masks)
    for z in 0..<3 {
        k:=ks[(id+z)%3]
        start=time.tick_now()
        before:=observe(&reader,mode,arm,k,commands)
        read_ns:=elapsed(start)
        start=time.tick_now()
        got:Decisions
        for &d,q in got {
            d=structural(&p,int(commands[4*q+1]),k,commands[4*q]=='P',before[q],tmp)
        }
        fix_ns:=elapsed(start)
        assert(initial==reader.bank)
        for d,q in got {
            fmt.printfln("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
                id,mode,k,q,before[q].pos,before[q].value,d.strict.pos,d.strict.value,
                d.code,d.mask,d.credit[0],d.credit[1],d.credit[2],d.credit[3],d.credit[4],
                d.root,int(p.displaced),source_ns,read_ns,inspect_ns,fix_ns,alloc,d.strict.seen)
        }
    }
}
