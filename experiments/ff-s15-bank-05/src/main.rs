mod allocation;
mod inquiry;
mod schema;
mod solve;
#[cfg(test)]
mod tests;
mod world;

use anyhow::{Context, Result, bail};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufWriter, Write},
    time::Instant,
};

#[global_allocator]
static ALLOCATOR: allocation::Measured = allocation::Measured;

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("bench") if args.len() == 4 => {
            use std::sync::atomic::Ordering;
            let row: schema::Row = serde_json::from_value(
                serde_json::from_slice::<schema::Strict>(&std::fs::read(&args[2])?)?.0,
            )?;
            let f = schema::parse(&row.input_text, row.view)?;
            let w = world::World::new(&f);
            let (states, _) = w.completions()?;
            let offered: Vec<_> = f
                .offered_actions
                .iter()
                .map(|id| f.actions.iter().position(|a| &a.id == id).unwrap())
                .collect();
            let repetitions = args[3].parse::<u64>()?;
            anyhow::ensure!(repetitions > 0, "BENCH_DOSE");
            let start = Instant::now();
            allocation::ENABLED.store(true, Ordering::Relaxed);
            for _ in 0..repetitions {
                for s in &states {
                    for i in &offered {
                        std::hint::black_box(
                            w.step(std::hint::black_box(s), std::hint::black_box(*i)),
                        );
                        std::hint::black_box(w.permitted(s, *i));
                    }
                }
            }
            allocation::ENABLED.store(false, Ordering::Relaxed);
            let elapsed = start.elapsed().as_secs_f64();
            let allocations = allocation::ALLOCATIONS.load(Ordering::Relaxed);
            anyhow::ensure!(allocations == 0, "TRANSITION_ALLOCATION_REGRESSION");
            println!(
                "{}",
                json!({
                    "lane": f.lane,
                    "repetitions": repetitions,
                    "transition_calls": repetitions * states.len() as u64 * offered.len() as u64,
                    "seconds": elapsed,
                    "allocations": allocations,
                    "allocated_bytes": allocation::BYTES.load(Ordering::Relaxed)
                })
            );
        }
        Some("batch") if args.len() == 4 => {
            let file = File::open(&args[2])?;
            let mmap = unsafe { memmap2::MmapOptions::new().map(&file)? };
            let mut out = BufWriter::with_capacity(1024 * 1024, File::create_new(&args[3])?);
            let start = Instant::now();
            let mut rows = 0usize;
            let mut offset = 0usize;
            let mut times = Vec::new();
            let mut max_states = 0u64;
            let (mut wrapper_seconds, mut parse_seconds, mut solve_seconds, mut serialization_seconds) =
                (0.0, 0.0, 0.0, 0.0);
            for end in memchr::memchr_iter(b'\n', &mmap).chain(std::iter::once(mmap.len())) {
                let line = &mmap[offset..end];
                offset = end + 1;
                if line.is_empty() {
                    continue;
                }
                let wrapper_start = Instant::now();
                let row: schema::Row =
                    serde_json::from_value(serde_json::from_slice::<schema::Strict>(line)?.0)?;
                wrapper_seconds += wrapper_start.elapsed().as_secs_f64();
                let t = Instant::now();
                let frame = schema::parse(&row.input_text, row.view)
                    .with_context(|| format!("root={} view={}", row.root_id, row.view))?;
                parse_seconds += t.elapsed().as_secs_f64();
                let solve_start = Instant::now();
                let result = solve::solve(&frame)
                    .with_context(|| format!("root={} view={}", row.root_id, row.view))?;
                solve_seconds += solve_start.elapsed().as_secs_f64();
                times.push(t.elapsed().as_secs_f64());
                max_states =
                    max_states.max(result["evidence"]["reachable_states"].as_u64().unwrap());
                let serialization_start = Instant::now();
                serde_json::to_writer(
                    &mut out,
                    &json!({"root_id": row.root_id, "view": row.view, "result": result}),
                )?;
                out.write_all(b"\n")?;
                serialization_seconds += serialization_start.elapsed().as_secs_f64();
                rows += 1;
            }
            out.flush()?;
            times.sort_by(f64::total_cmp);
            let percentile = |q: f64| {
                times
                    .get(((times.len().saturating_sub(1)) as f64 * q) as usize)
                    .copied()
            };
            eprintln!(
                "{}",
                json!({
                    "rows": rows,
                    "elapsed_seconds": start.elapsed().as_secs_f64(),
                    "compute_seconds": times.iter().sum::<f64>(),
                    "wrapper_parse_seconds": wrapper_seconds,
                    "public_frame_parse_seconds": parse_seconds,
                    "planning_and_result_seconds": solve_seconds,
                    "result_serialization_seconds": serialization_seconds,
                    "latency_p50_seconds": percentile(0.5),
                    "latency_p95_seconds": percentile(0.95),
                    "latency_p99_seconds": percentile(0.99),
                    "max_reachable_states": max_states,
                    "gpu_used": false
                })
            );
        }
        Some("solve") if args.len() == 4 => {
            let view = args[2].parse::<u8>()?;
            let text = std::fs::read_to_string(&args[3])?;
            let f = schema::parse(&text, view)?;
            serde_json::to_writer_pretty(std::io::stdout(), &solve::solve(&f)?)?;
        }
        Some("row") if args.len() == 3 => {
            let v: Value = serde_json::from_slice::<schema::Strict>(&std::fs::read(&args[2])?)?.0;
            let row: schema::Row = serde_json::from_value(v)?;
            serde_json::to_writer_pretty(
                std::io::stdout(),
                &solve::solve(&schema::parse(&row.input_text, row.view)?)?,
            )?;
        }
        _ => bail!(
            "Usage: bank-v5-engine batch INPUTS.jsonl NEW_OUTPUT.jsonl | solve VIEW FRAME.txt | row ROW.json | bench ROW.json REPETITIONS"
        ),
    }
    Ok(())
}
