use crate::records::Result;
use kado_search::{
    encoder::{Features, POLICY},
    measure::{Phase, measure, take},
    network::{Evaluator, Prediction},
};
use rayon::{ThreadPool, prelude::*};
use serde::Serialize;
use std::{
    future::poll_fn,
    pin::Pin,
    sync::{Arc, Mutex},
    task::{Context, Poll, Waker},
    time::Instant,
};

struct Request {
    model: usize,
    inputs: Vec<Features>,
    queued: Instant,
}

#[derive(Default)]
enum State {
    #[default]
    Idle,
    Waiting(Request),
    Ready(Vec<Prediction>),
}

#[derive(Clone, Default)]
pub struct Channel(Arc<Mutex<State>>);

pub struct Client {
    channel: Channel,
    model: usize,
}

impl Channel {
    pub fn model(&self, model: usize) -> Client {
        Client {
            channel: self.clone(),
            model,
        }
    }
}

impl Evaluator for Client {
    async fn evaluate(&self, inputs: Vec<Features>) -> Vec<Prediction> {
        {
            let mut state = self.channel.0.lock().unwrap();
            assert!(matches!(*state, State::Idle));
            *state = State::Waiting(Request {
                model: self.model,
                inputs,
                queued: Instant::now(),
            });
        }
        self.receive().await
    }
}

impl Client {
    async fn receive(&self) -> Vec<Prediction> {
        poll_fn(|_| {
            let mut slot = self.channel.0.lock().unwrap();
            if !matches!(*slot, State::Ready(_)) {
                return Poll::Pending;
            }
            let State::Ready(answer) = std::mem::take(&mut *slot) else {
                unreachable!()
            };
            Poll::Ready(answer)
        })
        .await
    }
}

pub trait Inference {
    fn predict(&mut self, model: usize, rows: &[Features], result: &mut [f32]) -> Result<()>;
}

type Task<T> = Pin<Box<dyn Future<Output = T> + Send>>;

struct Lane<T> {
    channel: Channel,
    task: Task<T>,
    result: Option<T>,
}

impl<T> Lane<T> {
    fn advance(&mut self) {
        if self.result.is_some() {
            return;
        }
        let _time = measure(Phase::Bookkeeping);
        if let Poll::Ready(game) = self
            .task
            .as_mut()
            .poll(&mut Context::from_waker(Waker::noop()))
        {
            self.result = Some(game);
        }
    }
}

#[derive(Default, Serialize)]
pub struct Stats {
    pub evaluated: usize,
    pub batches: usize,
    pub decisions: usize,
    pub games: usize,
    pub wall_ns: u64,
    pub search_cpu_ns: u64,
    pub export_ns: u64,
    pub inference_ns: u64,
    pub queue_ns: u64,
    pub request_ns: u64,
    pub requests: usize,
    pub max_batch: usize,
    pub phase_ns: [u64; 6],
}

impl Stats {
    pub fn collect(&mut self, pool: &ThreadPool) {
        for nanos in pool.broadcast(|_| take()) {
            for (value, duration) in self.phase_ns.iter_mut().zip(nanos) {
                *value += duration;
            }
        }
        self.phase_ns[Phase::Inference as usize] = self.request_ns;
    }
}

struct Response {
    lane: usize,
    count: usize,
    submitted: Instant,
}

#[derive(Default)]
struct Batch {
    inputs: Vec<Features>,
    outputs: Vec<f32>,
    mapping: Vec<Response>,
}

impl Batch {
    fn process<T>(
        &mut self,
        model: usize,
        lanes: &[Lane<T>],
        engine: &mut impl Inference,
        limit: usize,
        stats: &mut Stats,
    ) -> Result<()> {
        let mut next = 0;
        let mut first_row = 0;
        self.outputs.resize(self.inputs.len() * (POLICY + 4), 0.);
        for (index, rows) in self.inputs.chunks(limit).enumerate() {
            let start = Instant::now();
            let begin = index * limit;
            while let Some(request) = self.mapping.get(next) {
                if first_row >= begin + rows.len() {
                    break;
                }
                stats.queue_ns += start.duration_since(request.submitted).as_nanos() as u64;
                first_row += request.count;
                next += 1;
            }
            let range = begin * (POLICY + 4)..(begin + rows.len()) * (POLICY + 4);
            let values = &mut self.outputs[range];
            let call = Instant::now();
            engine.predict(model, rows, values)?;
            stats.inference_ns += call.elapsed().as_nanos() as u64;
            if values.iter().any(|v| !v.is_finite()) {
                return Err("non-finite model output".into());
            }
            stats.evaluated += rows.len();
            stats.max_batch = stats.max_batch.max(rows.len());
            stats.batches += 1;
        }
        let mut predictions = self
            .outputs
            .chunks_exact(POLICY + 4)
            .map(|row| Prediction(Box::new(row.try_into().unwrap())));
        for response in self.mapping.drain(..) {
            let results = predictions.by_ref().take(response.count).collect();
            *lanes[response.lane].channel.0.lock().unwrap() = State::Ready(results);
            stats.request_ns += response.submitted.elapsed().as_nanos() as u64;
            stats.requests += 1;
        }
        self.inputs.clear();
        Ok(())
    }
}

struct Cohort<T> {
    start: u32,
    lanes: Vec<Lane<T>>,
    batches: [Batch; 2],
}

impl<T: Send> Cohort<T> {
    fn new<F>(indices: std::ops::Range<u32>, start: impl Fn(u32, Channel) -> F) -> Self
    where
        F: Future<Output = T> + Send + 'static,
    {
        let first = indices.start;
        let lanes = indices
            .map(|index| {
                let channel = Channel::default();
                Lane {
                    task: Box::pin(start(index, channel.clone())),
                    channel,
                    result: None,
                }
            })
            .collect::<Vec<_>>();
        Self {
            start: first,
            lanes,
            batches: [Batch::default(), Batch::default()],
        }
    }

    fn advance(&mut self, pool: &ThreadPool) -> Result<bool> {
        pool.install(|| self.lanes.par_iter_mut().for_each(Lane::advance));
        let mut pending = false;
        for (lane, game) in self.lanes.iter().enumerate() {
            if game.result.is_some() {
                continue;
            }
            let State::Waiting(request) = std::mem::take(&mut *game.channel.0.lock().unwrap())
            else {
                return Err("search suspended without an inference request".into());
            };
            let batch = &mut self.batches[request.model];
            batch.mapping.push(Response {
                lane,
                count: request.inputs.len(),
                submitted: request.queued,
            });
            batch.inputs.extend(request.inputs);
            pending = true;
        }
        Ok(pending)
    }

    fn evaluate(
        &mut self,
        engine: &mut impl Inference,
        limit: usize,
        stats: &mut Stats,
    ) -> Result<()> {
        for (model, batch) in self.batches.iter_mut().enumerate() {
            batch.process(model, &self.lanes, engine, limit, stats)?;
        }
        Ok(())
    }

    fn finish(self) -> Vec<T> {
        self.lanes
            .into_iter()
            .map(|game| game.result.unwrap())
            .collect()
    }
}

pub fn drive<T: Send, F>(
    pool: &ThreadPool,
    engine: &mut impl Inference,
    limit: usize,
    stats: &mut Stats,
    games: std::ops::Range<u32>,
    start: impl Fn(u32, Channel) -> F,
) -> Result<Vec<T>>
where
    F: Future<Output = T> + Send + 'static,
{
    let mut group = Cohort::new(games, start);
    while group.advance(pool)? {
        group.evaluate(engine, limit, stats)?;
    }
    Ok(group.finish())
}

pub fn overlap<T: Send, F>(
    pool: &ThreadPool,
    engine: &mut impl Inference,
    limit: usize,
    stats: &mut Stats,
    games: std::ops::Range<u32>,
    width: u32,
    start: impl Fn(u32, Channel) -> F,
) -> Result<Vec<T>>
where
    F: Future<Output = T> + Send + 'static,
{
    if games.len() <= width as usize {
        return drive(pool, engine, limit, stats, games, start);
    }
    let mid = games.start + width;
    let groups = [
        Cohort::new(games.start..mid, &start),
        Cohort::new(mid..games.end, &start),
    ];
    std::thread::scope(|threads| {
        let (submit, requests) = std::sync::mpsc::sync_channel::<Cohort<T>>(1);
        let (ready, responses) = std::sync::mpsc::channel::<Cohort<T>>();
        let coordinator = threads.spawn(move || -> Result<Vec<T>> {
            let mut completed = Vec::with_capacity(2);
            let mut pending = groups.into_iter();
            while completed.len() < 2 {
                let mut group = if let Some(group) = pending.next() {
                    group
                } else {
                    responses.recv().map_err(|_| "inference worker shut down")?
                };
                if group.advance(pool)? {
                    submit
                        .send(group)
                        .map_err(|_| "inference queue shut down")?;
                } else {
                    completed.push((group.start, group.finish()));
                }
            }
            completed.sort_by_key(|x| x.0);
            Ok(completed.into_iter().flat_map(|(_, group)| group).collect())
        });
        for mut request in requests {
            request.evaluate(engine, limit, stats)?;
            ready.send(request).map_err(|_| "game worker shut down")?;
        }
        coordinator.join().map_err(|_| "game worker panicked")?
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use kado_rules::{Catalog, Position};

    #[derive(Default)]
    struct Echo {
        batches: Vec<(usize, Vec<u32>)>,
    }

    impl Inference for Echo {
        fn predict(&mut self, model: usize, rows: &[Features], result: &mut [f32]) -> Result<()> {
            self.batches
                .push((model, rows.iter().map(|row| row.cells[0]).collect()));
            for (input, output) in rows.iter().zip(result.chunks_exact_mut(POLICY + 4)) {
                output[0] = (1000 * model as u32 + input.cells[0]) as f32;
            }
            Ok(())
        }
    }

    fn run(workers: usize) -> (Echo, Vec<Vec<f32>>) {
        let mut engine = Echo::default();
        let mut stats = Stats::default();
        let pool = rayon::ThreadPoolBuilder::new()
            .num_threads(workers)
            .build()
            .unwrap();
        let results = drive(
            &pool,
            &mut engine,
            5,
            &mut stats,
            0..10,
            |i, channel| async move {
                let mut output = Vec::new();
                let client = channel.model((i % 2) as usize);
                for j in 0..(1 + i % 3) {
                    let mut inputs = Vec::new();
                    for k in 0..(1 + (i + j) % 4) {
                        let mut features = Features::new(&Position::default(), 0, Catalog::get());
                        features.cells[0] = 100 * i + 10 * j + k;
                        inputs.push(features);
                    }
                    let predictions = client.evaluate(inputs).await;
                    output.extend(predictions.into_iter().map(|p| p.0[0]));
                }
                output
            },
        )
        .unwrap();
        assert_eq!(stats.requests, 19);
        assert_eq!(stats.max_batch, 5);
        assert_eq!(stats.evaluated, results.iter().map(Vec::len).sum::<usize>());
        (engine, results)
    }

    #[test]
    fn worker_counts_never_change_model_batches_or_split_reply_order() {
        let (one, first) = run(1);
        let (four, next) = run(4);
        assert_eq!(one.batches, four.batches);
        assert_eq!(first, next);
        assert_eq!(first[1], [1100., 1101., 1110., 1111., 1112.]);
        assert_eq!(first[2], [200., 201., 202., 210., 211., 212., 213., 220.]);
    }

    async fn one(index: u32, channel: Channel) -> u32 {
        let mut features = Features::new(&Position::default(), 0, Catalog::get());
        features.cells[0] = index;
        if index.is_multiple_of(3) {
            return index;
        }
        let reply = channel.model(0).evaluate(vec![features]).await;
        reply[0].0[0] as u32
    }

    #[test]
    fn overlapping_uneven_groups_keeps_the_original_game_order() {
        let pool = rayon::ThreadPoolBuilder::new()
            .num_threads(1)
            .build()
            .unwrap();
        let mut stats = Stats::default();
        let all = overlap(&pool, &mut Echo::default(), 2, &mut stats, 0..7, 4, one).unwrap();
        assert_eq!(all, (0..7).collect::<Vec<_>>());
        assert_eq!(stats.evaluated, 4);
    }

    #[test]
    fn failed_inference_releases_a_coordinator_waiting_for_the_next_group() {
        struct Failing;
        impl Inference for Failing {
            fn predict(&mut self, _: usize, _: &[Features], _: &mut [f32]) -> Result<()> {
                Err("device failed".into())
            }
        }
        let pool = rayon::ThreadPoolBuilder::new()
            .num_threads(1)
            .build()
            .unwrap();
        let failure =
            overlap(&pool, &mut Failing, 4, &mut Stats::default(), 0..8, 4, one).unwrap_err();
        assert_eq!(failure.to_string(), "device failed");
    }
}
