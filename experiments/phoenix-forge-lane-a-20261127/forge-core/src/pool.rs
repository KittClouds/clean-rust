//! Resident CPU model sessions with bounded, source-byte-aware scheduling.
//!
//! Derived from the qualified C01 scheduler, generalised so jobs carry their
//! own input bytes (any revision) and return region-local mentions. Workers
//! keep one `FeatureEngine` each for the pool's lifetime.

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

use crate::util::elapsed_micros;

pub const IN_FLIGHT_SOURCE_BYTE_BUDGET: usize = 64 * 1024;

#[derive(Clone, Debug)]
pub struct NerJob {
    pub body: Arc<str>,
    pub estimated_words: usize,
    pub tie_break: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Order {
    /// Largest first (qualified C01 order).
    LargestFirst,
    /// Smallest first; used by clean rebuilds to vary scheduling.
    SmallestFirst,
}

#[derive(Clone, Debug, Default, serde::Serialize)]
pub struct ScheduleMetrics {
    pub elapsed_micros: u64,
    pub jobs: usize,
    pub max_in_flight_jobs: usize,
    pub max_in_flight_source_bytes: usize,
    pub simultaneous_budget_violations: usize,
    pub stale_completions_discarded: usize,
}

struct Work {
    generation: u64,
    job: usize,
    body: Arc<str>,
}

enum Command {
    Run(Work),
    Stop,
}

struct Completion {
    generation: u64,
    job: usize,
    result: Result<Vec<RawMention>, String>,
}

pub struct ModelPool {
    pub workers: usize,
    pub threads_per_worker: usize,
    pub startup_micros: u64,
    queue_capacity: usize,
    next_generation: u64,
    work_tx: Sender<Command>,
    completion_rx: Receiver<Completion>,
    handles: Vec<JoinHandle<()>>,
}

pub struct ExtractConfig {
    pub labels: Arc<[String]>,
    pub chunk_words: usize,
    pub overlap_words: usize,
    pub threshold: f32,
}

impl ModelPool {
    pub fn start(
        workers: usize,
        threads_per_worker: usize,
        model_root: PathBuf,
        config: ExtractConfig,
    ) -> Result<Self> {
        ensure!(workers > 0 && threads_per_worker > 0, "pool shape must be positive");
        let started = Instant::now();
        let queue_capacity = workers.saturating_mul(2).max(1);
        let (work_tx, work_rx) = bounded::<Command>(queue_capacity);
        let (completion_tx, completion_rx) = unbounded::<Completion>();
        let (ready_tx, ready_rx) = bounded::<std::result::Result<(), String>>(workers);
        let config = Arc::new(config);
        let mut handles = Vec::with_capacity(workers);
        for worker_id in 0..workers {
            let work_rx = work_rx.clone();
            let completion_tx = completion_tx.clone();
            let ready_tx = ready_tx.clone();
            let model_root = model_root.clone();
            let config = Arc::clone(&config);
            handles.push(thread::spawn(move || {
                let mut engine = match FeatureEngine::new(model_root, threads_per_worker) {
                    Ok(engine) => engine,
                    Err(error) => {
                        let _ = ready_tx.send(Err(format!("worker {worker_id}: {error:#}")));
                        return;
                    }
                };
                if ready_tx.send(Ok(())).is_err() {
                    return;
                }
                while let Ok(Command::Run(work)) = work_rx.recv() {
                    let result = engine
                        .extract_entities_long(
                            &work.body,
                            &config.labels,
                            config.chunk_words,
                            config.overlap_words,
                            config.threshold,
                        )
                        .map_err(|error| format!("worker {worker_id}, job {}: {error:#}", work.job));
                    if completion_tx
                        .send(Completion {
                            generation: work.generation,
                            job: work.job,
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
        for _ in 0..workers {
            if let Err(message) = ready_rx.recv().context("waiting for model worker startup")? {
                drop(work_tx);
                for handle in handles {
                    let _ = handle.join();
                }
                bail!("{message}");
            }
        }
        Ok(Self {
            workers,
            threads_per_worker,
            startup_micros: elapsed_micros(started),
            queue_capacity,
            next_generation: 1,
            work_tx,
            completion_rx,
            handles,
        })
    }

    /// Runs every job and returns region-local mentions in job order.
    pub fn run(&mut self, jobs: &[NerJob], order: Order) -> Result<(Vec<Vec<RawMention>>, ScheduleMetrics)> {
        let mut outputs: Vec<Option<Vec<RawMention>>> = (0..jobs.len()).map(|_| None).collect();
        let metrics = self.run_streaming(jobs, order, None, &mut |job, mentions| {
            outputs[job] = Some(mentions);
            Ok(())
        })?;
        let outputs = outputs
            .into_iter()
            .map(|o| o.context("missing job output"))
            .collect::<Result<Vec<_>>>()?;
        Ok((outputs, metrics))
    }

    /// Runs jobs, handing each completion to `on_complete` as it arrives.
    ///
    /// `interrupt_after`: simulate an interruption once that many jobs have
    /// completed. In-flight work is abandoned (its late completions are
    /// discarded by generation) and an error is returned; completions already
    /// delivered stay delivered.
    pub fn run_streaming(
        &mut self,
        jobs: &[NerJob],
        order: Order,
        interrupt_after: Option<usize>,
        on_complete: &mut dyn FnMut(usize, Vec<RawMention>) -> Result<()>,
    ) -> Result<ScheduleMetrics> {
        let started = Instant::now();
        let generation = self.next_generation;
        self.next_generation += 1;
        let mut sequence: Vec<usize> = (0..jobs.len()).collect();
        sequence.sort_unstable_by(|&l, &r| {
            let by_size = jobs[r].estimated_words.cmp(&jobs[l].estimated_words);
            let by_size = if order == Order::SmallestFirst { by_size.reverse() } else { by_size };
            by_size.then_with(|| jobs[l].tie_break.cmp(&jobs[r].tie_break))
        });
        let mut active = HashMap::<usize, usize>::new();
        let mut active_bytes = 0usize;
        let mut next = 0usize;
        let mut completed = 0usize;
        let mut metrics = ScheduleMetrics {
            jobs: jobs.len(),
            ..Default::default()
        };
        while completed < jobs.len() {
            while next < sequence.len() {
                let index = sequence[next];
                let bytes = jobs[index].body.len();
                if !(active.is_empty() || active_bytes + bytes <= IN_FLIGHT_SOURCE_BYTE_BUDGET) {
                    break;
                }
                match self.work_tx.try_send(Command::Run(Work {
                    generation,
                    job: index,
                    body: Arc::clone(&jobs[index].body),
                })) {
                    Ok(()) => {
                        active.insert(index, bytes);
                        active_bytes += bytes;
                        metrics.max_in_flight_jobs = metrics.max_in_flight_jobs.max(active.len());
                        metrics.max_in_flight_source_bytes =
                            metrics.max_in_flight_source_bytes.max(active_bytes);
                        if active_bytes > IN_FLIGHT_SOURCE_BYTE_BUDGET && active.len() > 1 {
                            metrics.simultaneous_budget_violations += 1;
                        }
                        next += 1;
                    }
                    Err(crossbeam_channel::TrySendError::Full(_)) => break,
                    Err(crossbeam_channel::TrySendError::Disconnected(_)) => {
                        bail!("all model workers disconnected")
                    }
                }
            }
            if completed == jobs.len() {
                break;
            }
            let completion = self.completion_rx.recv().context("waiting for model work")?;
            if completion.generation != generation {
                // Late result from an interrupted run: discard.
                metrics.stale_completions_discarded += 1;
                continue;
            }
            let bytes = active.remove(&completion.job).context("unknown job completed")?;
            active_bytes -= bytes;
            on_complete(completion.job, completion.result.map_err(anyhow::Error::msg)?)?;
            completed += 1;
            if interrupt_after.is_some_and(|n| completed >= n && completed < jobs.len()) {
                bail!("injected interruption after {completed} completed jobs ({} in flight abandoned)", active.len());
            }
        }
        let _ = self.queue_capacity;
        metrics.elapsed_micros = elapsed_micros(started);
        Ok(metrics)
    }
}

impl Drop for ModelPool {
    fn drop(&mut self) {
        for _ in 0..self.workers {
            let _ = self.work_tx.send(Command::Stop);
        }
        for handle in self.handles.drain(..) {
            let _ = handle.join();
        }
    }
}
