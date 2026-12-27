package main
import c "../chrono_delta/a002/src"
import cr "../credit_law/src"
import "core:fmt"
import "core:os"
import "core:time"

// Equivalent only when the first read occurs after the entire stream.
bulk :: proc(r:^Reader,src:[]u8){
    r.log=src
    r.bank.dv=5
    r.bank.shift_k=4
    lanes:[16]c.Write
    for &w,j in lanes {w.id=j;w.key=c.walsh_key(j,4)}
    for i:=0;i<len(src);i+=4 {
        op:=src[i]
        if op=='W' {
            key:=int(src[i+1])
            a:=i32(r.state[0])
            lane:=&lanes[slot(a,key)]
            tag:=i64(a)*16+i64(key)+1
            value:=i64(src[i+2])
            if lane.val[0]!=tag {lane.val[3],lane.val[4]=0,0}
            else if lane.val[2]!=value {lane.val[3],lane.val[4]=lane.val[1],lane.val[2]}
            lane.val[0],lane.val[1],lane.val[2]=tag,i64(i+1),value
            continue
        }
        t:c.Token
        switch op {
        case '+':r.rooms=true;t.step.u_re=1
        case '-':t.step.u_re= -1
        case '[':r.depth+=1;t.step.u_re=i64((i>>2)+1)-r.state[0]
        case ']':r.depth-=1;t.step.u_re=i64(r.stack[r.depth])-r.state[0]
        case:panic("grammar")
        }
        assert(c.token_dep_complex_step_fwd(&r.state,t).status_u8==0)
        r.stack[r.depth]=i32(r.state[0])
    }
    assert(c.mimo_delta_write_hardened(&r.bank,lanes[:]).status_u8==0)
}
race :: proc(src:[]u8,id:int){
    log:=src[:len(src)-32]
    commands:=src[len(log):]
    a,b:Reader
    times:[2]i64
    for z in 0..<2 {
        which:=(z+id)&1
        start:=time.tick_now()
        if which==0 {build(&a,log,2)} else {bulk(&b,log)}
        times[which]=elapsed(start)
    }
    assert(a.bank==b.bank&&a.state==b.state&&a.stack==b.stack&&a.depth==b.depth&&a.rooms==b.rooms)
    ordered:Reader
    init:=time.tick_now()
    ordered.entries=make([]Entry,len(log)>>2)
    defer delete(ordered.entries)
    build(&ordered,log,6)
    p:=inspect(&b,&ordered,nil)
    cost:=elapsed(init)
    for k in ks {
        start:=time.tick_now()
        raw:=observe(&b,2,2,k,commands)
        answers:Batch
        for &ans,q in answers {
            d:=structural(&p,int(commands[4*q+1]),k,commands[4*q]=='P',raw[q],nil)
            ans=d.strict
        }
        query_ns:=elapsed(start)
        assert(raw==observe(&a,2,2,k,commands))
        for ans,q in answers {
            fmt.printfln("%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",id,k,q,raw[q].pos,raw[q].value,ans.pos,ans.value,times[0],times[1],cost,query_ns)
        }
    }
}

// Separate offline audit. Each point is one stream with eight decisions.
// Two fixed identity projections select the old and new error counts.
gate :: proc(){
    bytes,err:=os.read_entire_file("gate.bin",context.allocator)
    assert(err==nil&&len(bytes)==(192+48)*7*2)
    defer delete(bytes)
    old:=cr.Graph{a={0,0,0,0,1,0},mode=cr.MODE_ADD}
    next:=old
    next.a[1]=1
    offset:=0
    for n in ([]int{192,48}) {
        for mode in ([]int{1,2,3,4,5,10,11}) {
            pts:[192]cr.Point
            for i in 0..<n {
                pts[i].x=int(bytes[offset])
                pts[i].y=int(bytes[offset+1])
                offset+=2
            }
            ok,loss:=cr.holdout_repair_certified_v2(old,next,pts[:n])
            reverse,_:=cr.holdout_repair_certified_v2(next,old,pts[:n])
            assert(!reverse)
            fmt.printfln("%d,%d,%d,%d,%d",n,mode,cr.l1(old,pts[:n],1),loss,int(ok))
        }
    }
}
