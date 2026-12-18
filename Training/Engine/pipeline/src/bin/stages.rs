use kado_pipeline::{
    games::process_microseconds,
    records::{self, Result},
};
use kado_rules::{Catalog, MoveId, Position};
use kado_search::{encoder::Features, territory::Territory, tournament};
use std::{
    collections::BTreeMap,
    path::Path,
    time::{Instant, SystemTime, UNIX_EPOCH},
};

struct Frame {
    board: Position,
    player: usize,
    moves: Vec<MoveId>,
    selected: MoveId,
}

#[derive(serde::Serialize)]
struct Sample {
    start: u64,
    wall: u64,
    cpu: u64,
    checksum: u64,
}

fn measure(work: impl FnOnce() -> f64) -> Sample {
    let start = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos() as u64;
    let cpu = process_microseconds();
    let wall = Instant::now();
    let checksum = work().to_bits();
    let wall = wall.elapsed().as_nanos() as u64;
    let cpu = (process_microseconds() - cpu) * 1000;
    Sample {
        start,
        wall,
        cpu,
        checksum,
    }
}

fn main() -> Result<()> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    if args.len() != 2 {
        return Err("expected records and seed".into());
    }
    let seed: u64 = args[1].parse()?;
    let table = Catalog::get();
    let mut frames = Vec::new();
    records::records(Path::new(&args[0]), |game| {
        game.replay(table)?;
        let mut board = Position::default();
        for selected in game.moves {
            let player = board.turn.unwrap();
            let moves = board.legal(player, table);
            frames.push(Frame {
                board,
                player,
                moves,
                selected,
            });
            board.play_generated(selected, table);
        }
        Ok(())
    })?;
    let mut results = BTreeMap::new();
    results.insert(
        "moves",
        measure(|| {
            let mut sum = 0.;
            for _ in 0..16 {
                for f in &frames {
                    sum += std::hint::black_box(f.board.legal(f.player, table)).len() as f64;
                }
            }
            sum
        }),
    );
    results.insert(
        "evaluation",
        measure(|| {
            let mut sum = 0.;
            for _ in 0..3 {
                for f in &frames {
                    let field = Territory::new(&f.board, f.player);
                    for &id in &f.moves {
                        sum += field.score(table.placement(id));
                    }
                }
            }
            sum
        }),
    );
    results.insert(
        "encoding",
        measure(|| {
            let mut sum = 0.;
            for round in 0..4 {
                for f in &frames {
                    let data = Features::new(&f.board, f.player, table);
                    sum += data.cells[round] as f64 + data.context[51] as f64;
                }
            }
            sum
        }),
    );
    results.insert(
        "rollout",
        measure(|| {
            let mut sum = 0.;
            for (i, f) in frames.iter().enumerate().step_by(12) {
                sum += tournament::sample(&f.board, f.selected, table, seed.wrapping_add(i as u64));
            }
            sum
        }),
    );
    println!("{}", serde_json::to_string(&results)?);
    Ok(())
}
