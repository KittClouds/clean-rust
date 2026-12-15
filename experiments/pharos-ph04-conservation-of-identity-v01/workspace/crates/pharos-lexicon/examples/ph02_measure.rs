//! PH-02 measurement pass (amendment section 10). Run in release:
//!
//!     cargo run --release --example ph02_measure -- 1000 25000
//!
//! Every segment is timed with a monotonic clock. The aggregate experimental expenditure, from
//! the first measured segment to the last, must stay under the frozen 900-second ceiling; the
//! harness stops early rather than exceed it. Output is one JSON document on stdout.

use dragonfly_alex::ScopeKey;
use pharos_lexicon::authority::fixture::FixtureAuthority;
use pharos_lexicon::{
    AcquisitionBudget, AuthorityEntry, AuthorityInstance, Change, IdentityAuthority,
    LexicalProfile, Lifecycle, PharosLexicon, PreparedSource, SourceBinding,
};
use std::time::{Duration, Instant};

const CEILING: Duration = Duration::from_secs(900);
const WARMUP: usize = 3;
const OBSERVATIONS: usize = 7;

struct Clock {
    started: Instant,
}

impl Clock {
    fn ensure_budget(&self, phase: &str) {
        if self.started.elapsed() >= CEILING {
            eprintln!("ceiling reached before {phase}; stopping");
            std::process::exit(3);
        }
    }
}

fn entry(i: u64) -> AuthorityEntry {
    AuthorityEntry {
        local_id: i,
        label: format!("Entity {i:06} Archive"),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    }
}

fn stats(mut samples: Vec<f64>) -> String {
    let n = samples.len();
    samples.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    let median = samples[n / 2];
    format!(
        "{{\"median_ms\": {median:.4}, \"min_ms\": {:.4}, \"max_ms\": {:.4}, \"observations\": {n}}}",
        samples[0],
        samples[n - 1]
    )
}

fn ms(d: Duration) -> f64 {
    d.as_secs_f64() * 1000.0
}

fn sample<F: FnMut() -> f64>(mut f: F) -> Vec<f64> {
    for _ in 0..WARMUP {
        f();
    }
    (0..OBSERVATIONS).map(|_| f()).collect()
}

fn text_of_kib(identities: u64) -> String {
    let mut s = String::with_capacity(1100);
    let mut i = 0u64;
    while s.len() < 1024 {
        let id = (i * 7919) % identities.max(1);
        s.push_str(&format!("The Entity {id:06} Archive held records. "));
        i += 1;
    }
    s
}

fn main() {
    let clock = Clock {
        started: Instant::now(),
    };
    let args: Vec<String> = std::env::args().skip(1).collect();
    // `resync-only` runs only the resynchronisation segment, to keep a targeted re-measurement
    // inside the remaining experimental budget.
    let resync_only = args.iter().any(|a| a == "resync-only");
    let populations: Vec<u64> = args
        .iter()
        .filter(|a| a.as_str() != "resync-only")
        .map(|a| a.parse().expect("population size"))
        .collect();
    let populations = if populations.is_empty() {
        vec![1_000, 25_000]
    } else {
        populations
    };

    let registry =
        AuthorityInstance::new("registry-a", "phoenix.registry.entity/v1").expect("instance");
    let mut results = Vec::new();

    for &n in &populations {
        clock.ensure_budget("population");
        let mut owner = FixtureAuthority::new(registry.clone());
        owner.commit((1..=n).map(|i| Change::Upsert(entry(i))).collect());

        // Authority snapshot preparation and full registration with generation construction.
        let t = Instant::now();
        let snapshot = owner.snapshot().expect("snapshot");
        let snapshot_ms = ms(t.elapsed());

        let t = Instant::now();
        let mut lex = PharosLexicon::new(LexicalProfile::v2()).expect("profile");
        lex.register(&owner).expect("register");
        let register_ms = ms(t.elapsed());
        let t = Instant::now();
        let gen = lex.build_generation().expect("build");
        let build_ms = ms(t.elapsed());
        let surfaces = gen.surface_count();
        drop(snapshot);

        if resync_only {
            clock.ensure_budget("resynchronisation");
            let t = Instant::now();
            lex.resynchronise(&owner).expect("resync");
            lex.build_generation().expect("rebuild after resync");
            let resync_ms = ms(t.elapsed());
            results.push(format!(
                "  {{\n    \"identities\": {n},\n    \"surfaces_before\": {surfaces},\n    \"register_ms_single\": {register_ms:.4},\n    \"generation_build_ms_single\": {build_ms:.4},\n    \"resynchronise_ms_single\": {resync_ms:.4}\n  }}"
            ));
            continue;
        }

        let text = text_of_kib(n);
        let budget = AcquisitionBudget::FROZEN;
        let scope = ScopeKey::default();

        // Source preparation over the same kilobyte.
        let prep = sample(|| {
            let t = Instant::now();
            let p = PreparedSource::prepare(&text);
            std::hint::black_box(p);
            ms(t.elapsed())
        });

        // Literal recognition (evidence), over the generation, without the mirror.
        let recog = sample(|| {
            let t = Instant::now();
            let ev = lex
                .recognise_in(&gen, &text, &scope, &SourceBinding::Unbound, budget)
                .expect("recognise");
            std::hint::black_box(ev);
            ms(t.elapsed())
        });

        // Selection over one evidence record.
        let ev = lex
            .recognise_in(&gen, &text, &scope, &SourceBinding::Unbound, budget)
            .expect("recognise");
        let select = sample(|| {
            let t = Instant::now();
            let s = lex.select(&ev).expect("select");
            std::hint::black_box(s);
            ms(t.elapsed())
        });

        // Recognition-relevant mutation: a new identity, then sync and rebuild.
        let mut relevant = Vec::new();
        for next in (n + 1)..(n + 1 + (OBSERVATIONS + WARMUP) as u64) {
            clock.ensure_budget("recognition-relevant mutation");
            owner.commit(vec![Change::Upsert(entry(next))]);
            let t = Instant::now();
            lex.sync(&owner).expect("sync");
            lex.build_generation().expect("rebuild");
            relevant.push(ms(t.elapsed()));
        }
        let relevant: Vec<f64> = relevant.into_iter().skip(WARMUP).collect();

        // Metadata-only mutation: governance toggled, then sync and rebuild. Recognition unchanged.
        let mut toggle = false;
        let metadata = sample(|| {
            clock.ensure_budget("metadata-only mutation");
            toggle = !toggle;
            let governs = if toggle {
                vec!["coordinator-b".to_owned()]
            } else {
                Vec::new()
            };
            owner.commit(vec![Change::Govern(governs)]);
            let t = Instant::now();
            lex.sync(&owner).expect("sync");
            lex.build_generation().expect("rebuild");
            ms(t.elapsed())
        });

        // Full authoritative resynchronisation of the population.
        clock.ensure_budget("resynchronisation");
        let t = Instant::now();
        lex.resynchronise(&owner).expect("resync");
        lex.build_generation().expect("rebuild after resync");
        let resync_ms = ms(t.elapsed());

        results.push(format!(
            "  {{\n    \"identities\": {n},\n    \"surfaces\": {surfaces},\n    \"snapshot_ms\": {snapshot_ms:.4},\n    \"register_ms_single\": {register_ms:.4},\n    \"generation_build_ms_single\": {build_ms:.4},\n    \"prepare_1kib\": {},\n    \"recognise_1kib\": {},\n    \"select_1kib\": {},\n    \"recognition_relevant_mutation\": {},\n    \"metadata_only_mutation\": {},\n    \"resynchronise_ms_single\": {resync_ms:.4}\n  }}",
            stats(prep),
            stats(recog),
            stats(select),
            stats(relevant),
            stats(metadata),
        ));
    }

    println!(
        "{{\n  \"harness\": \"ph02_measure\",\n  \"profile\": \"pharos-lexical v2\",\n  \"build\": \"release (run with --release)\",\n  \"warmups\": {WARMUP},\n  \"observations\": {OBSERVATIONS},\n  \"aggregate_elapsed_s\": {:.3},\n  \"ceiling_s\": 900,\n  \"populations\": [\n{}\n  ]\n}}",
        clock.started.elapsed().as_secs_f64(),
        results.join(",\n")
    );
}
