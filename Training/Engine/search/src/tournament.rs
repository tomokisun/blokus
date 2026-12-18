use crate::measure::{Phase, measure};
use crate::territory::{Territory, legal};
use kado_rules::{Catalog, MoveId, Position, SIZES};
use std::collections::HashMap;

#[derive(Clone, Copy)]
pub struct Stream(u64);

impl Stream {
    pub fn new(seed: u64) -> Self {
        Self(seed)
    }
    pub fn draw(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        mix(self.0)
    }

    #[inline]
    pub fn gumbel(&mut self) -> f64 {
        let unit = ((self.draw() >> 12) as f64 + 0.5) * (1.0 / 4503599627370496.);
        -(-unit.ln()).ln()
    }
}

#[inline]
fn mix(mut v: u64) -> u64 {
    v = (v ^ (v >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
    v = (v ^ (v >> 27)).wrapping_mul(0x94d049bb133111eb);
    v ^ (v >> 31)
}

#[derive(Debug, Clone, Copy)]
pub struct Choice {
    pub id: MoveId,
    pub value: f64,
}

pub fn solo(board: &Position) -> bool {
    let player = board.turn.unwrap();
    board
        .players
        .iter()
        .enumerate()
        .all(|(i, seat)| i == player || seat.out())
}

struct Solver {
    best: MoveId,
    score: i16,
    left: usize,
}

impl Solver {
    fn visit(
        &mut self,
        board: &Position,
        mut moves: Vec<MoveId>,
        first: Option<MoveId>,
        table: &Catalog,
    ) {
        let mover = board.turn.unwrap();
        moves.sort_by_key(|&id| 5 - SIZES[table.placement(id).piece as usize]);
        for id in moves {
            let root = first.unwrap_or(id);
            self.left -= 1;
            let mut child = *board;
            child.play_generated(id, table);
            let active = &child.players[mover];
            let score = active.score();
            if score > self.score {
                self.score = score;
                self.best = root;
            }
            if self.left == 0 || self.score == 20 {
                return;
            }
            if child.turn.is_none() || (self.score == 15 && active.stock & 1 == 0) {
                continue;
            }
            self.visit(&child, legal(&child, table), Some(root), table);
            if self.left == 0 || self.score == 20 {
                return;
            }
        }
    }
}

pub fn solve(board: &Position, moves: Vec<MoveId>, table: &Catalog) -> MoveId {
    let _time = measure(Phase::Playout);
    let mut solver = Solver {
        best: moves[0],
        score: i16::MIN,
        left: 4096,
    };
    solver.visit(board, moves, None, table);
    solver.best
}

fn utility(board: &Position, player: usize) -> f64 {
    let scores = board.scores();
    let mut value = scores[player].min(3) as f64;
    for other in 0..4 {
        if other == player {
            continue;
        }
        let points = if scores[player] == scores[other] {
            0.5
        } else if scores[player] > scores[other] {
            1.
        } else {
            0.
        };
        value += 1.2 * points;
        value -= 0.18 * scores[other].min(3) as f64;
    }
    value
}

#[derive(Default)]
struct Replies {
    entries: HashMap<u64, (Position, Vec<Choice>)>,
    size: usize,
}

#[inline]
fn key(player: usize, id: MoveId) -> u64 {
    mix(((player as u64) << 32) | id as u64)
}

impl Replies {
    fn reply(
        &mut self,
        node: &Position,
        table: &Catalog,
        key: u64,
        depth: usize,
        temperature: f64,
        rng: &mut Stream,
    ) -> MoveId {
        let mut best = Choice {
            id: 0,
            value: f64::NEG_INFINITY,
        };
        let mut consider = |candidate: Choice| {
            let value = candidate.value
                + if temperature == 0. {
                    0.
                } else {
                    temperature * rng.gumbel()
                };
            if value > best.value {
                best = Choice {
                    id: candidate.id,
                    value,
                };
            }
        };
        if let Some((previous, moves)) = self.entries.get(&key)
            && previous == node
        {
            for &item in moves {
                consider(item);
            }
        } else {
            let moves = legal(node, table);
            if moves.len() == 1 {
                return moves[0];
            }
            let store = (depth <= 5 || moves.len() <= 16)
                && self.entries.len() < 384
                && self.size + moves.len() <= 24_000;
            let _time = measure(Phase::Evaluation);
            let field = Territory::new(node, node.turn.unwrap());
            let mut cached = Vec::with_capacity(if store { moves.len() } else { 0 });
            for id in moves {
                let choice = Choice {
                    id,
                    value: field.score(table.placement(id)),
                };
                if store {
                    cached.push(choice);
                }
                consider(choice);
            }
            if store {
                self.size += cached.len();
                self.entries.insert(key, (*node, cached));
            }
        }
        best.id
    }

    fn rollout(
        &mut self,
        root: &Position,
        id: MoveId,
        table: &Catalog,
        seed: u64,
        principal: bool,
    ) -> f64 {
        let mut rng = Stream::new(seed);
        let player = root.turn.unwrap();
        let mut board = *root;
        let mut path = key(player, id);
        board.play_generated(id, table);
        let mut depth = 1;
        while let Some(mover) = board.turn {
            let temperature = if principal {
                0.
            } else if mover == player {
                0.12
            } else {
                0.54
            };
            let selected = self.reply(&board, table, path, depth, temperature, &mut rng);
            path = path.wrapping_add(key(mover, selected));
            board.play_generated(selected, table);
            depth += 1;
        }
        utility(&board, player)
    }
}

struct Contender {
    choice: Choice,
    sum: f64,
    estimate: f64,
}

pub fn race(
    board: &Position,
    table: &Catalog,
    choices: &[Choice],
    mut trials: u32,
    prior: f64,
    seed: u64,
) -> MoveId {
    let _time = measure(Phase::Playout);
    let mut field = choices
        .iter()
        .map(|&choice| Contender {
            choice,
            sum: 0.,
            estimate: 0.,
        })
        .collect::<Vec<_>>();
    let mut replies = Replies::default();
    let mut rng = Stream::new(seed);
    let mut visits = 0;
    while field.len() > 1 {
        for _ in 0..trials {
            let sample = rng.draw();
            for item in field.iter_mut() {
                item.sum += replies.rollout(board, item.choice.id, table, sample, visits == 0);
            }
            visits += 1;
        }
        for item in field.iter_mut() {
            item.estimate = item.sum / visits as f64 + prior * item.choice.value;
        }
        field.sort_by(|a, b| b.estimate.partial_cmp(&a.estimate).unwrap());
        field.truncate(field.len().div_ceil(2));
        trials *= 2;
    }
    field[0].choice.id
}

pub fn search(board: &Position, table: &Catalog, level: u8, seed: u64) -> MoveId {
    let legal = legal(board, table);
    if legal.len() == 1 {
        return legal[0];
    }
    if solo(board) {
        return solve(board, legal, table);
    }
    let who = board.turn.unwrap();
    let left = board.players[who].pieces();
    let (width, trials) = match level {
        21 => {
            if left > 10 {
                (1, 0)
            } else {
                (3, 1)
            }
        }
        22 => {
            if left > 12 {
                (1, 0)
            } else {
                (4, 1)
            }
        }
        23 => {
            if left > 14 {
                (1, 0)
            } else if left > 10 {
                (5, 1)
            } else {
                (8, 1)
            }
        }
        24 => match left {
            18..=21 => (1, 0),
            15..=17 => (6, 1),
            12..=14 => (9, 1),
            10..=11 => (12, 2),
            _ => (16, 3),
        },
        _ => unreachable!(),
    };
    let width = if legal.len() > 640 {
        width.min(2)
    } else if legal.len() > 400 {
        width.min(8)
    } else {
        width
    };
    let prior = if left > 13 {
        1.
    } else if left > 9 {
        0.55
    } else {
        0.25
    };
    let temperature = match level {
        21 => 0.90,
        22 => 0.67,
        _ => 0.11,
    };
    let mut choices = Vec::with_capacity(width + 1);
    {
        let _time = measure(Phase::Evaluation);
        let field = Territory::new(board, who);
        let mut rng = Stream::new(seed);
        for id in legal {
            let value = field.score(table.placement(id)) + temperature * rng.gumbel();
            if choices.len() == width
                && matches!(choices.last(),Some(Choice{value:old,..}) if value<=*old)
            {
                continue;
            }
            let i = choices.partition_point(|entry| entry.value >= value);
            choices.insert(i, Choice { id, value });
            choices.truncate(width);
        }
    }
    race(board, table, &choices, trials, prior, seed)
}

pub fn sample(board: &Position, id: MoveId, table: &Catalog, seed: u64) -> f64 {
    Replies::default().rollout(board, id, table, seed, false)
}
