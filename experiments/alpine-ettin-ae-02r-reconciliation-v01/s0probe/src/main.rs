//! Dumps ExactS0v2's full query posterior for every episode of a split, so an
//! independent implementation can compare probabilities and not only supports.
use alpine_ettin_ae02::exact_s0_v2::{ExactS0v2Machine, PriorMode, S0v2Config};
use alpine_ettin_ae02::world::Episode;
use std::io::{BufRead, Write};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let input = std::io::BufReader::new(std::fs::File::open(&args[1]).expect("open split"));
    let mut out = std::io::BufWriter::new(std::fs::File::create(&args[2]).expect("create"));
    for line in input.lines() {
        let line = line.expect("line");
        if line.trim().is_empty() {
            continue;
        }
        let ep: Episode = serde_json::from_str(&line).expect("episode");
        // Optional overrides for semantic probes; unset means the AE-02 defaults.
        let mut config = S0v2Config::default();
        if let Ok(v) = std::env::var("S0_CAP") {
            config.search_cap = v.parse().expect("S0_CAP");
        }
        if let Ok(v) = std::env::var("S0_RHO") {
            config.noise_model.correlation_rho = v.parse().expect("S0_RHO");
        }
        if std::env::var("S0_PRIOR").as_deref() == Ok("programs") {
            config.prior_mode = PriorMode::UniformOverPrograms;
        }
        let started = std::time::Instant::now();
        let mut s0 = ExactS0v2Machine::new(config);
        s0.observe_context(ep.containers_meta.clone(), ep.nonce_verbs.clone(), ep.eps_noise);
        for ev in &ep.support_events {
            s0.acquire(ev).expect("acquire");
        }
        for fb in &ep.feedback_events {
            let _ = s0.deliver_feedback(&fb.event_id, fb.final_obs.clone());
        }
        let p = s0.execute(&ep.query).expect("execute");
        let micros = started.elapsed().as_secs_f64() * 1e6;
        let row = serde_json::json!({
            "us": micros,
            "episode_id": ep.episode_id,
            "dist": p.world_distribution,
            "budget_hit": p.unresolved_budget_hit,
            "conflict": p.conflicting_support,
            "abstained": p.abstained,
            "underidentified": p.underidentified,
        });
        writeln!(out, "{row}").expect("write");
    }
}
