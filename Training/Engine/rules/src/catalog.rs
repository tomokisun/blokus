use crate::{AREA, Bits, WIDTH};
use std::sync::OnceLock;

const LAYOUTS: [&str; 21] = [
    "#",
    "##",
    "###",
    "#./##",
    "####",
    "##/##",
    "###/.#.",
    "#./#./##",
    "##./.##",
    ".##/##./.#.",
    "#####",
    "#./#./#./##",
    "##../.###",
    "##/##/#.",
    "###/.#./.#.",
    "#.#/###",
    "#../#../###",
    "#../##./.##",
    ".#./###/.#.",
    "####/.#..",
    "##./.#./.##",
];

pub const SIZES: [u8; 21] = [
    1, 2, 3, 3, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5,
];
pub type MoveId = u16;
type Shape = Vec<(usize, usize)>;

fn variants(layout: &str) -> Vec<Shape> {
    let original: Shape = layout
        .split('/')
        .enumerate()
        .flat_map(|(r, line)| {
            line.bytes()
                .enumerate()
                .filter(|x| x.1 == b'#')
                .map(move |(c, _)| (r, c))
        })
        .collect();
    let width = original.iter().map(|p| p.1).max().unwrap();
    let reflected = original.iter().map(|&(r, c)| (r, width - c)).collect();
    let mut shapes = Vec::new();
    for mut shape in [original, reflected] {
        for _ in 0..4 {
            shape.sort_unstable();
            if !shapes.contains(&shape) {
                shapes.push(shape.clone());
            }
            let height = shape.iter().map(|p| p.0).max().unwrap();
            shape = shape.into_iter().map(|(r, c)| (c, height - r)).collect();
        }
    }
    shapes
}

#[derive(Clone, Copy, Debug)]
pub struct Placement {
    pub cells: Bits,
    pub edges: Bits,
    pub diagonals: Bits,
    pub origin: u16,
    pub piece: u8,
    pub facing: u8,
}

impl Placement {
    pub fn wire(&self) -> u32 {
        u32::from(self.origin) | (u32::from(self.facing) << 9) | (u32::from(self.piece) << 12)
    }
}

#[derive(Clone, Copy)]
pub(crate) struct Candidate {
    pub id: MoveId,
    pub lane: u8,
    pub low: u64,
    pub high: u64,
    pub tail: u64,
}

#[derive(Clone, Default)]
pub(crate) struct Bucket {
    pub starts: [u16; 22],
    pub choices: Vec<Candidate>,
}

pub struct Catalog {
    placements: Vec<Placement>,
    lookup: Vec<MoveId>,
    pub(crate) buckets: Vec<Bucket>,
}

impl Catalog {
    fn new() -> Self {
        let mut table = Catalog {
            placements: Vec::with_capacity(32000),
            lookup: vec![MoveId::MAX; 21 * 8 * AREA],
            buckets: vec![Bucket::default(); AREA * 4],
        };
        for (piece, layout) in LAYOUTS.iter().enumerate() {
            for (facing, shape) in variants(layout).iter().enumerate() {
                let top = shape.iter().map(|p| p.0).max().unwrap();
                let right = shape.iter().map(|p| p.1).max().unwrap();
                for row in 0..WIDTH - top {
                    for col in 0..WIDTH - right {
                        let origin = row * WIDTH + col;
                        let cells = shape.iter().fold(Bits::default(), |mask, &(r, c)| {
                            mask | Bits::bit(origin + r * WIDTH + c)
                        });
                        let id = MoveId::try_from(table.placements.len()).unwrap();
                        table.lookup[(piece * 8 + facing) * AREA + origin] = id;
                        table.placements.push(Placement {
                            cells,
                            edges: cells.edges(),
                            diagonals: cells.diagonals(),
                            piece: piece as u8,
                            facing: facing as u8,
                            origin: origin as u16,
                        });
                        let lane = (row / 3).min(4);
                        let entry = Candidate {
                            id,
                            lane: lane as u8,
                            low: cells.0[lane],
                            high: cells.0[lane + 1],
                            tail: cells.0[lane + 2],
                        };
                        for &(r, c) in shape {
                            let cell = origin + r * WIDTH + c;
                            for (direction, dr, dc) in
                                [(0, -1, -1), (1, -1, 1), (2, 1, -1), (3, 1, 1)]
                            {
                                if !shape.contains(&(r.wrapping_add_signed(dr), c))
                                    && !shape.contains(&(r, c.wrapping_add_signed(dc)))
                                {
                                    table.buckets[4 * cell + direction].choices.push(entry);
                                }
                            }
                        }
                    }
                }
            }
            for bucket in &mut table.buckets {
                bucket.starts[piece + 1] = u16::try_from(bucket.choices.len()).unwrap();
            }
        }
        table
    }

    pub fn get() -> &'static Self {
        static CATALOG: OnceLock<Catalog> = OnceLock::new();
        CATALOG.get_or_init(Catalog::new)
    }

    #[inline(always)]
    pub fn placement(&self, id: MoveId) -> &Placement {
        &self.placements[id as usize]
    }

    pub fn len(&self) -> usize {
        self.placements.len()
    }
    pub fn is_empty(&self) -> bool {
        self.placements.is_empty()
    }

    pub fn find(&self, piece: u8, facing: u8, origin: usize) -> Option<MoveId> {
        if piece >= 21 || facing >= 8 || origin >= AREA {
            return None;
        }
        let value = self.lookup[(piece as usize * 8 + facing as usize) * AREA + origin];
        (value != MoveId::MAX).then_some(value)
    }
}
