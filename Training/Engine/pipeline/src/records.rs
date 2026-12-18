use kado_rules::{AREA, Catalog, MoveId, Position, WIDTH};
use kado_search::encoder::{CANDIDATES, Encoding, Features, KEYS, PAD, ROTATE};
use kado_search::territory::ranked;
use serde::{Deserialize, Serialize};
use std::{
    fs::File,
    io::{self, BufRead, BufReader, BufWriter, Write},
    path::Path,
};

type Error = Box<dyn std::error::Error + Send + Sync>;
pub type Result<T> = std::result::Result<T, Error>;
pub type Visits = [u32; CANDIDATES];

#[derive(Deserialize, Serialize)]
struct Seats<T> {
    blue: T,
    green: T,
    red: T,
    yellow: T,
}

impl<T> From<[T; 4]> for Seats<T> {
    fn from([blue, yellow, red, green]: [T; 4]) -> Self {
        Self {
            blue,
            green,
            red,
            yellow,
        }
    }
}

impl<T> From<Seats<T>> for [T; 4] {
    fn from(s: Seats<T>) -> Self {
        [s.blue, s.yellow, s.red, s.green]
    }
}

#[derive(Deserialize, Serialize)]
struct Orientation {
    index: u8,
    piece: u8,
}
#[derive(Deserialize, Serialize)]
struct Origin {
    column: usize,
    row: usize,
}
#[derive(Deserialize, Serialize)]
struct Move {
    orientation: Orientation,
    origin: Origin,
}
#[derive(Deserialize, Serialize)]
struct Record {
    moves: Vec<Move>,
    setup: String,
}
#[derive(Deserialize, Serialize)]
struct Row {
    index: u32,
    levels: Seats<u8>,
    record: Record,
    scores: Seats<i16>,
}

pub struct Game {
    pub index: u32,
    pub levels: [u8; 4],
    pub moves: Vec<MoveId>,
    pub scores: [i16; 4],
    pub visits: Vec<Visits>,
}

impl Game {
    pub fn replay(&self, table: &Catalog) -> Result<Position> {
        let mut board = Position::default();
        for &id in &self.moves {
            if !board.play(id, table) {
                return Err(format!("illegal game {} ply {}", self.index, board.ply).into());
            }
        }
        if board.turn.is_some() || board.scores() != self.scores {
            return Err(format!("incorrect ending for game {}", self.index).into());
        }
        Ok(board)
    }

    pub fn write(&self, table: &Catalog, output: &mut impl Write) -> Result<()> {
        let moves = self
            .moves
            .iter()
            .map(|&id| {
                let p = table.placement(id);
                Move {
                    orientation: Orientation {
                        index: p.facing,
                        piece: p.piece,
                    },
                    origin: Origin {
                        column: p.origin as usize % WIDTH,
                        row: p.origin as usize / WIDTH,
                    },
                }
            })
            .collect();
        let row = Row {
            index: self.index,
            levels: self.levels.into(),
            record: Record {
                moves,
                setup: "fourCorners".into(),
            },
            scores: self.scores.into(),
        };
        serde_json::to_writer(&mut *output, &row)?;
        output.write_all(b"\n")?;
        Ok(())
    }

    pub fn read(data: &[u8], table: &Catalog) -> Result<Self> {
        let row: Row = serde_json::from_slice(data)?;
        Self::from_row(row, table)
    }

    fn from_row(row: Row, table: &Catalog) -> Result<Self> {
        if row.record.setup != "fourCorners" || row.record.moves.len() > 84 {
            return Err("unsupported record".into());
        }
        let levels: [u8; 4] = row.levels.into();
        if levels.iter().any(|n| !matches!(n, 1..=28 | 101 | 102)) {
            return Err("invalid teacher level".into());
        }
        let mut moves = Vec::with_capacity(row.record.moves.len());
        for item in row.record.moves {
            let origin = item.origin;
            if origin.row >= WIDTH || origin.column >= WIDTH {
                return Err("off-board origin".into());
            }
            let pos = origin.row * WIDTH + origin.column;
            let id = table
                .find(item.orientation.piece, item.orientation.index, pos)
                .ok_or("unknown placement")?;
            moves.push(id);
        }
        Ok(Self {
            index: row.index,
            levels,
            moves,
            scores: row.scores.into(),
            visits: Vec::new(),
        })
    }
}

pub fn records(path: &Path, mut apply: impl FnMut(Game) -> Result<()>) -> Result<()> {
    let table = Catalog::get();
    let file = BufReader::new(File::open(path)?);
    let mut seen = 0;
    for line in file.split(b'\n') {
        let raw = line?;
        if raw.is_empty() {
            continue;
        }
        let game = Game::read(&raw, table)?;
        if game.index != seen {
            return Err(format!("expected game {seen}, received {}", game.index).into());
        }
        apply(game)?;
        seen += 1;
    }
    if seen == 0 {
        return Err("empty game file".into());
    }
    Ok(())
}

pub fn writer(path: &Path, magic: &[u8]) -> io::Result<BufWriter<File>> {
    let mut out = BufWriter::with_capacity(256 * 1024, File::create_new(path)?);
    out.write_all(magic)?;
    Ok(out)
}

pub struct Dataset {
    positions: BufWriter<File>,
    owners: BufWriter<File>,
    visits: BufWriter<File>,
}

impl Dataset {
    pub fn new(dir: &Path) -> Result<Self> {
        std::fs::create_dir_all(dir)?;
        Ok(Self {
            positions: writer(&dir.join("positions.bin"), b"KADOPV01")?,
            owners: writer(&dir.join("owners.bin"), b"KADOEND1")?,
            visits: writer(&dir.join("visits.bin"), b"KADOVS01")?,
        })
    }

    pub fn write(&mut self, game: &Game, table: &Catalog) -> Result<()> {
        let final_board = game.replay(table)?;
        if !game.visits.is_empty() && game.visits.len() != game.moves.len() {
            return Err("missing root counts".into());
        }
        let mut labels = [[4u8; AREA]; 4];
        for mover in 0..4 {
            for seat in 0..4 {
                for cell in final_board.players[seat].cells.cells() {
                    labels[mover][ROTATE[mover][cell] as usize] = ((seat + 4 - mover) & 3) as u8;
                }
            }
        }
        let mut row = Vec::with_capacity(4364);
        let mut board = Position::default();
        for (ply, &id) in game.moves.iter().enumerate() {
            row.clear();
            let mover = board.turn.unwrap();
            let options = ranked(&board, table, CANDIDATES);
            let chosen = options
                .iter()
                .position(|opt| opt.id == id)
                .map_or(255, |i| i as u8);
            row.extend_from_slice(&game.index.to_le_bytes());
            row.extend_from_slice(&[board.ply, game.levels[mover], chosen, options.len() as u8]);
            row.extend((0..4).map(|i| game.scores[(mover + i) & 3] as u8));
            let input = Features::new(&board, mover, table);
            for word in input.cells {
                row.extend_from_slice(&word.to_le_bytes());
            }
            for value in input.context {
                row.extend_from_slice(&value.to_le_bytes());
            }
            let indices = Encoding::new(&board, mover);
            let mut priors = [-1000.0f32; CANDIDATES];
            for (slot, prior) in priors.iter_mut().enumerate() {
                let keys = if let Some(option) = options.get(slot) {
                    *prior = option.score - options[0].score;
                    indices.indices(table.placement(option.id))
                } else {
                    [PAD; KEYS]
                };
                for key in keys {
                    row.extend_from_slice(&key.to_le_bytes());
                }
            }
            for value in priors {
                row.extend_from_slice(&value.to_le_bytes());
            }
            self.positions.write_all(&row)?;
            self.owners.write_all(&labels[mover])?;
            let visits = game.visits.get(ply).copied().unwrap_or([0; CANDIDATES]);
            if visits[options.len()..].iter().any(|v| *v != 0) {
                return Err("visit on a padded action".into());
            }
            for count in visits {
                self.visits.write_all(&count.to_le_bytes())?;
            }
            board.play_generated(id, table);
        }
        Ok(())
    }

    pub fn finish(mut self) -> Result<()> {
        self.positions.flush()?;
        self.owners.flush()?;
        self.visits.flush()?;
        Ok(())
    }
}

pub fn fixtures(source: &Path, output: &Path) -> Result<()> {
    let games: Vec<Record> = serde_json::from_reader(File::open(source)?)?;
    let table = Catalog::get();
    let mut dataset = Dataset::new(output)?;
    if games.is_empty() {
        return Err("empty fixtures".into());
    }
    for (index, record) in games.into_iter().enumerate() {
        let row = Row {
            index: index as u32,
            levels: [28; 4].into(),
            record,
            scores: [0; 4].into(),
        };
        let mut game = Game::from_row(row, table)?;
        let mut board = Position::default();
        for &id in &game.moves {
            if !board.play(id, table) {
                return Err("illegal fixture".into());
            }
        }
        game.scores = board.scores();
        dataset.write(&game, table)?;
    }
    dataset.finish()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(table: &Catalog) -> Game {
        let mut board = Position::default();
        let mut moves = Vec::new();
        while let Some(player) = board.turn {
            let id = board.legal(player, table)[0];
            moves.push(id);
            board.play_generated(id, table);
        }
        Game {
            index: 0,
            levels: [23, 24, 23, 24],
            moves,
            scores: board.scores(),
            visits: vec![],
        }
    }

    #[test]
    fn replay_requires_legal_moves_complete_endings_and_all_four_scores() {
        let table = Catalog::get();
        let mut data = Vec::new();
        fixture(table).write(table, &mut data).unwrap();
        let mut game = Game::read(&data, table).unwrap();
        let end = game.replay(table).unwrap();
        assert!(end.turn.is_none());
        for seat in 0..4 {
            game.scores[seat] += 1;
            assert!(game.replay(table).is_err());
            game.scores[seat] -= 1;
        }
        game.moves.push(game.moves[0]);
        assert!(game.replay(table).is_err());
        game.moves.truncate(game.moves.len() - 2);
        assert!(game.replay(table).is_err());
    }

    #[test]
    fn decoding_rejects_aliases_for_an_out_of_bounds_cell() {
        let table = Catalog::get();
        let mut data = Vec::new();
        fixture(table).write(table, &mut data).unwrap();
        let mut row: serde_json::Value = serde_json::from_slice(&data).unwrap();
        row["record"]["moves"][0]["origin"]["column"] = 20.into();
        assert!(Game::read(&serde_json::to_vec(&row).unwrap(), table).is_err());
    }
}
