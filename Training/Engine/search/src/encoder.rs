use crate::measure::{Phase, measure};
use kado_rules::{AREA, Bits, Catalog, Placement, Position, SIZES, WIDTH};

pub const PLANES: usize = 24;
pub const CONTEXT: usize = 208;
pub const POLICY: usize = 1221;
pub const OUTPUT: usize = 2025;
pub const CANDIDATES: usize = 32;
pub const KEYS: usize = 28;
pub const PAD: u16 = POLICY as u16;

#[repr(C)]
#[derive(Debug)]
pub struct Features {
    pub cells: [u32; AREA],
    pub context: [f32; CONTEXT],
}

const fn rotations() -> [[u16; AREA]; 4] {
    let mut values = [[0; AREA]; 4];
    let mut i = 0;
    while i < AREA {
        let mut p = 0;
        let mut r = i / WIDTH;
        let mut c = i % WIDTH;
        while p < 4 {
            values[p][i] = (r * WIDTH + c) as u16;
            (r, c) = (WIDTH - 1 - c, r);
            p += 1;
        }
        i += 1;
    }
    values
}

pub static ROTATE: [[u16; AREA]; 4] = rotations();

impl Features {
    pub fn new(node: &Position, mover: usize, catalog: &Catalog) -> Self {
        let _time = measure(Phase::Encoding);
        let mut result = Self {
            cells: [0; AREA],
            context: [0.; CONTEXT],
        };
        let mut ranges = [Bits::default(); 4];
        for (index, range) in ranges.iter_mut().enumerate() {
            let who = (index + mover) & 3;
            let seat = &node.players[who];
            let forbidden = node.occupied | seat.edges;
            let corners = if seat.out() {
                Bits::default()
            } else {
                seat.corners
            };
            let one = (corners | corners.edges()) - forbidden;
            let two = (one | one.edges()) - forbidden;
            let three = (two | two.edges()) - forbidden;
            let four = (three | three.edges()) - forbidden;
            *range = four;
            for (plane, mask) in [seat.cells, corners, forbidden, one, two, four]
                .into_iter()
                .enumerate()
            {
                let bit = 1 << (4 * plane + index);
                for cell in mask.cells() {
                    result.cells[ROTATE[mover][cell] as usize] |= bit;
                }
            }
            let counts = {
                let _time = measure(Phase::Moves);
                let mut counts = [0u32; 21];
                node.visit(who, catalog, |id| {
                    counts[catalog.placement(id).piece as usize] += 1;
                    false
                });
                counts
            };
            let ctx = &mut result.context[index * 52..][..52];
            let mut playable = 0u8;
            for (kind, count) in counts.into_iter().enumerate() {
                if seat.stock & (1 << kind) != 0 {
                    ctx[kind] = 1.;
                    if count > 0 {
                        playable += SIZES[kind];
                        ctx[21 + kind] = (32 - count.leading_zeros()) as f32 / 8.;
                    }
                }
            }
            ctx[42] = (21 - seat.pieces()) as f32 / 21.;
            ctx[43] = seat.squares as f32 / 89.;
            ctx[44] = u8::from(seat.out()) as f32;
            ctx[45] = corners.count() as f32 / 16.;
            ctx[46] = one.count() as f32 / 50.;
            ctx[47] = two.count() as f32 / 100.;
            ctx[48] = four.count() as f32 / 200.;
            ctx[49] = playable as f32 / 89.;
            ctx[50] = node.ply as f32 / 84.;
        }
        for (i, &area) in ranges.iter().enumerate() {
            let mut exclusive = area;
            for (j, &other) in ranges.iter().enumerate() {
                if j != i {
                    exclusive = exclusive - other;
                }
            }
            result.context[i * 52 + 51] = exclusive.count() as f32 / 80.;
        }
        result
    }
}

pub struct Encoding {
    mover: usize,
    forbidden: Bits,
    corners: Bits,
}

impl Encoding {
    pub fn new(board: &Position, mover: usize) -> Self {
        Self {
            mover,
            forbidden: board.occupied | board.players[mover].edges,
            corners: board.players[mover].corners,
        }
    }

    #[inline]
    pub fn emit(&self, p: &Placement, mut visit: impl FnMut(u16)) {
        let blocked = p.cells | self.forbidden;
        let edges = p.edges - blocked;
        let fresh = p.diagonals - (blocked | self.corners | edges);
        for (plane, bits) in [p.cells, edges, fresh].into_iter().enumerate() {
            for cell in bits.cells() {
                visit((plane * AREA) as u16 + ROTATE[self.mover][cell]);
            }
        }
        visit(1200 + p.piece as u16);
    }

    pub fn indices(&self, p: &Placement) -> [u16; KEYS] {
        let mut row = [PAD; KEYS];
        let mut index = 0;
        self.emit(p, |key| {
            row[index] = key;
            index += 1;
        });
        row
    }
}
