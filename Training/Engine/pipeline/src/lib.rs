pub mod differential;
pub mod records;

use kado_rules::{Catalog, Position};
use kado_search::tournament::{Stream, search};
use records::Game;

pub fn traditional(index: u32, seed: u64, legacy: bool) -> Game {
    const LINEUPS: [[u8; 4]; 8] = [
        [24, 23, 22, 23],
        [23, 21, 24, 22],
        [24, 23, 24, 21],
        [22, 23, 23, 21],
        [23, 24, 22, 24],
        [23, 23, 22, 23],
        [24, 21, 23, 21],
        [24, 24, 23, 23],
    ];
    let levels = std::array::from_fn(|i| {
        let slot = (index as usize + i) % 4;
        if legacy {
            LINEUPS[(index as usize / 4) % 8][slot]
        } else {
            23 + (slot % 2) as u8
        }
    });
    let table = Catalog::get();
    let mut board = Position::default();
    let mut moves = Vec::with_capacity(84);
    let mut random = Stream::new(seed.wrapping_add(index as u64));
    while let Some(mover) = board.turn {
        let chosen = search(&board, table, levels[mover], random.draw());
        moves.push(chosen);
        board.play_generated(chosen, table);
    }
    Game {
        index,
        levels,
        moves,
        scores: board.scores(),
        visits: Vec::new(),
    }
}
pub mod batch;
mod bridge;
pub mod games;
mod probe;
pub mod tape;
