use crate::records::Result;
use kado_rules::{AREA, Catalog, Position};
use kado_search::{
    deep::decide,
    encoder::{CONTEXT, Features, POLICY},
    network::{Budget, Evaluator, Prediction, Tier},
};
use std::{
    io::{BufRead, Cursor, Read},
    pin::pin,
    sync::Mutex,
    task::{Context, Poll, Waker},
};

const SAMPLE: usize = 4 * (AREA + CONTEXT + POLICY + 4);

struct Trace {
    data: Cursor<Vec<u8>>,
    failed: Option<String>,
}

fn bytes<const N: usize>(input: &mut impl Read) -> Result<[u8; N]> {
    let mut data = [0; N];
    input.read_exact(&mut data)?;
    Ok(data)
}

impl Trace {
    fn next(&mut self, features: &Features) -> Result<Prediction> {
        let offset = self.data.position() as usize / SAMPLE;
        for word in features.cells {
            if word.to_le_bytes() != bytes(&mut self.data)? {
                return Err(format!("cell in prediction {offset}").into());
            }
        }
        for value in features.context {
            if value.to_le_bytes() != bytes(&mut self.data)? {
                return Err(format!("context in prediction {offset}").into());
            }
        }
        let mut row = Box::new([0.; POLICY + 4]);
        for value in row.iter_mut() {
            *value = f32::from_le_bytes(bytes(&mut self.data)?);
        }
        Ok(Prediction(row))
    }
}

struct Recorded(Mutex<Trace>);

impl Evaluator for Recorded {
    async fn evaluate(&self, inputs: Vec<Features>) -> Vec<Prediction> {
        let mut trace = self.0.lock().unwrap();
        inputs
            .iter()
            .map(|features| {
                if trace.failed.is_none() {
                    match trace.next(features) {
                        Ok(row) => return row,
                        Err(error) => trace.failed = Some(error.to_string()),
                    }
                }
                Prediction(Box::new([0.; POLICY + 4]))
            })
            .collect()
    }
}

pub fn compare(mut input: impl BufRead) -> Result<()> {
    if &bytes::<8>(&mut input)? != b"KADXNET1" {
        return Err("invalid tree trace".into());
    }
    let table = Catalog::get();
    let mut board = Position::default();
    let mut counts = [0usize; 2];
    let mut evaluated = 0;
    while !input.fill_buf()?.is_empty() {
        let [level] = bytes(&mut input)?;
        let tier = match level {
            27 => Tier::Compact,
            28 => Tier::Guided,
            _ => return Err("unknown tier".into()),
        };
        let seed = u64::from_le_bytes(bytes(&mut input)?);
        let played = u32::from_le_bytes(bytes(&mut input)?);
        let expected = u32::from_le_bytes(bytes(&mut input)?);
        let length = u32::from_le_bytes(bytes(&mut input)?) as usize;
        if !length.is_multiple_of(SAMPLE) || length > 497 * SAMPLE {
            return Err("invalid tree payload".into());
        }
        let mut data = vec![0; length];
        input.read_exact(&mut data)?;
        let evaluator = Recorded(Mutex::new(Trace {
            data: Cursor::new(data),
            failed: None,
        }));
        let action = {
            let future = pin!(decide(&board, table, seed, &evaluator, Budget::phone(tier)));
            let Poll::Ready(choice) = future.poll(&mut Context::from_waker(Waker::noop())) else {
                return Err("asynchronous replay".into());
            };
            choice.id
        };
        let trace = evaluator.0.into_inner().unwrap();
        if let Some(error) = trace.failed {
            return Err(format!("level {level}, seed {seed}, ply {}: {error}", board.ply).into());
        }
        if trace.data.position() as usize != length || table.placement(action).wire() != expected {
            return Err(format!(
                "decision mismatch, level {level}, seed {seed}, ply {}",
                board.ply
            )
            .into());
        }
        counts[level as usize - 27] += 1;
        evaluated += length / SAMPLE;
        let Some(id) = table.find(
            (played >> 12) as u8,
            ((played >> 9) & 7) as u8,
            (played & 511) as usize,
        ) else {
            return Err("invalid move".into());
        };
        if !board.play(id, table) {
            return Err("illegal trace action".into());
        }
        if board.turn.is_none() {
            board = Position::default();
        }
    }
    if board.ply != 0 || counts.contains(&0) {
        return Err("incomplete trace".into());
    }
    println!(
        "level27 {} level28 {} evaluations {evaluated}",
        counts[0], counts[1]
    );
    Ok(())
}
