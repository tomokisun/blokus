use crate::measure::{Phase, measure};
use kado_rules::{Bits, Catalog, MoveId, Placement, Position, SIZES};

#[derive(Clone, Copy, Default)]
struct Reach {
    corners: Bits,
    one: Bits,
    two: Bits,
    three: Bits,
    four: Bits,
}

impl Reach {
    #[inline(always)]
    fn new(corners: Bits, blocked: Bits) -> Self {
        let one = (corners | corners.edges()) - blocked;
        let two = (one | one.edges()) - blocked;
        let three = (two | two.edges()) - blocked;
        let four = (three | three.edges()) - blocked;
        Self {
            corners,
            one,
            two,
            three,
            four,
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Rival {
    blocked: Bits,
    reach: Reach,
}

impl Rival {
    #[inline]
    fn loss(&self, cells: Bits) -> f64 {
        let old = &self.reach;
        if !cells.intersects(old.four) {
            return 0.0;
        }
        let new = Reach::new(old.corners - cells, self.blocked | cells);
        0.22 * (old.corners.count() - new.corners.count()) as f64
            + 0.22 * (old.one.count() - new.one.count()) as f64
            + 0.14 * (old.four.count() - new.four.count()) as f64
    }
}

#[derive(Default)]
pub struct Territory {
    corners: Bits,
    blocked: Bits,
    rivals: [Rival; 3],
    count: usize,
    edges: Bits,
    immediate: Bits,
    contested: Bits,
    distant: Bits,
}

impl Territory {
    pub fn new(node: &Position, player: usize) -> Self {
        let mut field = Self {
            corners: node.players[player].corners,
            blocked: node.occupied | node.players[player].edges,
            ..Self::default()
        };
        for (i, seat) in node.players.iter().enumerate() {
            if i == player || seat.out() {
                continue;
            }
            let blocked = node.occupied | seat.edges;
            let reach = Reach::new(seat.corners, blocked);
            field.rivals[field.count] = Rival { blocked, reach };
            field.count += 1;
            field.edges = field.edges | seat.edges;
            field.immediate = field.immediate | reach.one;
            field.contested = field.contested | reach.two;
            field.distant = field.distant | reach.four;
        }
        field
    }

    #[inline]
    pub fn score(&self, p: &Placement) -> f64 {
        let cells = p.cells;
        let blocked = self.blocked | cells | p.edges;
        let next = Reach::new((self.corners | p.diagonals) - blocked, blocked);
        let space = 0.30 * next.one.count() as f64
            + 0.24 * next.two.count() as f64
            + 0.15 * next.three.count() as f64
            + 0.37 * next.four.count() as f64
            - 0.35 * next.corners.count() as f64;
        let exposure = 0.32 * (next.corners & self.contested).count() as f64
            + 0.43 * (next.two & self.contested).count() as f64
            + 0.18 * (next.four & self.distant).count() as f64;
        let access = 0.24 * (next.three & self.edges).count() as f64
            + 0.28 * (next.four & self.immediate).count() as f64;
        let invasion = 0.94 * (cells & self.distant).count() as f64
            - 0.25 * (cells & self.contested).count() as f64
            + 0.45 * (cells & self.edges).count() as f64;
        let denial = self.rivals[..self.count]
            .iter()
            .fold(0., |sum, rival| sum + rival.loss(cells));
        let urgency = match p.piece {
            18 | 17 | 9 | 20 | 5 | 16 | 14 => 1.4,
            10 | 15 | 4 | 8 => 0.65,
            0 => -2.15,
            _ => 0.,
        };
        2.65 * SIZES[p.piece as usize] as f64 + urgency + space - exposure
            + access
            + invasion
            + denial
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Prior {
    pub id: MoveId,
    pub score: f32,
    order: usize,
}

pub fn legal(board: &Position, catalog: &Catalog) -> Vec<MoveId> {
    let _time = measure(Phase::Moves);
    board.legal(board.turn.unwrap(), catalog)
}

pub fn ranked(board: &Position, catalog: &Catalog, width: usize) -> Vec<Prior> {
    let moves = legal(board, catalog);
    let _time = measure(Phase::Evaluation);
    let field = Territory::new(board, board.turn.unwrap());
    let mut priors = moves
        .iter()
        .enumerate()
        .map(|(order, &id)| Prior {
            id,
            score: field.score(catalog.placement(id)) as f32,
            order,
        })
        .collect::<Vec<_>>();
    let compare = |a: &Prior, b: &Prior| b.score.total_cmp(&a.score).then(a.order.cmp(&b.order));
    if priors.len() > width {
        priors.select_nth_unstable_by(width, compare);
        priors.truncate(width);
    }
    priors.sort_unstable_by(compare);
    priors
}
