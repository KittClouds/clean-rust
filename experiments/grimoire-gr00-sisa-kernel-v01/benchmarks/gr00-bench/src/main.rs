//! GR-00 A5 engineering benchmarks of the frozen kernel. Measurement only.
//! Prints one tab-separated row per measurement.
use grimoire_k0::registry::{Member, Registry};
use grimoire_k0::signature::Signature;
use grimoire_k0::store::{AdmitRequest, Store, TrustedHarness};
use grimoire_k0::syntax::parse_prop;
use grimoire_k0::types::{Literal, Type};
use grimoire_k0::validate::validate_closed;
use grimoire_k0::{canon, eval, fixture};
use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::Instant;

struct Counting;
static ALLOCS: AtomicUsize = AtomicUsize::new(0);
static LIVE: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Relaxed);
        let live = LIVE.fetch_add(layout.size(), Relaxed) + layout.size();
        PEAK.fetch_max(live, Relaxed);
        System.alloc(layout)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE.fetch_sub(layout.size(), Relaxed);
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

/// `batch` calls per sample keep sub-microsecond operations above timer resolution.
fn measure<T>(name: &str, size: &str, batch: usize, mut f: impl FnMut() -> T) {
    let start = Instant::now();
    black_box(f());
    let cold = start.elapsed().as_nanos() as f64;
    for _ in 0..batch.min(200) {
        black_box(f());
    }
    let mut samples = Vec::with_capacity(400);
    let budget = Instant::now();
    while samples.len() < 400 && (samples.len() < 30 || budget.elapsed().as_millis() < 700) {
        let t = Instant::now();
        for _ in 0..batch {
            black_box(f());
        }
        samples.push(t.elapsed().as_nanos() as f64 / batch as f64);
    }
    let before = ALLOCS.load(Relaxed);
    black_box(f());
    let allocs = ALLOCS.load(Relaxed) - before;
    samples.sort_by(f64::total_cmp);
    let q = |p: f64| samples[((samples.len() - 1) as f64 * p) as usize];
    let mean = samples.iter().sum::<f64>() / samples.len() as f64;
    println!(
        "{name}\t{size}\t{cold:.0}\t{:.1}\t{:.1}\t{:.1}\t{:.0}\t{allocs}\t{}\t{batch}",
        q(0.50),
        q(0.95),
        q(0.99),
        1e9 / mean,
        samples.len()
    );
}

struct World {
    reg: Registry,
    store: Store,
}

/// `entities` members in domain `d`, `predicates` signatures, `contexts` evidence contexts.
/// With `contradictory`, every admitted atom has both polarities.
fn world(entities: usize, predicates: usize, contexts: usize, contradictory: bool) -> World {
    let mut reg = Registry::new();
    for i in 0..entities {
        reg.declare_entity(&format!("e{i}")).unwrap();
    }
    for i in 0..predicates {
        let sig = Signature::new(&format!("P{i}"), 1, vec![("x".into(), Type::Entity)]).unwrap();
        reg.declare_predicate(sig).unwrap();
    }
    let members: Vec<Member> = (0..entities).map(|i| Member::Entity(format!("e{i}"))).collect();
    let numbers: Vec<Member> = (0..entities as u64).map(|i| Member::Lit(Literal::U64(i))).collect();
    for c in 0..contexts {
        let ctx = format!("c{c}");
        reg.declare_domain(&ctx, "d", Type::Entity, true, members.clone()).unwrap();
        if c == 0 {
            reg.declare_domain(&ctx, "n", Type::U64, true, numbers.clone()).unwrap();
        }
    }
    reg.publish().unwrap();
    let mut store = Store::default();
    let harness = TrustedHarness::acquire("bench");
    for c in 0..contexts {
        let ctx = format!("c{c}");
        let admitted = if c == 0 { entities } else { entities.min(8) };
        for i in 0..admitted {
            let atom = format!("(rel P0@1 (x (ref e{i})))");
            for (k, positive) in [(0, true), (1, false)].iter().take(if contradictory { 2 } else { 1 }) {
                store
                    .admit(&harness, &reg, &AdmitRequest {
                        context: &ctx,
                        receipt: &format!("r{i}-{k}"),
                        positive: *positive,
                        atom: &atom,
                        generation: 1,
                        source: "owner:bench",
                    })
                    .unwrap();
            }
        }
    }
    World { reg, store }
}

fn conjunction(atoms: usize) -> String {
    if atoms == 1 {
        return "(rel P0@1 (x (ref e0)))".into();
    }
    let parts: Vec<String> = (0..atoms)
        .map(|i| format!("(not (equal (value u64 0) (value u64 {i})))"))
        .collect();
    format!("(and {})", parts.join(" "))
}

fn ask(w: &World, text: &str) -> eval::AskReport {
    eval::ask(&w.reg, &w.store, "c0", 1, 1_000_000, text, "bench").unwrap()
}

fn main() {
    println!("name\tsize\tcold_ns\tp50_ns\tp95_ns\tp99_ns\tops_per_s\tallocs_per_op\tsamples\tbatch");
    let w = world(16, 16, 1, false);
    let snap = w.reg.snapshot(1).unwrap();

    for atoms in [1usize, 16, 128, 300] {
        let text = conjunction(atoms);
        let size = format!("operands={atoms}");
        let batch = if atoms > 100 { 5 } else { 200 };
        let cp = validate_closed(&text, snap, "c0").unwrap();
        let normal = canon::normalize(cp.prop());
        let referenced = canon::referenced_predicates(cp.prop());
        let semantic = canon::semantic_identity(cp.canonical(), snap, &referenced);
        measure("decode_text", &size, batch, || parse_prop(&text).unwrap());
        measure("static_validation_incl_decode_and_canonical", &size, batch, || {
            validate_closed(&text, snap, "c0").unwrap()
        });
        measure("canonicalization", &size, batch, || canon::normalize(cp.prop()));
        measure("canonical_serialization", &size, batch, || canon::encode(&normal));
        measure("semantic_hash", &size, batch, || {
            canon::semantic_identity(cp.canonical(), snap, &referenced)
        });
        measure("instance_hash", &size, 200, || {
            canon::instance_identity(&semantic, "c0", 1, 16, 1, "bench")
        });
        let steps = ask(&w, &text).steps;
        measure("ask_end_to_end", &format!("{size};steps={steps}"), batch, || ask(&w, &text));
    }

    for contradictory in [false, true] {
        let tag = if contradictory { "contradictory" } else { "positive" };
        for predicates in [10usize, 100, 1000, 10000] {
            let w = world(16, predicates, 1, contradictory);
            let size = format!("predicates={predicates};{tag}");
            let snap = w.reg.snapshot(1).unwrap();
            let key = format!("P{}@1", predicates / 2);
            measure("registry_lookup", &size, 1000, || snap.predicate(&key).is_some());
            measure("atomic_ask", &size, 100, || ask(&w, "(rel P0@1 (x (ref e0)))"));
        }
        for domain in [1usize, 16, 256, 4096] {
            let w = world(domain, 4, 1, contradictory);
            let size = format!("domain={domain};{tag}");
            let batch = if domain > 100 { 3 } else { 50 };
            let atom = canon::canonical(validate_closed("(rel P0@1 (x (ref e0)))", w.reg.snapshot(1).unwrap(), "c0").unwrap().prop()).unwrap();
            let state = w.store.context("c0").unwrap();
            measure("evidence_lookup", &size, 20, || state.status(&atom, state.evidence_generation()));
            let q = "(exists $x d (rel P0@1 (x $x)))";
            let steps = ask(&w, q).steps;
            measure("quantification", &format!("{size};steps={steps}"), batch, || ask(&w, q));
            let find = "(find $x d (rel P0@1 (x $x)))";
            measure("find", &size, batch, || {
                eval::find(&w.reg, &w.store, "c0", 1, 1_000_000, find, "bench").unwrap()
            });
        }
    }

    for contexts in [1usize, 16, 256] {
        let w = world(16, 16, contexts, true);
        measure("atomic_ask", &format!("contexts={contexts};contradictory"), 100, || {
            ask(&w, "(rel P0@1 (x (ref e0)))")
        });
    }

    for size in [10usize, 100, 1000, 10000] {
        let mut base = world(16, size, 1, false).reg;
        base.declare_entity("late").unwrap();
        measure("publication_incl_registry_clone", &format!("predicates={size}"), 1, || {
            let mut reg = base.clone();
            reg.publish().unwrap();
            reg
        });
        measure("historical_snapshot_access", &format!("predicates={size}"), 1000, || {
            base.snapshot(1).unwrap().generation
        });
    }

    let text = include_str!("../../../fixtures/h03-contexts-v03.gr00");
    measure("native_fixture_end_to_end", "h03", 1, || fixture::run_text(text).unwrap());

    println!("#peak_heap_bytes\t{}", PEAK.load(Relaxed));
    println!("#persistent_bytes\t0 (the kernel has no persistence)");
}
