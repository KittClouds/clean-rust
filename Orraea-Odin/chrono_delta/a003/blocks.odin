package main
import "core:thread"
import "core:sync"

LANES :: 6
LIMIT :: 1<<40
Chunk :: struct #align(64) {
    start,done:sync.Atomic_Sema,
    worker:^thread.Thread,
    quit,commit,failed:bool,
    xs,tmp,dst:[]Elem,
    sum,carry:Elem,
}
Team :: [LANES]Chunk


combine :: #force_inline proc(a,b:Elem)->Elem{
    x,y:=a.u_re,a.u_im
    if b.q_rot&1!=0 {x,y= -y,x}
    if b.q_rot&2!=0 {x,y= -x,-y}
    return {(a.q_rot+b.q_rot)&3,x+b.u_re,y+b.u_im}
}
local :: proc(xs,tmp:[]Elem)->(Elem,bool){
    sum:Elem
    for v,i in xs {
        if v.q_rot>3||v.u_re< -LIMIT||v.u_re>LIMIT||v.u_im< -LIMIT||v.u_im>LIMIT {return {},false}
        sum=combine(sum,v)
        tmp[i]=sum
    }
    return sum,true
}
serial :: proc(xs,dst,tmp:[]Elem)->Receipt{
    n:=len(xs)
    if n<1||n>CAP||len(dst)!=n||len(tmp)<n{return refuse(PARALLEL_SCAN)}
    s,ok:=local(xs,tmp)
    if !ok{return refuse(PARALLEL_SCAN)}
    copy(dst,tmp[:n])
    return seal(PARALLEL_SCAN,0,u64(n),0,s.u_re,s.u_im,ops=n)
}
execute :: proc(w:^Chunk){
    if w.commit {
        if w.carry==(Elem{}) {copy(w.dst,w.tmp)}
        else {for v,j in w.tmp {w.dst[j]=combine(w.carry,v)}}
    } else {
        ok:bool
        w.sum,ok=local(w.xs,w.tmp)
        w.failed= !ok
    }
}
run_lane :: proc(w:^Chunk){
    for {
        await_token(&w.start)
        if w.quit{return}
        execute(w)
        sync.atomic_sema_post(&w.done)
    }
}
stop :: proc(t:^Team){
    for &w in t^[1:] {
        if w.worker!=nil {
            w.quit=true
            sync.atomic_sema_post(&w.start)
            thread.join(w.worker)
            thread.destroy(w.worker)
            w.worker=nil
        }
    }
}
launch :: proc(t:^Team)->bool{
    for &w in t^[1:] {
        w.quit=false
        w.worker=thread.create_and_start_with_poly_data(&w,run_lane)
        if w.worker==nil {stop(t);return false}
    }
    return true
}
blocked :: proc(t:^Team,xs,dst,tmp:[]Elem)->Receipt{
    n:=len(xs)
    if n<LANES||n>CAP||len(dst)!=n||len(tmp)<n||t[LANES-1].worker==nil{return refuse(PARALLEL_SCAN)}
    stride:=int((u64(n)*0xAAAAAAAB)>>34)
    for &w,i in t^ {
        l:=i*stride
        h:=n if i==LANES-1 else l+stride
        w.xs,w.tmp,w.dst=xs[l:h],tmp[l:h],dst[l:h]
        w.commit=false
        if i!=0 {sync.atomic_sema_post(&w.start)}
    }
    execute(&t[0])
    for &w in t^[1:] {await_token(&w.done)}
    total:Elem
    for &w in t^ {
        if w.failed{return refuse(PARALLEL_SCAN)}
        w.carry=total
        total=combine(total,w.sum)
    }
    for &w,i in t^ {
        w.commit=true
        if i!=0 {sync.atomic_sema_post(&w.start)}
    }
    execute(&t[0])
    for &w in t^[1:] {await_token(&w.done)}
    return seal(PARALLEL_SCAN,0,u64(n),0,total.u_re,total.u_im,ops=n+n-stride+LANES)
}
