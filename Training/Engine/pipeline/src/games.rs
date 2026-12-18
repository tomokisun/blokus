use crate::{
    batch::{self, Channel, Inference, Stats},
    records::{self, Dataset, Game, Result},
    traditional,
};
use kado_rules::{Catalog, Position};
use kado_search::{
    deep::decide,
    measure::{Phase, measure},
    network::{Budget, Tier},
    tournament::Stream,
};
use rayon::prelude::*;
use serde::Deserialize;
use std::{io::Write, path::PathBuf, time::Instant};

#[derive(Deserialize, Clone, Copy, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    Mixed,
    Selfplay,
    Arena,
    Search,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Config {
    pub output: PathBuf,
    pub probe: Option<PathBuf>,
    pub games: u32,
    pub seed: u64,
    pub workers: usize,
    pub inflight: u32,
    #[serde(default)]
    pub overlap: bool,
    pub batch: usize,
    pub mode: Mode,
    pub multiplier: u32,
    pub challenger_multiplier: u32,
    pub stages: Option<[u32; 3]>,
    pub challenger_stages: Option<[u32; 3]>,
    pub tiny: bool,
    pub encode: bool,
}

#[derive(Clone, Copy)]
struct Seat {
    level: u8,
    model: usize,
    budget: Budget,
}

impl Config {
    fn validate(&self) -> Result<()> {
        if !(1..=12).contains(&self.workers)
            || !(1..=256).contains(&self.inflight)
            || self.games == 0
            || !(1..=4096).contains(&self.batch)
            || !(1..=32).contains(&self.multiplier)
            || !(1..=32).contains(&self.challenger_multiplier)
        {
            return Err("invalid execution budget".into());
        }
        if self.challenger_stages.is_some() && self.mode != Mode::Arena {
            return Err("challenger stages require an arena".into());
        }
        if self.stages.is_some() && !matches!(self.mode, Mode::Arena | Mode::Selfplay) {
            return Err("mixed teachers use the published schedules".into());
        }
        for schedule in [self.stages, self.challenger_stages].into_iter().flatten() {
            if self.tiny || !schedule.is_sorted() || schedule[0] == 0 || schedule[2] > 128 {
                return Err("expected three increasing positive stage sizes capped at 128".into());
            }
        }
        if self.overlap && (self.workers > 10 || self.mode == Mode::Search || self.probe.is_some())
        {
            return Err("overlap requires inference games and at most ten search workers".into());
        }
        if self.mode == Mode::Arena && !self.games.is_multiple_of(4) {
            return Err("arena needs whole seat rotations".into());
        }
        Ok(())
    }

    fn seats(&self, index: u32) -> [Seat; 4] {
        std::array::from_fn(|i| {
            let (level, model, multiplier) = match self.mode {
                Mode::Mixed => {
                    let slot = (index as usize + i) % 2;
                    (27 + slot as u8, slot, self.multiplier)
                }
                Mode::Arena if index as usize % 4 == i => (28, 1, self.challenger_multiplier),
                _ => (28, 0, self.multiplier),
            };
            let mut budget = Budget::phone(if level == 27 {
                Tier::Compact
            } else {
                Tier::Guided
            });
            let custom = if model == 1 {
                self.challenger_stages
            } else {
                self.stages
            };
            let schedule = custom.unwrap_or(budget.visits);
            budget.visits = if self.tiny {
                [1; 3]
            } else {
                schedule.map(|count| count * multiplier)
            };
            Seat {
                level,
                model,
                budget,
            }
        })
    }

    fn game_seed(&self, index: u32) -> u64 {
        let offset = if self.mode == Mode::Arena {
            index / 4
        } else {
            index
        };
        self.seed.wrapping_add(offset as u64)
    }
}

async fn game(index: u32, seed: u64, seats: [Seat; 4], channel: Channel) -> Game {
    let mut random = Stream::new(seed);
    let table = Catalog::get();
    let mut board = Position::default();
    let mut moves = Vec::with_capacity(84);
    let mut visits = Vec::with_capacity(84);
    while let Some(mover) = board.turn {
        let seat = seats[mover];
        let action = decide(
            &board,
            table,
            random.draw(),
            &channel.model(seat.model),
            seat.budget,
        )
        .await;
        moves.push(action.id);
        visits.push(action.visits);
        board.play_generated(action.id, table);
    }
    Game {
        index,
        levels: seats.map(|seat| seat.level),
        moves,
        scores: board.scores(),
        visits,
    }
}

pub fn process_microseconds() -> u64 {
    unsafe extern "C" {
        fn clock() -> std::ffi::c_long;
    }
    let ticks = unsafe { clock() };
    u64::try_from(ticks).expect("process CPU clock unavailable")
}

pub fn run(config: &Config, engine: &mut impl Inference) -> Result<Stats> {
    config.validate()?;
    let table = Catalog::get();
    let mut stats = Stats::default();
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(config.workers)
        .build()?;
    std::fs::create_dir_all(&config.output)?;
    if let Some(path) = &config.probe {
        return crate::probe::run(path, config, &pool, engine);
    }
    let mut records = records::writer(&config.output.join("teachers.jsonl"), b"")?;
    let mut assignments = if config.mode == Mode::Arena {
        Some(records::writer(&config.output.join("seats.jsonl"), b"")?)
    } else {
        None
    };
    let mut dataset = if config.encode {
        Some(Dataset::new(&config.output)?)
    } else {
        None
    };
    let active = if config.overlap {
        2 * config.inflight
    } else {
        config.inflight
    };
    for first in (0..config.games).step_by(active as usize) {
        let indices = first..first.saturating_add(active).min(config.games);
        let cpu = process_microseconds();
        let start = Instant::now();
        let results = if config.mode == Mode::Search {
            pool.install(|| {
                indices
                    .into_par_iter()
                    .map(|i| {
                        let _time = measure(Phase::Bookkeeping);
                        traditional(i, config.seed, false)
                    })
                    .collect::<Vec<_>>()
            })
        } else if config.overlap {
            batch::overlap(
                &pool,
                engine,
                config.batch,
                &mut stats,
                indices,
                config.inflight,
                |i, channel| game(i, config.game_seed(i), config.seats(i), channel),
            )?
        } else {
            batch::drive(
                &pool,
                engine,
                config.batch,
                &mut stats,
                indices,
                |i, channel| game(i, config.game_seed(i), config.seats(i), channel),
            )?
        };
        stats.wall_ns += start.elapsed().as_nanos() as u64;
        stats.search_cpu_ns += (process_microseconds() - cpu) * 1000;
        let exporting = Instant::now();
        for sample in results {
            sample.write(table, &mut records)?;
            if let Some(seats) = assignments.as_mut() {
                let models = config.seats(sample.index).map(|seat| seat.model);
                serde_json::to_writer(&mut *seats, &models)?;
                seats.write_all(b"\n")?;
            }
            if let Some(data) = dataset.as_mut() {
                data.write(&sample, table)?;
            }
            stats.games += 1;
            stats.decisions += sample.moves.len();
        }
        stats.export_ns += exporting.elapsed().as_nanos() as u64;
    }
    let flushing = Instant::now();
    records.flush()?;
    if let Some(mut seats) = assignments {
        seats.flush()?;
    }
    if let Some(data) = dataset {
        data.finish()?;
    }
    stats.export_ns += flushing.elapsed().as_nanos() as u64;
    stats.collect(&pool);
    Ok(stats)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn config() -> Config {
        serde_json::from_value(serde_json::json!({
            "output":"results","games":512,"seed":42,"workers":10,"inflight":32,
            "batch":128,"mode":"arena","multiplier":1,"challenger_multiplier":1,
            "tiny":false,"encode":false,"challenger_stages":[5,10,20]
        }))
        .unwrap()
    }

    #[test]
    fn seat_rotations_keep_the_measured_budget_with_the_corresponding_model() {
        let options = config();
        options.validate().unwrap();
        for index in 0..8 {
            let seats = options.seats(index);
            assert_eq!(options.game_seed(index), 42 + u64::from(index / 4));
            for (seat, entry) in seats.iter().enumerate() {
                if seat == (index % 4) as usize {
                    assert_eq!(entry.model, 1);
                    assert_eq!(entry.budget.visits, [5, 10, 20]);
                } else {
                    assert_eq!(entry.model, 0);
                    assert_eq!(entry.budget.visits, [10, 20, 40]);
                }
            }
        }
    }

    #[test]
    fn invalid_schedules_and_unbalanced_rotations_cannot_start() {
        let mut options = config();
        options.games = 511;
        assert!(options.validate().is_err());
        options.games = 512;
        for stages in [[2, 0, 4], [4, 3, 10], [1, 2, 129]] {
            options.stages = Some(stages);
            assert!(options.validate().is_err());
        }
    }
}
