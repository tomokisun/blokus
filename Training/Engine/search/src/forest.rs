use crate::{
    encoder::CANDIDATES,
    network::{Budget, Evaluator, Margins, Prediction, Tier, center, predictions, weight},
    territory::ranked,
    tournament::Choice,
};
use kado_rules::{Catalog, MoveId, Position};

struct Edge {
    action: MoveId,
    probability: f64,
    child: Option<usize>,
}

struct Node {
    board: Position,
    estimate: Margins,
    total: Margins,
    visits: u32,
    policy: Option<Prediction>,
    edges: Vec<Edge>,
}

impl Node {
    fn new(board: Position, policy: Option<Prediction>) -> Self {
        let values = match &policy {
            Some(prediction) => std::array::from_fn(|i| prediction.margin(i, board.turn.unwrap())),
            None => board.scores().map(|s| s.min(4) as f64),
        };
        let estimate = center(values);
        Self {
            board,
            estimate,
            total: estimate,
            visits: 1,
            policy,
            edges: Vec::new(),
        }
    }

    fn expand(&mut self, table: &Catalog, tier: Tier) {
        let Some(prediction) = self.policy.take() else {
            return;
        };
        let prior = ranked(&self.board, table, CANDIDATES);
        let options = prediction.order(&self.board, table, &prior, tier, None);
        let scale = tier.scale(self.board.ply);
        let best = options[0].value;
        self.edges = options
            .iter()
            .take(10)
            .map(|choice| Edge {
                action: choice.id,
                probability: (0.8 * scale * (choice.value - best)).exp(),
                child: None,
            })
            .collect();
        let sum = self.edges.iter().map(|e| e.probability).sum::<f64>();
        for edge in &mut self.edges {
            edge.probability /= sum;
        }
    }
}

struct Tree {
    root: Choice,
    nodes: Vec<Node>,
    path: Vec<usize>,
    pending: Option<usize>,
}

impl Tree {
    fn new(root: Choice, initial: Node) -> Self {
        Self {
            root,
            nodes: vec![initial],
            path: Vec::new(),
            pending: None,
        }
    }

    fn descend(&mut self, table: &Catalog, tier: Tier) -> Position {
        self.path.clear();
        self.pending = None;
        let mut index = 0;
        loop {
            self.path.push(index);
            let Some(mover) = self.nodes[index].board.turn else {
                return self.nodes[index].board;
            };
            self.nodes[index].expand(table, tier);
            let node = &self.nodes[index];
            let count = node.visits as f64;
            let exploration = 4.0 * count.sqrt();
            let unvisited = node.total[mover] / count - 0.25;
            let mut best = f64::NEG_INFINITY;
            let mut action = 0;
            for (i, edge) in node.edges.iter().enumerate() {
                let value = match edge.child {
                    Some(next) => {
                        let child = &self.nodes[next];
                        let n = child.visits as f64;
                        child.total[mover] / n + exploration * edge.probability / (1. + n)
                    }
                    None => unvisited + exploration * edge.probability,
                };
                if value > best {
                    best = value;
                    action = i;
                }
            }
            if let Some(child) = node.edges[action].child {
                index = child;
            } else {
                self.pending = Some(action);
                let mut child = node.board;
                child.play_generated(node.edges[action].action, table);
                return child;
            }
        }
    }

    fn backup(&mut self, leaf: Node) {
        let estimate = leaf.estimate;
        if let Some(action) = self.pending {
            self.nodes[*self.path.last().unwrap()].edges[action].child = Some(self.nodes.len());
            self.nodes.push(leaf);
        }
        for &index in &self.path {
            let node = &mut self.nodes[index];
            node.visits += 1;
            for (total, value) in node.total.iter_mut().zip(estimate) {
                *total += value;
            }
        }
    }

    fn choice(&self, player: usize, weight: f64) -> Choice {
        let root = &self.nodes[0];
        let estimate = root.estimate[player] * 0.2 + root.total[player] / root.visits as f64 * 0.8;
        Choice {
            id: self.root.id,
            value: self.root.value + weight * estimate,
        }
    }
}

pub struct Leaders {
    pub actions: Vec<Choice>,
    pub counts: Vec<(MoveId, u32)>,
}

pub async fn select(
    board: &Position,
    choices: &[Choice],
    table: &Catalog,
    evaluator: &impl Evaluator,
    budget: Budget,
) -> Leaders {
    let player = board.turn.unwrap();
    let weight = weight(board.players[player].pieces());
    let roots = choices
        .iter()
        .map(|choice| {
            let mut child = *board;
            child.play_generated(choice.id, table);
            child
        })
        .collect::<Vec<_>>();
    let predictions_at_roots = predictions(&roots, table, evaluator).await;
    let mut forest = choices
        .iter()
        .copied()
        .zip(roots)
        .zip(predictions_at_roots)
        .map(|((choice, child), policy)| Tree::new(choice, Node::new(child, policy)))
        .collect::<Vec<_>>();
    let mut order = (0..choices.len()).collect::<Vec<_>>();
    for (width, visits) in budget.stages(choices.len()) {
        order.truncate(width);
        for _ in 0..visits {
            let leaves = order
                .iter()
                .map(|&i| forest[i].descend(table, budget.tier))
                .collect::<Vec<_>>();
            let estimates = predictions(&leaves, table, evaluator).await;
            for ((&i, child), prediction) in order.iter().zip(leaves).zip(estimates) {
                forest[i].backup(Node::new(child, prediction));
            }
            order.sort_by(|&a, &b| {
                forest[b]
                    .choice(player, weight)
                    .value
                    .partial_cmp(&forest[a].choice(player, weight).value)
                    .unwrap()
            });
        }
    }
    Leaders {
        actions: order
            .iter()
            .map(|&i| forest[i].choice(player, weight))
            .collect(),
        counts: forest
            .iter()
            .map(|tree| (tree.root.id, tree.nodes[0].visits))
            .collect(),
    }
}
