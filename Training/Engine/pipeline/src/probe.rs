use crate::{
    batch::{self, Channel, Inference, Stats},
    games::{Config, Mode},
    records::{self, Result},
};
use kado_rules::{Catalog, Position};
use kado_search::{
    deep::decide,
    network::{Budget, Tier},
    tournament::Stream,
};
use std::{io::Write, path::Path, time::Instant};

#[derive(Clone, Copy)]
struct Case {
    board: Position,
    seed: u64,
    model: usize,
}

async fn probe(sample: Case, channel: Channel) -> (usize, u64, u32) {
    let table = Catalog::get();
    let tier = if sample.model == 0 {
        Tier::Compact
    } else {
        Tier::Guided
    };
    let result = decide(
        &sample.board,
        table,
        sample.seed,
        &channel.model(sample.model),
        Budget::phone(tier),
    )
    .await;
    (
        27 + sample.model,
        sample.seed,
        table.placement(result.id).wire(),
    )
}

pub fn run(
    path: &Path,
    config: &Config,
    pool: &rayon::ThreadPool,
    engine: &mut impl Inference,
) -> Result<Stats> {
    if config.mode != Mode::Mixed || config.tiny || config.encode || config.multiplier != 1 {
        return Err("precision checks require fixed mixed positions at phone budgets".into());
    }
    let table = Catalog::get();
    let mut samples = Vec::new();
    let mut random = Stream::new(config.seed);
    let mut games = 0;
    records::records(path, |game| {
        let mut board = Position::default();
        game.replay(table)?;
        for (ply, &id) in game.moves.iter().enumerate() {
            samples.push(Case {
                board,
                seed: random.draw(),
                model: (game.index as usize + ply) % 2,
            });
            board.play_generated(id, table);
        }
        games += 1;
        Ok(())
    })?;
    if games != config.games {
        return Err("inconsistent number of probe games".into());
    }
    let mut stats = Stats {
        games: games as usize,
        decisions: samples.len(),
        ..Stats::default()
    };
    let mut output = records::writer(&config.output.join("moves.jsonl"), b"")?;
    for group in samples.chunks(config.inflight as usize) {
        let start = Instant::now();
        let values = batch::drive(
            pool,
            engine,
            config.batch,
            &mut stats,
            0..group.len() as u32,
            |i, channel| probe(group[i as usize], channel),
        )?;
        stats.wall_ns += start.elapsed().as_nanos() as u64;
        for value in values {
            serde_json::to_writer(&mut output, &value)?;
            output.write_all(b"\n")?;
        }
    }
    output.flush()?;
    stats.collect(pool);
    Ok(stats)
}
