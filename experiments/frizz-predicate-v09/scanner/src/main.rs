//! Immutable mmap spools; SIMD search; zero-copy where JSON permits it.
use hashbrown::HashSet;
use memchr::memmem;
use memmap2::Mmap;
use serde::{Deserialize,Serialize};
use std::{borrow::Cow,fs::File,io::{BufWriter,Write},time::Instant};
#[derive(Deserialize)]
struct Entity<'a> {
    #[serde(borrow)] id:Cow<'a,str>,
    #[serde(borrow)] name:Cow<'a,str>,
    #[serde(borrow)] aliases:Vec<Cow<'a,str>>,
}
#[derive(Deserialize)]
struct Schema<'a>{#[serde(borrow)] entities:Vec<Entity<'a>>}
#[derive(Deserialize)]
struct Input<'a>{
    #[serde(borrow)] id:Cow<'a,str>,
    #[serde(borrow)] text:Cow<'a,str>,
    #[serde(borrow)] schema:Schema<'a>,
}
#[derive(Serialize)]
struct Mention<'a>{id:&'a str,start:usize,end:usize}
#[derive(Serialize)]
struct Output<'a>{id:&'a str,mentions:Vec<Mention<'a>>,parts:Vec<(usize,usize)>,issues:Vec<&'static str>,offset_unit:&'static str}
fn word(c:Option<char>)->bool{c.is_some_and(|v|v.is_alphanumeric()||v=='_')}
fn scan<'a>(r:&'a Input<'a>)->Output<'a>{
    let lower=r.text.to_lowercase();let same_width=lower.len()==r.text.len();
    let mut mentions=Vec::new();let mut seen=HashSet::new();
    for e in &r.schema.entities{
        for name in std::iter::once(&e.name).chain(e.aliases.iter()){
            if name.is_empty(){continue;}
            let needle=name.to_lowercase();let hay=if same_width{lower.as_str()}else{r.text.as_ref()};
            let target=if same_width{needle.as_str()}else{name.as_ref()};
            for start in memmem::find_iter(hay.as_bytes(),target.as_bytes()){
                let end=start+target.len();
                if !hay.is_char_boundary(start)||!hay.is_char_boundary(end){continue;}
                if word(hay[..start].chars().next_back())||word(hay[end..].chars().next()){continue;}
                if seen.insert((e.id.as_ref(),start,end)){mentions.push(Mention{id:e.id.as_ref(),start,end});}
            }
        }
    }
    mentions.sort_unstable_by_key(|m|(m.start,usize::MAX-m.end));
    let mut parts=Vec::new();let mut issues=Vec::new();let mut quote=None;let mut start=0;let mut escaped=false;
    for(i,c)in r.text.char_indices(){
        if escaped{escaped=false;continue;}if c=='\\'{escaped=true;continue;}
        match c{
            '“' if quote.is_none()=>quote=Some('”'),
            '”' if quote==Some('”')=>quote=None,
            '”' if quote.is_none()=>issues.push("STRAY_CLOSING_QUOTE"),
            '"' if quote==Some('"')=>quote=None,
            '"' if quote.is_none()=>quote=Some('"'),_=>{}
        }
        if quote.is_none()&&matches!(c,'.'|';'|'\n'){
            let end=i+c.len_utf8();parts.push((start,end));start=end;
        }
    }
    if start<r.text.len(){parts.push((start,r.text.len()));}
    if quote.is_some(){issues.push("UNTERMINATED_QUOTE");}
    if memmem::find(r.text.as_bytes(),"â€”".as_bytes()).is_some(){issues.push("MOJIBAKE_PUNCTUATION");}
    if r.text.contains('\u{fffd}'){issues.push("REPLACEMENT_CODEPOINT");}
    Output{id:r.id.as_ref(),mentions,parts,issues,offset_unit:"utf8-byte"}
}
fn main()->Result<(),Box<dyn std::error::Error>>{
    let args:Vec<_>=std::env::args_os().collect();if args.len()!=3{return Err("usage: frizz-v09-scan input.jsonl create-only-output.jsonl".into());}
    let file=File::open(&args[1])?;
    // SAFETY: caller retains an immutable spool for the whole mapping lifetime.
    let bytes=unsafe{Mmap::map(&file)?};let out=std::fs::OpenOptions::new().write(true).create_new(true).open(&args[2])?;
    let mut out=BufWriter::with_capacity(1<<20,out);let tick=Instant::now();let mut rows=0;
    for line in bytes.split(|b|*b==b'\n'){
        if line.iter().all(u8::is_ascii_whitespace){continue;}
        let r:Input<'_>=serde_json::from_slice(line)?;serde_json::to_writer(&mut out,&scan(&r))?;out.write_all(b"\n")?;rows+=1;
    }
    out.flush()?;eprintln!("rows={rows} seconds={:.6}",tick.elapsed().as_secs_f64());Ok(())
}
#[cfg(test)]mod tests{
    use super::*;
    fn fixture(s:&str)->Input<'_>{Input{id:Cow::Borrowed("x"),text:Cow::Borrowed(s),schema:Schema{entities:vec![Entity{id:Cow::Borrowed("a"),name:Cow::Borrowed("Mira"),aliases:vec![]}]}}}
    #[test]fn quote_direction(){assert!(scan(&fixture("“Mira\nconfirmed.”")).issues.is_empty());assert_eq!(scan(&fixture("Mira.”")).issues,vec!["STRAY_CLOSING_QUOTE"]);assert_eq!(scan(&fixture("“Mira" )).issues,vec!["UNTERMINATED_QUOTE"]);}
    #[test]fn fidelity(){let r=fixture("Mira has a key.\nMira waits;");let s=scan(&r);assert_eq!(s.parts.iter().map(|&(a,z)|&r.text[a..z]).collect::<String>(),r.text.as_ref());assert_eq!(s.mentions.len(),2);}
    #[test]fn boundaries(){assert!(scan(&fixture("Miram" )).mentions.is_empty());}
    #[test]fn escaped_identity(){let r:Input<'_>=serde_json::from_str(r#"{"id":"x","text":"Mira \"M\" has a key","schema":{"entities":[{"id":"m","name":"Mira \"M\"","aliases":[]}]}}"#).unwrap();assert_eq!(scan(&r).mentions.len(),1);}
}
