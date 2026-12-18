use crate::{
    encoder::{CANDIDATES, Encoding, Features, POLICY},
    territory::Prior,
    tournament::{Choice, Stream},
};
use kado_rules::{Catalog, MoveId, Position};

pub type Margins = [f64; 4];
pub type Visits = [u32; CANDIDATES];

pub struct Prediction(pub Box<[f32; POLICY + 4]>);

pub trait Evaluator: Sync {
    fn evaluate(&self, inputs: Vec<Features>) -> impl Future<Output = Vec<Prediction>> + Send;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Tier {
    Compact,
    Guided,
}

#[derive(Clone, Copy)]
pub struct Budget {
    pub tier: Tier,
    pub visits: [u32; 3],
}

impl Budget {
    pub fn phone(tier: Tier) -> Self {
        let visits = match tier {
            Tier::Compact => [6, 10, 18],
            Tier::Guided => [10, 20, 40],
        };
        Self { tier, visits }
    }

    pub fn stages(&self, width: usize) -> [(usize, u32); 3] {
        [
            (width, self.visits[0]),
            (width.min(8), self.visits[1]),
            (width.min(4), self.visits[2]),
        ]
    }
}

impl Tier {
    pub fn scale(self, ply: u8) -> f64 {
        match self {
            Self::Compact => match ply {
                0..16 => 9.,
                16..28 => 1.,
                28..48 | 56..64 => 0.9,
                48..56 => 0.6,
                _ => 1.5,
            },
            Self::Guided => match ply {
                0..8 => 8.64,
                8..16 => 0.94,
                16..28 => 0.70,
                28..40 => 0.77,
                40..48 => 0.85,
                48..64 => 0.64,
                _ => 1.14,
            },
        }
    }
}

pub struct Decision {
    pub id: MoveId,
    pub visits: Visits,
}

impl Decision {
    pub fn single(id: MoveId) -> Self {
        Self {
            id,
            visits: [0; CANDIDATES],
        }
    }
}

impl Prediction {
    pub fn margin(&self, player: usize, mover: usize) -> f64 {
        12. * self.0[POLICY + ((player + 4 - mover) & 3)] as f64
    }

    pub fn order(
        &self,
        board: &Position,
        table: &Catalog,
        priors: &[Prior],
        tier: Tier,
        seed: Option<u64>,
    ) -> Vec<Choice> {
        let mut random = seed.map(Stream::new);
        let encoding = Encoding::new(board, board.turn.unwrap());
        let scale = tier.scale(board.ply);
        let strength = if tier == Tier::Guided { 1.0 } else { 0.55 };
        let mut choices = priors
            .iter()
            .take(CANDIDATES)
            .map(|p| {
                let mut residual = 0.;
                encoding.emit(table.placement(p.id), |i| {
                    residual += self.0[i as usize] as f64
                });
                let adjustment = strength * residual / scale;
                let noise = random.as_mut().map_or(0., |r| 0.11 * r.gumbel());
                Choice {
                    id: p.id,
                    value: p.score as f64 + adjustment + noise,
                }
            })
            .collect::<Vec<_>>();
        choices.sort_by(|a, b| b.value.partial_cmp(&a.value).unwrap());
        choices
    }
}

pub fn weight(remaining: u32) -> f64 {
    match remaining {
        14.. => 4.8,
        10.. => 3.2,
        _ => 1.3,
    }
}

pub fn center(values: Margins) -> Margins {
    let mean = values.iter().sum::<f64>() / 4.;
    values.map(|x| x - mean)
}

pub async fn predictions(
    nodes: &[Position],
    table: &Catalog,
    evaluator: &impl Evaluator,
) -> Vec<Option<Prediction>> {
    let features = nodes
        .iter()
        .filter_map(|board| board.turn.map(|mover| Features::new(board, mover, table)))
        .collect::<Vec<_>>();
    let predictions = if features.is_empty() {
        Vec::new()
    } else {
        evaluator.evaluate(features).await
    };
    let mut iter = predictions.into_iter();
    nodes
        .iter()
        .map(|node| {
            node.turn
                .map(|_| iter.next().expect("missing network output"))
        })
        .collect()
}
