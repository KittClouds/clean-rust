//! Incremental and independent clean NER execution paths.

use crate::assemble::{assemble_from_payloads, rebase_clean};
use crate::cache::{ContentCache, LocalMention, RegionPayload};
use crate::keys::ComputeKey;
use crate::pool::{ModelPool, NerJob, Order, ScheduleMetrics};
use crate::revision::Revision;
use crate::util::elapsed_micros;
use anyhow::{ensure, Context, Result};
use phoenix_gliner25::features::RawMention;
use serde::Serialize;
use std::{collections::HashMap, sync::Arc, time::Instant};

#[derive(Clone, Debug, Default, Serialize)]
pub struct PassStats {
    pub instances: usize,
    pub unique_compute_keys: usize,
    pub instance_cache_hits: usize,
    pub unique_cache_hits: usize,
    pub unique_computed: usize,
    /// Instances served by a computation another instance triggered in this pass.
    pub instances_deduplicated_in_pass: usize,
    pub windows_total: usize,
    pub windows_executed: usize,
    pub windows_avoided: usize,
    pub model_micros: u64,
    pub assemble_micros: u64,
    pub elapsed_micros: u64,
    pub schedule: ScheduleMetrics,
}

/// Plans which compute keys are absent from `cache` (no execution).
pub fn plan_misses(cache: &ContentCache, revision: &Revision) -> Vec<ComputeKey> {
    let mut seen = std::collections::BTreeSet::new();
    revision
        .regions
        .iter()
        .filter(|r| seen.insert(r.compute_key) && !cache.contains(&r.compute_key))
        .map(|r| r.compute_key)
        .collect()
}

pub fn incremental(
    pool: &mut ModelPool,
    cache: &mut ContentCache,
    revision: &Revision,
    labels: &[String],
    generation: u64,
) -> Result<(Vec<RawMention>, PassStats)> {
    incremental_interruptible(pool, cache, revision, labels, generation, None)
}

/// As `incremental`, but every completed region computation is committed to
/// the cache as it arrives, and an interruption can be injected. A failed
/// pass publishes nothing; its committed computations are reused on retry.
pub fn incremental_interruptible(
    pool: &mut ModelPool,
    cache: &mut ContentCache,
    revision: &Revision,
    labels: &[String],
    generation: u64,
    interrupt_after: Option<usize>,
) -> Result<(Vec<RawMention>, PassStats)> {
    let started = Instant::now();
    let mut stats = PassStats {
        instances: revision.regions.len(),
        windows_total: revision.regions.iter().map(|r| r.windows).sum(),
        ..Default::default()
    };
    // First instance per unique key, in document order.
    let mut first_instance = HashMap::<ComputeKey, usize>::new();
    let mut unique_order = Vec::new();
    for (index, region) in revision.regions.iter().enumerate() {
        if first_instance.insert(region.compute_key, index).is_none() {
            unique_order.push(region.compute_key);
        }
    }
    stats.unique_compute_keys = unique_order.len();
    let mut jobs = Vec::new();
    let mut job_keys = Vec::new();
    for key in &unique_order {
        if cache.get(key, generation).is_some() {
            stats.unique_cache_hits += 1;
            continue;
        }
        let region = &revision.regions[first_instance[key]];
        jobs.push(NerJob {
            body: Arc::from(&revision.source[region.start..region.end]),
            estimated_words: region.words,
            tie_break: region.ordinal,
        });
        job_keys.push((*key, first_instance[key]));
    }
    let model_started = Instant::now();
    if !jobs.is_empty() {
        let mut computed = 0usize;
        let mut windows = 0usize;
        let schedule = pool.run_streaming(&jobs, Order::LargestFirst, interrupt_after, &mut |job, mentions| {
            let (key, instance) = job_keys[job];
            let region = &revision.regions[instance];
            let payload = pack(&mentions, region.bytes(), region.windows, labels)?;
            cache.insert(key, Arc::new(payload), generation);
            computed += 1;
            windows += region.windows;
            Ok(())
        })?;
        stats.schedule = schedule;
        stats.unique_computed = computed;
        stats.windows_executed = windows;
    }
    stats.model_micros = elapsed_micros(model_started);
    let computed: std::collections::HashSet<ComputeKey> = job_keys.iter().map(|(k, _)| *k).collect();
    for (index, region) in revision.regions.iter().enumerate() {
        if computed.contains(&region.compute_key) {
            if first_instance[&region.compute_key] != index {
                stats.instances_deduplicated_in_pass += 1;
            }
        } else {
            stats.instance_cache_hits += 1;
        }
    }
    stats.windows_avoided = stats.windows_total - stats.windows_executed;
    let assemble_started = Instant::now();
    let payloads = revision
        .regions
        .iter()
        .map(|r| cache.get(&r.compute_key, generation).context("payload missing after compute"))
        .collect::<Result<Vec<_>>>()?;
    let mentions = assemble_from_payloads(revision, &payloads, labels)?;
    stats.assemble_micros = elapsed_micros(assemble_started);
    stats.elapsed_micros = elapsed_micros(started);
    Ok((mentions, stats))
}

/// Independent clean rebuild: every instance is computed, nothing is cached
/// or deduplicated, and scheduling order differs from the incremental path.
pub fn clean(pool: &mut ModelPool, revision: &Revision) -> Result<(Vec<RawMention>, u64)> {
    let started = Instant::now();
    let jobs = revision
        .regions
        .iter()
        .map(|r| NerJob {
            body: Arc::from(&revision.source[r.start..r.end]),
            estimated_words: r.words,
            tie_break: r.ordinal,
        })
        .collect::<Vec<_>>();
    let (outputs, _) = pool.run(&jobs, Order::SmallestFirst)?;
    let mentions = rebase_clean(revision, outputs)?;
    Ok((mentions, elapsed_micros(started)))
}

fn pack(mentions: &[RawMention], body_len: usize, windows: usize, labels: &[String]) -> Result<RegionPayload> {
    let mut local = Vec::with_capacity(mentions.len());
    for m in mentions {
        ensure!(
            m.char_start <= m.char_end && m.char_end <= body_len,
            "region-local mention out of bounds"
        );
        let label_index = labels
            .iter()
            .position(|l| *l == m.field)
            .context("model returned a label outside the frozen schema")?;
        local.push(LocalMention {
            char_start: u32::try_from(m.char_start)?,
            char_end: u32::try_from(m.char_end)?,
            word_start: u32::try_from(m.word_start)?,
            word_end: u32::try_from(m.word_end)?,
            logit: m.logit,
            score: m.score,
            query_id: u16::try_from(m.query_id)?,
            label_index: u8::try_from(label_index)?,
        });
    }
    Ok(RegionPayload {
        windows: u32::try_from(windows)?,
        mentions: local.into_boxed_slice(),
    })
}
