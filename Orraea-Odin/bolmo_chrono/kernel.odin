package main
import "core:sync"
import "core:thread"

CAP :: 1<<20
LANES :: 6
State :: struct {x,y:i32, q,end:u32}
#assert(size_of(State)==16)
DENSE :: 0
ENDS :: 1
FINAL :: 2
Arms := [?]string{"raw_all","raw_all_6","raw_ends","bolmo_materialized","patch_fused","patch_6","raw_final","patch_final","raw_ends_6","branchless_ends","branchless_ends_6","patch_all","patch_all_6","patch_packed","raw_inplace_6","patch_inplace_6","raw_reduce_6","patch_reduce_6"}
Tasks := [?]int{DENSE,DENSE,ENDS,ENDS,ENDS,ENDS,FINAL,FINAL,ENDS,ENDS,ENDS,DENSE,DENSE,ENDS,DENSE,DENSE,FINAL,FINAL}
parallel :: proc(k:int)->bool{return k==1||k==5||k==8||k==10||k==12||k>=14}
scratch :: proc(k:int)->bool{return k==3||parallel(k)&&k<14}

compose :: #force_inline proc(a,b:State)->State{
    x,y:=a.x,a.y
    if b.q&1!=0 {x,y= -y,x}
    if b.q&2!=0 {x,y= -x,-y}
    return {x+b.x,y+b.y,(a.q+b.q)&3,b.end}
}
event :: #force_inline proc(v:u8,end:int)->State{
    return {i32(v)-128,i32(v&15)-8,u32(v>>6),u32(end)}
}
natural :: #force_inline proc(a,b:u8)->bool{
    return (i32(a)-128)*(i32(b)-128)< -4096
}

materialize :: proc(src:[]u8,dst,tmp:[]State)->int{
    bs:Blm_Boundary_Stream
    n:=0
    s:State
    for v,i in src {
        f:=[2]i32{i32(v)-128,64}
        emitted,fire:=blm_boundary_stream_step(&bs,f[:],f[:],0,16)
        if emitted&&fire {
            tmp[n]=s
            n+=1
            s={}
        }
        s=compose(s,event(v,i+1))
    }
    last,_:=blm_boundary_stream_flush(&bs,16)
    assert(last)
    tmp[n]=s
    n+=1
    s={}
    for v,i in tmp[:n] {s=compose(s,v);dst[i]=s}
    return n
}

scan :: proc(src:[]u8,base:int,dst:[]State,$task:int,$patch:bool)->int{
    s:State
    when patch {part:State}
    when patch||task==ENDS {start:=0}
    when task==ENDS {n:=0}
    for v,i in src {
        e:=event(v,base+i+1)
        when patch {part=compose(part,e)}
        else {s=compose(s,e)}
        when task==DENSE {
            when patch {dst[i]=compose(s,part)}
            else {dst[i]=s}
        }
        when patch||task==ENDS {
            if i+1==len(src)||i+1-start==16||natural(v,src[i+1]){
                when patch {s=compose(s,part);part={}}
                when task==ENDS {dst[n]=s;n+=1}
                start=i+1
            }
        }
    }
    when task==DENSE {return len(src)} else when task==FINAL {dst[0]=s;return 1} else {return n}
}

Lane :: struct #align(64){
    start,done:sync.Atomic_Sema,
    worker:^thread.Thread,
    src:[]u8,
    tmp,dst:[]State,
    base,count,arm:int,
    carry:State,
    reduced:[1]State,
    quit,commit:bool,
}
Team :: [LANES]Lane
execute :: proc(w:^Lane){
    if w.commit {
        if w.base==0 {if w.arm<14 {copy(w.dst,w.tmp[:w.count])}}
        else {for v,i in w.tmp[:w.count] {w.dst[i]=compose(w.carry,v)}}
    } else {
        switch w.arm {
        case 16:w.count=scan(w.src,w.base,w.reduced[:],FINAL,false)
        case 17:w.count=scan(w.src,w.base,w.reduced[:],FINAL,true)
        case 1,14:w.count=scan(w.src,w.base,w.tmp,DENSE,false)
        case 5:w.count=scan(w.src,w.base,w.tmp,ENDS,true)
        case 10:w.count=branchless(w.src,w.base,w.tmp)
        case 12,15:w.count=scan(w.src,w.base,w.tmp,DENSE,true)
        case 8:w.count=scan(w.src,w.base,w.tmp,ENDS,false)
        }
    }
}
wait_one :: proc(s:^sync.Atomic_Sema){
    for _ in 0..<512 {
        if sync.atomic_load(&s.count)>0 {break}
        sync.cpu_relax()
    }
    sync.atomic_sema_wait(s)
}
worker :: proc(w:^Lane){
    for {
        wait_one(&w.start)
        if w.quit{return}
        execute(w)
        sync.atomic_sema_post(&w.done)
    }
}
close :: proc(t:^Team){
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
open_team :: proc(t:^Team){
    for &w in t^[1:] {
        w.quit=false
        w.worker=thread.create_and_start_with_poly_data(&w,worker)
        if w.worker==nil {close(t);panic("worker")}
    }
}
dispatch :: proc(t:^Team){
    for &w in t^[1:] {sync.atomic_sema_post(&w.start)}
    execute(&t[0])
    for &w in t^[1:] {wait_one(&w.done)}
}
run :: proc(t:^Team,k:int,src:[]u8,dst,tmp:[]State)->int{
    n:=len(src)
    if n<1||n>CAP||k<0||k>=len(Arms){return 0}
    if len(dst)<(1 if Tasks[k]==FINAL else n){return 0}
    if scratch(k)&&len(tmp)<n {return 0}
    if k==13&&len(tmp)<((n+1)>>1){return 0}
    switch k {
    case 9:return branchless(src,0,dst)
    case 11:return scan(src,0,dst,DENSE,true)
    case 13:return packed(src,dst,tmp)
    case 0:return scan(src,0,dst,DENSE,false)
    case 2:return scan(src,0,dst,ENDS,false)
    case 3:return materialize(src,dst,tmp)
    case 4:return scan(src,0,dst,ENDS,true)
    case 6:return scan(src,0,dst,FINAL,false)
    case 7:return scan(src,0,dst,FINAL,true)
    }
    if t==nil||t[1].worker==nil {return 0}
    if n<LANES {
        if k>=14 {fallback:=[4]int{0,11,6,7};return run(t,fallback[k-14],src,dst,tmp)}
        if k==1 {return scan(src,0,dst,DENSE,false)}
    }
    cuts:[LANES+1]int
    cuts[LANES]=n
    for i in 1..<LANES {
        pos:=int((u64(n*i)*0xAAAAAAAB)>>34)
        if k!=1&&k!=14&&k!=16 {
            stop:=min(n,pos+128)
            for pos<stop&&pos>0&&!natural(src[pos-1],src[pos]) {pos+=1}
            if pos==stop||pos<=cuts[i-1] {
                if k==10 {return branchless(src,0,dst)}
                if k==17 {return scan(src,0,dst,FINAL,true)}
                if k==12||k==15 {return scan(src,0,dst,DENSE,true)}
                if k==5 {return scan(src,0,dst,ENDS,true)}
                return scan(src,0,dst,ENDS,false)
            }
        }
        if pos<=cuts[i-1] {return scan(src,0,dst,DENSE,false)}
        cuts[i]=pos
    }
    for &w,i in t^ {
        l,h:=cuts[i],cuts[i+1]
        w.src=src[l:h]
        if k>=16 {w.tmp=w.reduced[:]}
        else if k>=14 {w.tmp=dst[l:h]}
        else {w.tmp=tmp[l:h]}
        w.arm,w.base,w.commit=k,l,false
    }
    dispatch(t)
    s:State
    if k>=16 {
        for &w in t^ {s=compose(s,w.reduced[0])}
        dst[0]=s
        return 1
    }
    used:=0
    for &w in t^ {
        w.carry=s
        s=compose(s,w.tmp[w.count-1])
        w.dst=dst[used:used+w.count]
        used+=w.count
        w.commit=true
    }
    dispatch(t)
    return used
}




branchless :: proc(src:[]u8,base:int,dst:[]State)->int{
    s:State
    n,last:=0,0
    for v,i in src[:len(src)-1] {
        s=compose(s,event(v,base+i+1))
        dst[n]=s
        cut:=natural(v,src[i+1])| (i+1-last==16)
        last=i+1 if cut else last
        n+=int(cut)
    }
    dst[n]=compose(s,event(src[len(src)-1],base+len(src)))
    return n+1
}

packed :: proc(src:[]u8,dst,tmp:[]State)->int{
    words:=(cast([^]u64)raw_data(tmp))[:len(src)]
    start,n:=0,0
    part:State
    for v,i in src {
        part=compose(part,event(v,i+1))
        if i+1==len(src)||i+1-start==16||natural(v,src[i+1]){
            words[n]=u64(part.x+2048)|(u64(part.y+2048)<<13)|(u64(part.q)<<26)|(u64(i+1)<<28)
            start=i+1
            part={}
            n+=1
        }
    }
    s:State
    for word,i in words[:n] {
        s=compose(s,{i32(word&8191)-2048,i32((word>>13)&8191)-2048,u32((word>>26)&3),u32(word>>28)})
        dst[i]=s
    }
    return n
}


