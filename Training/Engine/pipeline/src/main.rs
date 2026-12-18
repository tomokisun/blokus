use kado_pipeline::{
    records::{self, Dataset, Result},
    traditional,
};
use kado_rules::Catalog;
use rayon::prelude::*;
use std::{io::Write, path::Path, time::Instant};

const USAGE: &str = concat!(
    "search|legacy games seed output.jsonl workers | fixtures records.json directory | ",
    "diff positions.kadx | tape trace.kadx | replay games.jsonl ... | encode games.jsonl directory"
);

fn main() -> Result<()> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let catalog = Catalog::get();
    let start = Instant::now();
    let mut games = 0u32;
    let mut positions = 0usize;
    match args.first().map(String::as_str) {
        Some(kind @ ("search" | "legacy")) if args.len() == 5 => {
            let count: u32 = args[1].parse()?;
            let seed: u64 = args[2].parse()?;
            let path = Path::new(&args[3]);
            let workers: usize = args[4].parse()?;
            if count == 0 || !(1..=12).contains(&workers) {
                return Err("invalid budget".into());
            }
            let mut output = records::writer(path, b"")?;
            let pool = rayon::ThreadPoolBuilder::new()
                .num_threads(workers)
                .build()?;
            for first in (0..count).step_by(64) {
                let batch = pool.install(|| {
                    (first..first.saturating_add(64).min(count))
                        .into_par_iter()
                        .map(|i| traditional(i, seed, kind == "legacy"))
                        .collect::<Vec<_>>()
                });
                for game in batch {
                    game.write(catalog, &mut output)?;
                    positions += game.moves.len();
                    games += 1;
                }
                if games.is_multiple_of(256) {
                    eprintln!("completed {games} games");
                }
            }
            output.flush()?;
        }
        Some("fixtures") if args.len() == 3 => {
            return records::fixtures(Path::new(&args[1]), Path::new(&args[2]));
        }
        Some("tape") if args.len() == 2 => {
            return kado_pipeline::tape::compare(std::io::BufReader::new(std::fs::File::open(
                &args[1],
            )?));
        }
        Some("diff") if args.len() == 2 => {
            let file = std::io::BufReader::new(std::fs::File::open(&args[1])?);
            let coverage = kado_pipeline::differential::compare(file)?;
            println!("{coverage:?}");
            return Ok(());
        }
        Some("replay") if args.len() >= 2 => {
            for path in &args[1..] {
                records::records(Path::new(path), |game| {
                    game.replay(catalog)?;
                    games += 1;
                    positions += game.moves.len();
                    Ok(())
                })?;
            }
        }
        Some("encode") if args.len() == 3 => {
            let mut dataset = Dataset::new(Path::new(&args[2]))?;
            records::records(Path::new(&args[1]), |game| {
                dataset.write(&game, catalog)?;
                games += 1;
                positions += game.moves.len();
                Ok(())
            })?;
            dataset.finish()?;
        }
        _ => return Err(USAGE.into()),
    }
    println!(
        "games {games} positions {positions} elapsed {:.6}",
        start.elapsed().as_secs_f64()
    );
    Ok(())
}
