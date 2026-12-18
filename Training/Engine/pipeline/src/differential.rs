use crate::records::Result;
use kado_rules::{Catalog, Position};
use kado_search::encoder::Features;
use std::io::{BufRead, Read};

#[derive(Default, Debug, PartialEq)]
pub struct Coverage {
    pub games: usize,
    pub positions: usize,
    pub moves: usize,
    pub endgames: usize,
    pub after_pass: usize,
    pub legal_moves: usize,
}

fn bytes<const N: usize>(input: &mut impl Read) -> Result<[u8; N]> {
    let mut data = [0; N];
    input.read_exact(&mut data)?;
    Ok(data)
}

pub fn compare(mut input: impl BufRead) -> Result<Coverage> {
    if &bytes::<8>(&mut input)? != b"KADXPOS1" {
        return Err("invalid oracle identifier".into());
    }
    let table = Catalog::get();
    let mut board = Position::default();
    let mut coverage = Coverage::default();
    while !input.fill_buf()?.is_empty() {
        let seat = board.turn.unwrap_or(4) as u8;
        let state = bytes::<6>(&mut input)?;
        if state[0] != seat
            || state[1] != board.passes()
            || state[2..] != board.scores().map(|x| x as u8)
        {
            return Err(format!("turn, pass or score at position {}", coverage.positions).into());
        }
        let chosen = u32::from_le_bytes(bytes(&mut input)?);
        let mut selected = None;
        for player in 0..4 {
            let moves = board.legal(player, table);
            let count = u16::from_le_bytes(bytes(&mut input)?) as usize;
            if count != moves.len() {
                return Err(format!(
                    "move count at position {}, seat {player}",
                    coverage.positions
                )
                .into());
            }
            coverage.legal_moves += count;
            for id in moves {
                let swift = u32::from_le_bytes(bytes(&mut input)?);
                let rust = table.placement(id).wire();
                if swift != rust {
                    return Err(format!(
                        "ordered move at {}, seat {player}, Swift {swift}, Rust {rust}",
                        coverage.positions
                    )
                    .into());
                }
                if swift == chosen && seat as usize == player {
                    selected = Some(id);
                }
            }
        }
        let input_row = Features::new(&board, board.turn.unwrap_or(0), table);
        for (i, word) in input_row.cells.iter().enumerate() {
            if word.to_le_bytes() != bytes(&mut input)? {
                return Err(format!("cell {i} at position {}", coverage.positions).into());
            }
        }
        for (i, value) in input_row.context.iter().enumerate() {
            if value.to_le_bytes() != bytes(&mut input)? {
                return Err(format!("context {i} at position {}", coverage.positions).into());
            }
        }
        coverage.positions += 1;
        if let Some(mover) = board.turn {
            coverage.endgames += usize::from(board.players[mover].pieces() <= 5);
            coverage.after_pass += usize::from(board.passes() != 0);
            coverage.moves += 1;
            if !selected.is_some_and(|id| board.play(id, table)) {
                return Err("oracle selected an illegal action".into());
            }
        } else if chosen == u32::MAX {
            coverage.games += 1;
            board = Position::default();
        } else {
            return Err("action after game over".into());
        }
    }
    if board.ply != 0 || coverage.games == 0 {
        return Err("incomplete oracle file".into());
    }
    Ok(coverage)
}
