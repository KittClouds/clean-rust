use chiasma_bci00r::{
    certify_transition, score_delta_upper, MutationReceipt, RowEdit, SourceId, SourceSnapshot,
};
use std::fs::File;
use std::io::{BufRead, BufReader, Write};

fn parse_bits(text: &str) -> Result<Vec<u32>, String> {
    if text == "-" {
        return Ok(Vec::new());
    }
    text.split(',')
        .map(|part| u32::from_str_radix(part, 16).map_err(|e| e.to_string()))
        .collect()
}

fn parse_source(text: &str) -> Result<SourceId, String> {
    if text.len() != 64 {
        return Err("source id must contain 64 hex digits".to_owned());
    }
    let mut source = [0u8; 32];
    for (index, byte) in source.iter_mut().enumerate() {
        *byte =
            u8::from_str_radix(&text[index * 2..index * 2 + 2], 16).map_err(|e| e.to_string())?;
    }
    Ok(source)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let input = std::env::args()
        .nth(1)
        .ok_or("usage: emit-fixtures INPUT.tsv OUTPUT.jsonl")?;
    let output = std::env::args()
        .nth(2)
        .ok_or("usage: emit-fixtures INPUT.tsv OUTPUT.jsonl")?;
    let reader = BufReader::new(File::open(input)?);
    let mut writer = std::io::BufWriter::new(File::create(output)?);
    let mut count = 0usize;

    for line in reader.lines() {
        let line = line?;
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let fields: Vec<&str> = line.split('\t').collect();
        if fields.len() != 9 {
            return Err(format!("expected 9 TSV fields, got {}", fields.len()).into());
        }
        let source_id = parse_source(fields[1])?;
        let from_generation: u64 = fields[2].parse()?;
        let to_generation: u64 = fields[3].parse()?;
        let row_id: u32 = fields[4].parse()?;
        let old = parse_bits(fields[5])?;
        let new = parse_bits(fields[6])?;
        let query = parse_bits(fields[7])?;
        let requested = parse_bits(fields[8])?;
        if old.is_empty() || old.len() != new.len() || old.len() != query.len() {
            return Err(format!("invalid fixture dimensions: {}", fields[0]).into());
        }

        let before = SourceSnapshot::new(source_id, from_generation, 1, old.len() as u32, &old)?;
        let after = SourceSnapshot::new(source_id, to_generation, 1, new.len() as u32, &new)?;
        let receipt = MutationReceipt {
            source_id,
            from_generation,
            to_generation,
            edits: vec![RowEdit {
                row_id,
                old_bits: old.clone(),
                new_bits: new.clone(),
            }],
        };
        let certificate = certify_transition(before, after, &receipt)?;
        let l1 = certificate.row_bounds()[0].realized_l1_upper();
        let score = score_delta_upper(&certificate, row_id, &query)?;
        let bits_csv = |values: &[u32]| -> String {
            values
                .iter()
                .map(|value| format!("{value:08x}"))
                .collect::<Vec<_>>()
                .join(",")
        };

        writeln!(
            writer,
            "{{\"case\":\"{}\",\"source_id\":\"{}\",\"from_generation\":{},\"to_generation\":{},\"row_id\":{},\"old_bits\":\"{}\",\"new_bits\":\"{}\",\"query_bits\":\"{}\",\"requested_bits\":\"{}\",\"realized_l1_upper_bits\":\"{:016x}\",\"score_delta_upper_bits\":\"{:016x}\"}}",
            fields[0], fields[1], from_generation, to_generation, row_id,
            bits_csv(&old), bits_csv(&new), bits_csv(&query), bits_csv(&requested),
            l1.to_bits(), score.to_bits()
        )?;
        count += 1;
    }
    writer.flush()?;
    eprintln!("emitted {count} candidate records");
    Ok(())
}
