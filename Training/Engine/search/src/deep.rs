use crate::{
    encoder::{CANDIDATES, Features},
    forest,
    measure::{Phase, measure},
    network::{Budget, Decision, Evaluator, center, predictions, weight},
    territory::{Territory, legal, ranked},
    tournament::{Choice, Stream, race, solo, solve},
};
use kado_rules::{Catalog, Position};

fn reply(node: &mut Position, table: &Catalog, random: &mut Stream) {
    let _time = measure(Phase::Evaluation);
    let field = Territory::new(node, node.turn.unwrap());
    let moves = legal(node, table);
    let mut best = Choice {
        id: moves[0],
        value: f64::NEG_INFINITY,
    };
    for id in moves {
        let value = field.score(table.placement(id)) + 0.11 * random.gumbel();
        if value > best.value {
            best = Choice { id, value };
        }
    }
    node.play_generated(best.id, table);
}

async fn margins(
    nodes: &[Position],
    player: usize,
    table: &Catalog,
    evaluator: &impl Evaluator,
) -> Vec<f64> {
    predictions(nodes, table, evaluator)
        .await
        .into_iter()
        .zip(nodes)
        .map(|(policy, board)| match policy {
            Some(output) => output.margin(player, board.turn.unwrap()),
            None => center(board.scores().map(f64::from))[player],
        })
        .collect()
}

async fn replies(
    board: &Position,
    choices: &mut [Choice],
    table: &Catalog,
    evaluator: &impl Evaluator,
    seed: u64,
) {
    let player = board.turn.unwrap();
    let mut nodes = choices
        .iter()
        .map(|choice| {
            let mut child = *board;
            child.play_generated(choice.id, table);
            child
        })
        .collect::<Vec<_>>();
    let immediate = margins(&nodes, player, table, evaluator).await;
    for node in &mut nodes {
        let mut random = Stream::new(seed);
        while node.turn.is_some_and(|who| who != player) && !node.players[player].out() {
            reply(node, table, &mut random);
        }
    }
    let continuation = margins(&nodes, player, table, evaluator).await;
    for ((choice, first), next) in choices.iter_mut().zip(immediate).zip(continuation) {
        choice.value +=
            weight(board.players[player].pieces()) * (0.55 * first + (1. - 0.55) * next);
    }
    choices.sort_by(|a, b| b.value.partial_cmp(&a.value).unwrap());
}

pub async fn decide(
    board: &Position,
    table: &Catalog,
    seed: u64,
    evaluator: &impl Evaluator,
    budget: Budget,
) -> Decision {
    let player = board.turn.unwrap();
    let remaining = board.players[player].pieces();
    let alone = solo(board);
    let priors = ranked(board, table, if alone { usize::MAX } else { CANDIDATES });
    if priors.len() == 1 {
        return Decision::single(priors[0].id);
    }
    if alone {
        return Decision::single(solve(board, priors.iter().map(|p| p.id).collect(), table));
    }
    let features = Features::new(board, player, table);
    let root = evaluator.evaluate(vec![features]).await.pop().unwrap();
    let mut choices = root.order(board, table, &priors, budget.tier, Some(seed));
    if remaining > 19 {
        return Decision::single(choices[0].id);
    }
    choices.truncate(16);
    if remaining <= 8 {
        replies(board, &mut choices, table, evaluator, seed).await;
        return Decision::single(race(board, table, &choices, 6, 0.10, seed));
    }
    let leaders = forest::select(board, &choices, table, evaluator, budget).await;
    let mut decision = Decision::single(leaders.actions[0].id);
    for (id, visits) in leaders.counts {
        let slot = priors.iter().position(|p| p.id == id).unwrap();
        decision.visits[slot] = visits;
    }
    if remaining <= 17 && leaders.actions.len() > 1 {
        let trials = if remaining > 12 { 3 } else { 7 };
        let prior = if remaining > 13 { 1.0 } else { 0.45 };
        decision.id = race(board, table, &leaders.actions, trials, prior, seed);
    }
    decision
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::encoder::POLICY;
    use crate::network::{Prediction, Tier};
    use std::{
        pin::pin,
        task::{Context, Waker},
    };

    struct Flat;

    impl Evaluator for Flat {
        async fn evaluate(&self, inputs: Vec<Features>) -> Vec<Prediction> {
            inputs
                .iter()
                .map(|_| Prediction(Box::new([0.; POLICY + 4])))
                .collect()
        }
    }

    #[test]
    fn phone_stages_preserve_every_initial_evaluation_and_halving_visit() {
        let table = Catalog::get();
        let mut board = Position::default();
        for _ in 0..8 {
            let id = ranked(&board, table, 1)[0].id;
            board.play_generated(id, table);
        }
        for (tier, expected) in [(Tier::Compact, 264), (Tier::Guided, 496)] {
            let task = pin!(decide(&board, table, 17, &Flat, Budget::phone(tier)));
            let decision = task.poll(&mut Context::from_waker(Waker::noop()));
            let std::task::Poll::Ready(answer) = decision else {
                panic!()
            };
            assert!(board.valid(table.placement(answer.id)));
            assert_eq!(answer.visits.iter().sum::<u32>(), expected);
            assert_eq!(answer.visits.iter().filter(|v| **v > 0).count(), 16);
        }
    }
}
