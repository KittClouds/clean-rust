package main
import "core:fmt"

utf8_valid :: proc(data:[]u8,chunk:int)->bool{
    masks:=blm_build_utf8_masks()
    st:u8
    for start:=0;start<len(data);start+=chunk {
        for v in data[start:min(start+chunk,len(data))] {
            if masks[st][v>>6]&(u64(1)<<uint(v&63))==0 {return false}
            st=blm_utf8_next_state(st,v)
        }
    }
    return st==0
}
encode :: proc(v:u8)->Elem{
    return {v>>6,i64(v)-128,i64(v&15)-8}
}
patches :: proc(data:[]u8,chunk:int,events:[]Elem,ends:[]int)->int{
    bs:Blm_Boundary_Stream
    n:=0
    sum:Elem
    for start:=0;start<len(data);start+=chunk {
        for v,j in data[start:min(start+chunk,len(data))] {
            i:=start+j
            f:=[2]i32{i32(v)-128,64}
            emitted,fire:=blm_boundary_stream_step(&bs,f[:],f[:],0,16)
            assert(emitted==(i>0))
            if emitted&&fire {
                events[n],ends[n]=sum,i
                n+=1
                sum={}
            }
            sum=combine(sum,encode(v))
        }
    }
    last,_:=blm_boundary_stream_flush(&bs,16)
    if last {
        events[n],ends[n]=sum,len(data)
        n+=1
    }
    return n
}
main :: proc(){
    text:=[]u8{65,195,134,230,188,162,240,159,166,138}
    for chunk in 1..=len(text) {assert(utf8_valid(text,chunk))}
    assert(!utf8_valid([]u8{0xc0,0x80},1))
    assert(!utf8_valid([]u8{0xf0,0x9f},1))
    assert(!utf8_valid([]u8{0xed,0xa0,0x80},2))
    data:=make([]u8,CAP)
    xs:=make([]Elem,CAP)
    dst:=make([]Elem,CAP)
    tmp:=make([]Elem,CAP)
    events:=make([]Elem,CAP)
    ends:=make([]int,CAP)
    defer delete(data)
    defer delete(xs)
    defer delete(dst)
    defer delete(tmp)
    defer delete(events)
    defer delete(ends)
    seed:=u64(2026122631)
    for &v,i in data {
        seed=seed*6364136223846793005+1442695040888963407
        v=u8(i) if i<256 else u8(seed>>56)
        xs[i]=encode(v)
    }
    team:Team
    assert(launch(&team))
    defer stop(&team)
    assert(blocked(&team,xs,dst,tmp).status_u8==0)
    a,b:i64
    q:u8
    for v,i in data {
        for _ in 0..<int(v>>6) {a,b= -b,a}
        q=(q+(v>>6))&3
        a+=i64(v)-128
        b+=i64(v&15)-8
        assert(dst[i]==Elem{q,a,b})
    }
    for chunk in ([]int{1,7,1024,4093,CAP}) {
        n:=patches(data,chunk,events,ends)
        assert(blocked(&team,events[:n],xs[:n],tmp).status_u8==0)
        expected:=0
        last_end:=0
        for i in 1..=len(data) {
            boundary:=i==len(data)||i-last_end==16
            if !boundary {
                boundary=(int(data[i-1])-128)*(int(data[i])-128)+4096<0
            }
            if boundary {
                assert(expected<n&&ends[expected]==i)
                last_end=i
                expected+=1
            }
        }
        assert(expected==n)
        prev:=0
        for end,i in ends[:n] {
            assert(end>prev&&end-prev<=16&&xs[i]==dst[end-1])
            prev=end
        }
        assert(prev==CAP)
        fmt.printfln("%d,%d,%d,%d,%d,%d",chunk,CAP,n,q,a,b)
    }
}

