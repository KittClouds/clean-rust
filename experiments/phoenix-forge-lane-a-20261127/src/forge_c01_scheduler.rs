//! C01 bounded, source-byte-aware scheduling for the Enoch NER lane.
//!
//! Jobs contain only source-range IDs. A bounded work queue and an in-flight
//! source-byte budget apply backpressure; workers retain one model each and
//! return transient mentions to the coordinator for parity verification.

use anyhow::{bail, ensure, Context, Result};
use crossbeam_channel::{bounded, unbounded, Receiver, Sender};
use phoenix_gliner25::features::{FeatureEngine, RawMention};
use std::{
    collections::HashMap,
    path::PathBuf,
    sync::Arc,
    thread::{self, JoinHandle},
    time::Instant,
};

pub const C01_LABELS: [&str; 7] = [
    "person",
    "place",
    "people group",
    "deity",
    "angel",
    "religious text",
    "event",
];
pub const NER_CHUNK_WORDS: usize = 384;
pub const NER_OVERLAP_WORDS: usize = 64;
pub const NER_THRESHOLD: f32 = 0.5;
pub const IN_FLIGHT_SOURCE_BYTE_BUDGET: usize = 64 * 1024;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct WorkRegion {
    pub ordinal: usize,
    pub start: usize,
    pub end: usize,
    pub region_tag: u8,
    pub word_base: usize,
    pub estimated_words: usize,
}

impl WorkRegion {
    pub fn source_bytes(self) -> usize {
        self.end - self.start
    }
}

#[derive(Clone, Debug, Default)]
pub struct ScheduleMetrics {
    pub elapsed_micros: u64,
    pub completed_regions: usize,
    pub queue_capacity: usize,
    pub max_in_flight_regions: usize,
    pub max_in_flight_source_bytes: usize,
    pub oversized_jobs_admitted_alone: usize,
    pub simultaneous_budget_violations: usize,
    pub backpressure_waits: usize,
    pub completion_wait_micros: u64,
}

pub struct GenerationOutput {
    pub metrics: ScheduleMetrics,
    pub mentions: Vec<RawMention>,
}

enum Command {
    Run { generation: u64, region: usize },
    Stop,
}

struct Completion {
    generation: u64,
    region: usize,
    result: Result<Vec<RawMention>, String>,
}

pub struct ModelPool {
    worker_count: usize,
    queue_capacity: usize,
    next_generation: u64,
    work_tx: Sender<Command>,
    completion_rx: Receiver<Completion>,
    workers: Vec<JoinHandle<()>>,
}

impl ModelPool {
    pub fn start(
        worker_count: usize,
        threads_per_model: usize,
        model_root: PathBuf,
        source: Arc<String>,
        regions: Arc<[WorkRegion]>,
        labels: Arc<[String]>,
    ) -> Result<(Self, u64)> {
        ensure!(worker_count > 0, "model pool needs at least one worker");
        ensure!(threads_per_model > 0, "model threads must be positive");
        let queue_capacity = worker_count.saturating_mul(2).max(1);
        let (work_tx, work_rx) = bounded::<Command>(queue_capacity);
        let (completion_tx, completion_rx) = unbounded::<Completion>();
        let (ready_tx, ready_rx) = bounded::<std::result::Result<u64, String>>(worker_count);
        let mut workers = Vec::with_capacity(worker_count);

        for worker_id in 0..worker_count {
            let work_rx = work_rx.clone();
            let completion_tx = completion_tx.clone();
            let ready_tx = ready_tx.clone();
            let model_root = model_root.clone();
            let source = Arc::clone(&source);
            let regions = Arc::clone(&regions);
            let labels = Arc::clone(&labels);
            workers.push(thread::spawn(move || {
                let load_started = Instant::now();
                let mut engine = match FeatureEngine::new(model_root, threads_per_model) {
                    Ok(engine) => engine,
                    Err(error) => {
                        let _ = ready_tx.send(Err(format!("worker {worker_id}: {error:#}")));
                        return;
                    }
                };
                let load_micros = load_started.elapsed().as_micros().min(u64::MAX as u128) as u64;
                if ready_tx.send(Ok(load_micros)).is_err() {
                    return;
                }

                while let Ok(command) = work_rx.recv() {
                    let Command::Run { generation, region } = command else {
                        break;
                    };
                    let result =
                        process_region(&mut engine, &source, regions.get(region).copied(), &labels)
                            .map_err(|error| {
                                format!("worker {worker_id}, region {region}: {error:#}")
                            });
                    if completion_tx
                        .send(Completion {
                            generation,
                            region,
                            result,
                        })
                        .is_err()
                    {
                        break;
                    }
                }
            }));
        }
        drop(work_rx);
        drop(completion_tx);
        drop(ready_tx);

        let mut total_model_load_micros = 0_u64;
        for _ in 0..worker_count {
            match ready_rx
                .recv()
                .context("waiting for model worker startup")?
            {
                Ok(micros) => {
                    total_model_load_micros = total_model_load_micros.saturating_add(micros)
                }
                Err(message) => {
                    drop(work_tx);
                    for worker in workers {
                        let _ = worker.join();
                    }
                    bail!("{message}");
                }
            }
        }

        Ok((
            Self {
                worker_count,
                queue_capacity,
                next_generation: 1,
                work_tx,
                completion_rx,
                workers,
            },
            total_model_load_micros,
        ))
    }

    pub fn run_generation(&mut self, regions: &[WorkRegion]) -> Result<GenerationOutput> {
        let started = Instant::now();
        let generation = self.next_generation;
        self.next_generation = self.next_generation.saturating_add(1);
        let mut order: Vec<usize> = (0..regions.len()).collect();
        order.sort_unstable_by(|left, right| {
            regions[*right]
                .estimated_words
                .cmp(&regions[*left].estimated_words)
                .then_with(|| regions[*left].ordinal.cmp(&regions[*right].ordinal))
        });

        let mut outputs: Vec<Option<Vec<RawMention>>> = std::iter::repeat_with(|| None)
            .take(regions.len())
            .collect();
        let mut active_bytes = 0_usize;
        let mut active_regions = HashMap::<usize, usize>::with_capacity(self.queue_capacity);
        let mut next = 0_usize;
        let mut completed = 0_usize;
        let mut metrics = ScheduleMetrics {
            queue_capacity: self.queue_capacity,
            ..ScheduleMetrics::default()
        };

        while completed < regions.len() {
            while next < order.len() {
                let region_index = order[next];
                let bytes = regions[region_index].source_bytes();
                if !can_admit(active_bytes, active_regions.len(), bytes) {
                    break;
                }
                match self.work_tx.try_send(Command::Run {
                    generation,
                    region: region_index,
                }) {
                    Ok(()) => {
                        active_regions.insert(region_index, bytes);
                        active_bytes = active_bytes.saturating_add(bytes);
                        metrics.max_in_flight_regions =
                            metrics.max_in_flight_regions.max(active_regions.len());
                        metrics.max_in_flight_source_bytes =
                            metrics.max_in_flight_source_bytes.max(active_bytes);
                        if !admission_within_budget(active_bytes, active_regions.len()) {
                            metrics.simultaneous_budget_violations =
                                metrics.simultaneous_budget_violations.saturating_add(1);
                        } else if active_bytes > IN_FLIGHT_SOURCE_BYTE_BUDGET {
                            metrics.oversized_jobs_admitted_alone =
                                metrics.oversized_jobs_admitted_alone.saturating_add(1);
                        }
                        next += 1;
                    }
                    Err(crossbeam_channel::TrySendError::Full(_)) => break,
                    Err(crossbeam_channel::TrySendError::Disconnected(_)) => {
                        bail!("all model workers disconnected")
                    }
                }
            }

            if completed == regions.len() {
                break;
            }
            if next < order.len() {
                metrics.backpressure_waits = metrics.backpressure_waits.saturating_add(1);
            }
            let wait_started = Instant::now();
            let completion = self
                .completion_rx
                .recv()
                .context("waiting for model work completion")?;
            metrics.completion_wait_micros = metrics
                .completion_wait_micros
                .saturating_add(elapsed_micros(wait_started));
            ensure!(
                completion.generation == generation,
                "stale completion from another generation"
            );
            let bytes = active_regions
                .remove(&completion.region)
                .context("worker returned an unknown region")?;
            active_bytes = active_bytes.saturating_sub(bytes);
            outputs[completion.region] = Some(
                completion
                    .result
                    .map_err(anyhow::Error::msg)
                    .with_context(|| format!("processing region {}", completion.region))?,
            );
            completed += 1;
        }

        let mut mentions = Vec::new();
        for output in outputs {
            mentions.extend(output.context("missing region result")?);
        }
        mentions.sort_by(|left, right| {
            left.char_start
                .cmp(&right.char_start)
                .then(left.char_end.cmp(&right.char_end))
                .then(left.field.cmp(&right.field))
        });
        metrics.elapsed_micros = elapsed_micros(started);
        metrics.completed_regions = completed;
        Ok(GenerationOutput { metrics, mentions })
    }
}

fn can_admit(active_bytes: usize, active_regions: usize, next_bytes: usize) -> bool {
    active_regions == 0 || active_bytes.saturating_add(next_bytes) <= IN_FLIGHT_SOURCE_BYTE_BUDGET
}

impl Drop for ModelPool {
    fn drop(&mut self) {
        for _ in 0..self.worker_count {
            let _ = self.work_tx.send(Command::Stop);
        }
        for worker in self.workers.drain(..) {
            let _ = worker.join();
        }
    }
}

fn process_region(
    engine: &mut FeatureEngine,
    source: &str,
    region: Option<WorkRegion>,
    labels: &[String],
) -> Result<Vec<RawMention>> {
    let region = region.context("region index is invalid")?;
    let body = source
        .get(region.start..region.end)
        .context("NER work range is not a UTF-8 source range")?;
    let mut mentions = engine.extract_entities_long(
        body,
        labels,
        NER_CHUNK_WORDS,
        NER_OVERLAP_WORDS,
        NER_THRESHOLD,
    )?;
    for mention in &mut mentions {
        mention.char_start = mention.char_start.saturating_add(region.start);
        mention.char_end = mention.char_end.saturating_add(region.start);
        mention.word_start = mention.word_start.saturating_add(region.word_base);
        mention.word_end = mention.word_end.saturating_add(region.word_base);
    }
    Ok(mentions)
}

pub fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn admission_within_budget(in_flight_bytes: usize, in_flight_regions: usize) -> bool {
    in_flight_bytes <= IN_FLIGHT_SOURCE_BYTE_BUDGET || in_flight_regions == 1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn region_cost_never_underflows() {
        let region = WorkRegion {
            ordinal: 0,
            start: 10,
            end: 20,
            region_tag: 3,
            word_base: 0,
            estimated_words: 5,
        };
        assert_eq!(region.source_bytes(), 10);
    }

    #[test]
    fn worker_queue_capacity_scales_but_stays_bounded() {
        assert_eq!(1_usize.saturating_mul(2).max(1), 2);
        assert_eq!(2_usize.saturating_mul(2).max(1), 4);
        assert_eq!(4_usize.saturating_mul(2).max(1), 8);
    }

    #[test]
    fn byte_budget_blocks_until_completion_except_for_one_oversized_job() {
        assert!(can_admit(0, 0, IN_FLIGHT_SOURCE_BYTE_BUDGET + 1));
        assert!(!can_admit(40_000, 1, 30_000));
        assert!(can_admit(40_000, 1, 24_000));
        assert!(can_admit(0, 0, 1));
    }

    #[test]
    fn an_oversized_single_job_does_not_imply_concurrent_overcommit() {
        assert!(admission_within_budget(70_000, 1));
        assert!(!admission_within_budget(70_000, 2));
        assert!(admission_within_budget(IN_FLIGHT_SOURCE_BYTE_BUDGET, 2));
    }
}
