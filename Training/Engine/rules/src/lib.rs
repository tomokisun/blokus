mod bits;
mod catalog;
pub mod measure;

pub use bits::{AREA, Bits, WIDTH};
pub use catalog::{Catalog, MoveId, Placement, SIZES};

pub const STARTS: [usize; 4] = [380, 0, 19, 399];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Seat {
    pub stock: u32,
    pub squares: u8,
    pub last: u8,
    pub passed: bool,
    pub cells: Bits,
    pub corners: Bits,
    pub edges: Bits,
}

impl Seat {
    pub fn pieces(self) -> u32 {
        self.stock.count_ones()
    }

    pub fn score(&self) -> i16 {
        if self.stock != 0 {
            -(self.squares as i16)
        } else if self.last == 0 {
            20
        } else {
            15
        }
    }

    #[inline(always)]
    pub fn out(&self) -> bool {
        self.passed || self.stock == 0
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Position {
    pub occupied: Bits,
    pub players: [Seat; 4],
    pub turn: Option<usize>,
    pub ply: u8,
}

impl Default for Position {
    fn default() -> Self {
        Self {
            occupied: Bits::default(),
            players: STARTS.map(|home| Seat {
                stock: (1 << 21) - 1,
                squares: 89,
                last: u8::MAX,
                passed: false,
                cells: Bits::default(),
                corners: Bits::bit(home),
                edges: Bits::default(),
            }),
            turn: Some(0),
            ply: 0,
        }
    }
}

impl Position {
    pub fn scores(&self) -> [i16; 4] {
        std::array::from_fn(|i| self.players[i].score())
    }

    pub fn passes(&self) -> u8 {
        self.players
            .iter()
            .enumerate()
            .fold(0, |v, (i, p)| v | ((p.passed as u8) << i))
    }

    #[inline]
    pub fn visit(
        &self,
        who: usize,
        catalog: &Catalog,
        mut action: impl FnMut(MoveId) -> bool,
    ) -> bool {
        let player = &self.players[who];
        if player.out() {
            return false;
        }
        let mut blocked = self.occupied | player.edges;
        for cell in player.corners.cells() {
            let above = cell < WIDTH || blocked.contains(cell - WIDTH);
            let left = cell.is_multiple_of(WIDTH) || blocked.contains(cell - 1);
            let direction = (!above as usize) * 2 + (!left as usize);
            let bucket = &catalog.buckets[4 * cell + direction];
            let mut stock = player.stock;
            while stock != 0 {
                let k = stock.trailing_zeros() as usize;
                stock &= stock - 1;
                let start = bucket.starts[k] as usize;
                let end = bucket.starts[k + 1] as usize;
                for candidate in &bucket.choices[start..end] {
                    let i = candidate.lane as usize;
                    if (blocked.0[i] & candidate.low
                        | blocked.0[i + 1] & candidate.high
                        | blocked.0[i + 2] & candidate.tail)
                        == 0
                        && action(candidate.id)
                    {
                        return true;
                    }
                }
            }
            blocked = blocked | Bits::bit(cell);
        }
        false
    }

    pub fn legal(&self, who: usize, catalog: &Catalog) -> Vec<MoveId> {
        let mut moves = Vec::with_capacity(128);
        self.visit(who, catalog, |id| {
            moves.push(id);
            false
        });
        moves
    }

    pub fn valid(&self, placement: &Placement) -> bool {
        let Some(mover) = self.turn else { return false };
        let seat = &self.players[mover];
        seat.stock & (1 << placement.piece) != 0
            && !placement.cells.intersects(self.occupied | seat.edges)
            && placement.cells.intersects(seat.corners)
    }

    #[inline]
    fn mobile(&self, who: usize, catalog: &Catalog) -> bool {
        let _time = measure::measure(measure::Phase::Moves);
        let seat = &self.players[who];
        !seat.corners.empty() && (seat.stock & 1 != 0 || self.visit(who, catalog, |_| true))
    }

    pub fn play(&mut self, id: MoveId, catalog: &Catalog) -> bool {
        if id as usize >= catalog.len() || !self.valid(catalog.placement(id)) {
            return false;
        }
        self.play_generated(id, catalog);
        true
    }

    #[inline]
    pub fn play_generated(&mut self, id: MoveId, catalog: &Catalog) {
        let mover = self.turn.unwrap();
        let placement = catalog.placement(id);
        debug_assert!(self.valid(placement));
        self.occupied = self.occupied | placement.cells;
        self.ply += 1;
        let active = &mut self.players[mover];
        active.stock &= !(1 << placement.piece);
        active.squares -= SIZES[placement.piece as usize];
        active.last = placement.piece;
        active.cells = active.cells | placement.cells;
        active.edges = active.edges | placement.edges;
        active.corners = (active.corners | placement.diagonals) - (active.edges | self.occupied);
        for distance in 1..4 {
            let other = &mut self.players[(mover + distance) & 3];
            other.corners = other.corners - placement.cells;
        }
        for distance in 1..=4 {
            let who = (mover + distance) & 3;
            if !self.players[who].out() {
                if self.mobile(who, catalog) {
                    self.turn = Some(who);
                    return;
                }
                self.players[who].passed = true;
            }
        }
        self.turn = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_cell_keeps_edges_and_corners_on_the_board() {
        for i in 0..AREA {
            let a = Bits::bit(i);
            assert_eq!(a.cells().collect::<Vec<_>>(), [i]);
            for j in 0..AREA {
                let row = (i / WIDTH).abs_diff(j / WIDTH);
                let column = (i % WIDTH).abs_diff(j % WIDTH);
                assert_eq!(a.edges().contains(j), row + column == 1);
                assert_eq!(a.diagonals().contains(j), row == 1 && column == 1);
            }
        }
    }

    #[test]
    fn generated_moves_match_a_full_scan_after_passes_and_at_the_start() {
        let table = Catalog::get();
        let mut board = Position::default();
        assert_eq!(board.scores(), [-89; 4]);
        let mut saw_pass = false;
        while let Some(turn) = board.turn {
            let mut generated = board.legal(turn, table);
            let selected = generated[(board.ply as usize * 71 + 5) % generated.len()];
            generated.sort_unstable();
            let expected = (0..table.len() as u16)
                .filter(|&id| board.valid(table.placement(id)))
                .collect::<Vec<_>>();
            assert_eq!(generated, expected);
            assert!(board.play(selected, table));
            assert!(!board.play(selected, table));
            saw_pass |= board.passes() != 0 && board.turn.is_some();
        }
        assert!(saw_pass);
        assert!(board.players.iter().all(Seat::out));
        assert!(board.ply <= 84);
    }

    #[test]
    fn finishing_score_depends_on_the_final_piece() {
        let mut seat = Position::default().players[0];
        seat.stock = 0;
        seat.last = 3;
        assert_eq!(seat.score(), 15);
        seat.last = 0;
        assert_eq!(seat.score(), 20);
    }
}
