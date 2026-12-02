//! Borrowed mmap JSONL ingestion, SIMD byte search, compact offset records.
use hashbrown::HashSet;
use memchr::memmem;
use memmap2::Mmap;
use serde::{Deserialize, Serialize};
use std::{borrow::Cow, fs::File, io::{BufWriter, Write}, time::Instant};

#[derive(Deserialize)]
struct Entity<'a> {
    #[serde(borrow)] id: &'a str,
    #[serde(borrow)] name: &'a str,
    #[serde(borrow)] aliases: Vec<&'a str>,
}
#[derive(Deserialize)]
struct Schema<'a> { #[serde(borrow)] entities: Vec<Entity<'a>> }
#[derive(Deserialize)]
struct Input<'a> {
    #[serde(borrow)] id: &'a str,
    #[serde(borrow)] text: Cow<'a,str>,
    #[serde(borrow)] schema: Schema<'a>,
}
#[derive(Serialize)]
struct Mention<'a> { id: &'a str, start: usize, end: usize }
#[derive(Serialize)]
struct Output<'a> {
    id: &'a str, mentions: Vec<Mention<'a>>, parts: Vec<(usize,usize)>,
    issues: Vec<&'static str>, offset_unit: &'static str,
}
fn word(c: Option<char>) -> bool { c.is_some_and(|v| v.is_alphanumeric() || v=='_') }
fn scan<'a>(r: &'a Input<'a>) -> Output<'a> {
    let lower=r.text.to_lowercase();
    // Lowercase may change UTF-8 width. Do not return corrupted offsets.
    let same_width=lower.len()==r.text.len();
    let mut mentions=Vec::new(); let mut seen=HashSet::new();
    for e in &r.schema.entities {
        for name in std::iter::once(&e.name).chain(e.aliases.iter()) {
            let needle=name.to_lowercase();
            let hay=if same_width { lower.as_str() } else { r.text.as_ref() };
            let target=if same_width { needle.as_str() } else { *name };
            for start in memmem::find_iter(hay.as_bytes(),target.as_bytes()) {
                let end=start+target.len();
                if !hay.is_char_boundary(start) || !hay.is_char_boundary(end) {continue;}
                if word(hay[..start].chars().next_back()) || word(hay[end..].chars().next()) {continue;}
                if seen.insert((e.id,start,end)) {mentions.push(Mention{id:e.id,start,end});}
            }
        }
    }
    mentions.sort_unstable_by_key(|m| (m.start,usize::MAX-m.end));
    let mut parts=Vec::new();let mut issues=Vec::new();let mut q=None;let mut a=0;let mut escaped=false;
    for (i,c) in r.text.char_indices() {
        if escaped {escaped=false;continue;}
        if c=='\\' {escaped=true;continue;}
        match c {
            '“' if q.is_none()=>q=Some('”'),
            '”' if q==Some('”')=>q=None,
            '”' if q.is_none()=>issues.push("STRAY_CLOSING_QUOTE"),
            '"' if q==Some('"')=>q=None,
            '"' if q.is_none()=>q=Some('"'),
            _=>{}
        }
        if q.is_none() && matches!(c,'.'|'\n'|';') {
            let z=i+c.len_utf8();parts.push((a,z));a=z;
        }
    }
    if a<r.text.len() {parts.push((a,r.text.len()));}
    if q.is_some() {issues.push("UNTERMINATED_QUOTE");}
    if memmem::find(r.text.as_bytes(),"â€”".as_bytes()).is_some() {issues.push("MOJIBAKE_PUNCTUATION");}
    Output{id:r.id,mentions,parts,issues,offset_unit:"utf8-byte"}
}
fn main() -> Result<(),Box<dyn std::error::Error>> {
    let args:Vec<_>=std::env::args_os().collect();
    if args.len()!=3 {return Err("usage: frizz-v08-scan input.jsonl create-only-output.jsonl".into());}
    let file=File::open(&args[1])?;
    // SAFETY: caller supplies an immutable retained spool, never modified during scan.
    let bytes=unsafe {Mmap::map(&file)?};
    let out=std::fs::OpenOptions::new().write(true).create_new(true).open(&args[2])?;
    let mut out=BufWriter::with_capacity(1<<20,out);let start=Instant::now();let mut rows=0;
    for line in bytes.split(|b| *b==b'\n') {
        if line.iter().all(u8::is_ascii_whitespace) {continue;}
        let input:Input<'_>=serde_json::from_slice(line)?;
        serde_json::to_writer(&mut out,&scan(&input))?;out.write_all(b"\n")?;rows+=1;
    }
    out.flush()?;eprintln!("rows={rows} seconds={:.6}",start.elapsed().as_secs_f64());Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    fn fixture(s:&str)->Input<'_> {Input{id:"x",text:Cow::Borrowed(s),schema:Schema{entities:vec![Entity{id:"a",name:"Devon",aliases:vec![]}]}}}
    #[test] fn directional_quotes() {
        assert!(scan(&fixture("“Devon\nconfirmed.”")).issues.is_empty());
        assert_eq!(scan(&fixture("Devon ” confirmed.")).issues,vec!["STRAY_CLOSING_QUOTE"]);
        assert_eq!(scan(&fixture("“Devon confirmed.")).issues,vec!["UNTERMINATED_QUOTE"]);
    }
    #[test] fn fidelity() {
        let r=fixture("Devon possesses a key.\nDevon waits;");let s=scan(&r);
        assert_eq!(s.parts.iter().map(|&(a,z)| &r.text[a..z]).collect::<String>(),r.text.as_ref());
        assert_eq!(s.mentions.len(),2);
        assert!(scan(&fixture("Record â€” Devon")).issues.contains(&"MOJIBAKE_PUNCTUATION"));
    }
    #[test] fn boundaries() {assert!(scan(&fixture("Devonshire")).mentions.is_empty());}
}
