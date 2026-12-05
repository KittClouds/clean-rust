//! Diagnostic probe for the GEN-ACQ M04.1b G-E (G3 cross-axis composition) regressions:
//! prints where each witness sits in the pool, menu and pack for frozen GEN vs a GEN-ACQ arm.
//! Read-only; writes nothing.

use std::fs::File;
use std::io::BufReader;
use std::path::PathBuf;

use gen_engine::acq_v01::COMPOUND_R1;
use gen_engine::{
    AcqV01Config, AtlasPacket, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine,
    QueryPlan, TelemetryOff,
};

fn main() -> anyhow::Result<()> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../genesis-gen-00/data/gen00-t1-diagnostic-ge-v02.json");
    let p: AtlasPacket = serde_json::from_reader(BufReader::new(File::open(path)?))?;
    let mut r1 = AcqV01Config::parent(FrozenProfile::Gen, "M04.1b-r1");
    r1.compound = Some(COMPOUND_R1);
    let gen = GenEngine::build(&p.passages, p.multi_field, FrozenProfile::Gen);
    let acq = GenEngine::build_acq(&p.passages, p.multi_field, r1).map_err(anyhow::Error::msg)?;
    let wanted: Vec<String> = std::env::args().skip(1).collect();
    for q in p
        .queries
        .iter()
        .filter(|q| wanted.is_empty() || wanted.contains(&q.query_id))
        .take(3)
    {
        println!("== {} {:?}", q.query_id, q.text);
        for (name, engine) in [("GEN", &gen), ("M04.1b-r1", &acq)] {
            let mut ws = engine.workspace();
            let mut off = TelemetryOff;
            let plan = QueryPlan {
                query: &q.text,
                pool: CandidatePoolPolicy::LegacyForMenuDepth(p.primary_depth),
                menu_depth: p.primary_depth,
                budget: DeliveryBudget {
                    items: p.item_budget,
                    bytes: p.byte_budget,
                    tokens: p.token_budget,
                },
            };
            let scored = engine
                .acquire_score(plan, &mut ws, &mut off)
                .map_err(anyhow::Error::msg)?;
            let groups = scored.group_count();
            let mut pool = Vec::new();
            scored.candidate_tiers_into(&mut pool);
            let selected = scored.select_menu(&mut off);
            let menu = selected.ids().to_vec();
            let out = selected.pack(&q.witness_alternatives, &q.semantic_foils, &mut off);
            println!(
                "  {name}: groups={groups} pool={} menu={} packed={} complete={}",
                pool.len(),
                menu.len(),
                out.packed_ids().len(),
                out.summary.complete
            );
            for alt in &q.witness_alternatives {
                for w in alt {
                    let pr = pool.iter().position(|x| x.0 == w.passage_id);
                    let score = pr.map(|i| pool[i].1);
                    let mr = menu.iter().position(|&x| x == w.passage_id);
                    let pk = out.packed_ids().contains(&w.passage_id);
                    let text = &p
                        .passages
                        .iter()
                        .find(|x| x.id == w.passage_id)
                        .unwrap()
                        .text;
                    println!("    witness {} pool_rank={pr:?} score={score:?} menu_rank={mr:?} packed={pk} att={} {:?}", w.passage_id, w.requires_attachment, text);
                }
            }
            for (i, x) in pool.iter().take(6).enumerate() {
                let text = &p.passages.iter().find(|d| d.id == x.0).unwrap().text;
                println!("    pool#{i} {} {:.3} {:?}", x.0, x.1, text);
            }
        }
    }
    Ok(())
}
