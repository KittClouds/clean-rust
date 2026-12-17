use abyss_chiasma_folded_eye_f01_r::fixed::{apply_sparse, Edit, Fixed};
use std::env;
use std::fs::File;
use std::io::{BufRead, BufReader};

fn parse_bits_csv(s: &str) -> Result<Vec<u32>, String> {
    if s.is_empty() { return Ok(Vec::new()); }
    s.split(',').map(|x| u32::from_str_radix(x, 16).map_err(|e| e.to_string())).collect()
}

fn parse_edits(s: &str) -> Result<Vec<Edit>, String> {
    if s.is_empty() { return Ok(Vec::new()); }
    s.split(',').map(|part| {
        let (i, b) = part.split_once(':').ok_or("edit syntax")?;
        Ok(Edit {
            index: i.parse::<usize>().map_err(|e| e.to_string())?,
            bits: u32::from_str_radix(b, 16).map_err(|e| e.to_string())?,
        })
    }).collect()
}

fn run(path: &str) -> Result<(), String> {
    let file = File::open(path).map_err(|e| e.to_string())?;
    let mut count = 0usize;
    for line in BufReader::new(file).lines() {
        let line = line.map_err(|e| e.to_string())?;
        if line.is_empty() { continue; }
        let fields: Vec<&str> = line.split('|').collect();
        if fields.len() != 7 { return Err("fixture row must have 7 fields".into()); }
        let population = fields[0];
        let case_id = fields[1].parse::<u32>().map_err(|e| e.to_string())?;
        let dim = fields[2].parse::<usize>().map_err(|e| e.to_string())?;
        let mut q = parse_bits_csv(fields[3])?;
        let mut x = parse_bits_csv(fields[4])?;
        if q.len() != dim || x.len() != dim { return Err("dimension mismatch".into()); }
        let q_edits = parse_edits(fields[5])?;
        let x_edits = parse_edits(fields[6])?;
        let before576 = Fixed::<18>::recompute(&q, &x).map_err(|e| e.to_string())?;
        let before640 = Fixed::<20>::recompute(&q, &x).map_err(|e| e.to_string())?;
        let mut after576 = before576;
        let mut after640 = before640;
        let mut q640 = q.clone();
        let mut x640 = x.clone();
        let touched576 = apply_sparse(&mut q, &mut x, &q_edits, &x_edits, &mut after576)
            .map_err(|e| e.to_string())?;
        let touched640 = apply_sparse(&mut q640, &mut x640, &q_edits, &x_edits, &mut after640)
            .map_err(|e| e.to_string())?;
        if touched576 != touched640 { return Err("width arm touch mismatch".into()); }
        println!(
            "{{\"population\":\"{}\",\"case\":{},\"dim\":{},\"touched\":{},\"before576\":\"{}\",\"after576\":\"{}\",\"before640\":\"{}\",\"after640\":\"{}\",\"before_bits\":\"{:08x}\",\"after_bits\":\"{:08x}\"}}",
            population, case_id, dim, touched576,
            before576.to_hex(), after576.to_hex(),
            before640.to_hex(), after640.to_hex(),
            before576.round_to_f32_bits(), after576.round_to_f32_bits()
        );
        count += 1;
    }
    eprintln!("processed_rows={count}");
    Ok(())
}

fn main() {
    let path = env::args().nth(1).unwrap_or_else(|| {
        eprintln!("usage: f01r-native <fixture.tsv>");
        std::process::exit(2);
    });
    if let Err(error) = run(&path) {
        eprintln!("refused: {error}");
        std::process::exit(1);
    }
}
