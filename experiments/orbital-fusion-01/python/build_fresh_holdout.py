"""Construct a fresh, unexposed bounded evaluation corpus for ORBITAL Fusion I (zero overlap with GF-I/II E01..E22 or t00..t17)."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
DATA.mkdir(parents=True, exist_ok=True)


FRESH_ENTITIES = [
    (
        "F01",
        "camp_scheduling",
        "Boreal token bucket",
        "enforces burst-safe ingress caps across concurrent worker queues",
        "built with lock-free 64-bit nanosecond atomic token refill counters in Rust",
        "verified across 16-thread burst replay sustaining 0.4 percent tail jitter at 100k RPS",
        "violated under clock skew when OS sleep granularity exceeded 15 milliseconds",
        "proposes that monotonic TSC stamps stabilize burst refill without kernel syscalls",
        "replaced legacy timer wheel accounting with inline batch credit deduction on dequeue",
    ),
    (
        "F02",
        "camp_storage",
        "Halcyon slab allocator",
        "partitions fixed-stride arenas to eliminate external heap fragmentation",
        "structured as size-classed bitmask slabs over thread-local 2 MiB hugepages",
        "measured 99.4 percent slab utilization across 48-hour mixed allocation traces",
        "failed when long-lived jumbo buffers pinned half-empty superblocks in RAM",
        "predicts that remote free bitmasks coalesce cross-thread returns in one CAS pass",
        "revised slab reclamation to evacuate sparse arenas when live density drops below 25 percent",
    ),
    (
        "F03",
        "camp_consensus",
        "Saffron lease arbiter",
        "grants time-bounded primary read authority without per-read quorum roundtrips",
        "encoded via hardware monotonic lease counters piggybacked onto Raft heartbeats",
        "maintained zero stale reads across 50 simulated asymmetric link blackouts",
        "broken after VM live-migration froze guest monotonic clocks for four seconds",
        "hypothesizes that hypervisor pause notifications can fence leases before drift accumulates",
        "hardened lease renewal to abort primary local reads upon missed watchdog ticks",
    ),
    (
        "F04",
        "camp_verification",
        "Basalt Merkle seal",
        "binds incremental chunk manifests with canonical SHA-256 verification roots",
        "realized through binary balanced tree hashing over 4 KiB immutable byte frames",
        "detected single-bit corruption across 10 TB archival cold-storage scrub passes",
        "invalidated on legacy BigEndian exports that hashed unaligned struct padding bytes",
        "conjectures that streamed AVX-512 multi-buffer hashing hides verification CPU cost",
        "updated manifest encoder to emit deterministic little-endian canonical headers",
    ),
    (
        "F05",
        "camp_routing",
        "Cobalt congestion pacer",
        "throttles RPC fan-out dynamically from observed ECN mark density",
        "implemented as an AIMD window controller sampling RTT quantiles per peer",
        "reduced incast packet drops by 88 percent during multi-shard scatter-gather",
        "oscillated severely when bursty micro-batches triggered delayed RTT inflation",
        "suggests EWMA slope damping will prevent synchronized window collapse under burst load",
        "switched feedback loop to smoothed minimum-RTT baselines over 200 millisecond epochs",
    ),
    (
        "F06",
        "camp_indexing",
        "Ochre posting cursor",
        "intersects sorted inverted block lists using SIMD gallop skip tables",
        "backed by 128-integer delta-varint blocks with aligned min-max block headers",
        "accelerated multi-term conjunct queries 6.2x over naive scalar merge loops",
        "degraded below linear scan when query selectivity exceeded 45 percent of documents",
        "postulates adaptive bitmap fallback above 8 percent posting density maximizes throughput",
        "converted high-frequency term bitmaps to roar-packed container intersections",
    ),
    (
        "F07",
        "camp_memory",
        "Meridian ring journal",
        "streams fixed-size audit frames through circular NVMe submission rings",
        "constructed using io_uring registered bounce buffers aligned to 512-byte sectors",
        "sustained 3.1 GB/s sequential durability bandwidth at 42 microseconds median sync",
        "stalled cleanly when queue-depth exhaustion blocked metadata checkpoint flushes",
        "expects dedicated high-priority metadata submission lanes eliminate flush starvation",
        "separated checkpoint metadata writes onto a reserved 64-entry SQ ring",
    ),
    (
        "F08",
        "camp_execution",
        "Zephyr fiber multiplexer",
        "schedules stackless continuation tasks across NUMA-pinned executor shards",
        "compiled into fixed-frame futures polled inside work-stealing chase-lev deques",
        "achieved 14 million context switches per second across 32 pinned cores",
        "starved background compaction fibers under adversarial tight yield loops",
        "anticipates bounded cooperative yield budgets guarantee fairness without preemptive signals",
        "inserted deterministic polling quotas triggering cross-shard work migration after 64 steps",
    ),
]

TEMPLATES = {
    "t20_causal_clause": {
        "root_concept": "Because downstream invariants depend on it, {ent} establishes that {root_txt}.",
        "impl": "Under concrete deployment, the realization of {ent} is {impl_txt}.",
        "sup": "Empirically backing {ent}, controlled validation was {sup_txt}.",
        "ref": "Demonstrating a boundary failure for {ent}, testing showed it was {ref_txt}.",
        "hyp": "Looking ahead for {ent}, engineers formulate the hypothesis that it {hyp_txt}.",
        "corr": "Following field postmortem, the corrective design of {ent} {corr_txt}.",
    },
    "t21_operational_frame": {
        "root_concept": "Regarding core guarantee, {ent} maintains that it {root_txt}.",
        "impl": "Physically in systems code, {ent} is {impl_txt}.",
        "sup": "Quantitative audit on {ent}: {sup_txt}.",
        "ref": "Rebuttal counterexample against {ent}: {ref_txt}.",
        "hyp": "Open design conjecture around {ent}: {hyp_txt}.",
        "corr": "Amended protocol rule for {ent}: {corr_txt}.",
    },
    "t22_adversarial_passive": {
        "root_concept": "What {ent} fundamentally guarantees is that this mechanism {root_txt}.",
        "impl": "How {ent} executes at runtime is {impl_txt}.",
        "sup": "What substantiates {ent} experimentally was {sup_txt}.",
        "ref": "Where {ent} broke under stress was {ref_txt}.",
        "hyp": "What remains conjectured about {ent} {hyp_txt}.",
        "corr": "How {ent} was patched in revision is that engineers {corr_txt}.",
    },
    "t23_dense_clause": {
        "root_concept": "{ent} — core principle: {root_txt}.",
        "impl": "{ent} — mechanism layout: {impl_txt}.",
        "sup": "{ent} — observed verification: {sup_txt}.",
        "ref": "{ent} — documented falsification: {ref_txt}.",
        "hyp": "{ent} — untested prediction: {hyp_txt}.",
        "corr": "{ent} — shipped remediation: {corr_txt}.",
    },
}

UNRELATED_PROBES = [
    ("A01", "Atmospheric ozone absorption peaks strongly inside the Hartley ultraviolet band between 200 and 310 nanometers."),
    ("A02", "Sourdough starter fermentation balances wild Saccharomyces yeasts with heterofermentative lactic acid bacteria."),
    ("A03", "Copper-nickel alloys resist seawater biofouling better than unalloyed carbon steel hulls."),
    ("A04", "Stratospheric winds reverse direction every roughly twenty-eight months during the quasi-biennial oscillation."),
    ("A05", "Basalt columnar jointing forms orthogonal hexagonal prisms during slow conductive cooling of lava flows."),
    ("A06", "Byzantine mosaic tesserae tilt slightly outward to scatter candlelight evenly across nave domes."),
    ("A07", "Acoustic impedance mismatches reflect incident ultrasound pulses cleanly across tissue boundaries."),
    ("A08", "Boreal peatlands accumulate organic carbon slowly because cold waterlogged soils inhibit aerobic decay."),
]


def main() -> None:
    items = []
    for eid, camp, ent_name, root_txt, impl_txt, sup_txt, ref_txt, hyp_txt, corr_txt in FRESH_ENTITIES:
        role_map = {
            "root_concept": root_txt,
            "impl": impl_txt,
            "sup": sup_txt,
            "ref": ref_txt,
            "hyp": hyp_txt,
            "corr": corr_txt,
        }
        for tid, tpl_map in TEMPLATES.items():
            grp = f"fresh_holdout__{eid}__{tid}"
            for role, pat in tpl_map.items():
                text = pat.format(
                    ent=ent_name,
                    root_txt=root_txt,
                    impl_txt=impl_txt,
                    sup_txt=sup_txt,
                    ref_txt=ref_txt,
                    hyp_txt=hyp_txt,
                    corr_txt=corr_txt,
                )
                items.append(
                    {
                        "item_id": f"{grp}__{role}",
                        "split": "fresh_holdout",
                        "campaign": camp,
                        "entity_id": eid,
                        "entity_name": ent_name,
                        "template_id": tid,
                        "role": role,
                        "group_id": grp,
                        "text": text,
                    }
                )
    for aid, txt in UNRELATED_PROBES:
        items.append(
            {
                "item_id": f"fresh_unrelated__{aid}",
                "split": "fresh_unrelated",
                "campaign": "camp_distractor",
                "entity_id": aid,
                "entity_name": aid,
                "template_id": "t20_causal_clause",
                "role": "distractor",
                "group_id": f"fresh_unrelated__{aid}",
                "text": txt,
            }
        )
    out = {
        "schema": "orbital.fresh-holdout-corpus/v1",
        "items": items,
        "queries": [],
    }
    path = DATA / "fresh_holdout_corpus.json"
    path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {len(items)} items -> {path}")


if __name__ == "__main__":
    main()
