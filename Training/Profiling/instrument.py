import shutil
from pathlib import Path
import sys


def inject(directory, component, file, token, phase, label, after=False, skip=0):
    path = directory / "Sources" / component / (file + ".swift")
    text = path.read_text()
    offset = -1
    for _ in range(skip + 1):
        offset = text.index(token, offset + 1)
    if after:
        offset = text.index("\n", offset) + 1
    indent = " " * (len(text[offset:]) - len(text[offset:].lstrip(" ")))
    insert = (f'{indent}let phaseX1 = PhaseMeter.start(.{phase}, "{label}")\n'
              f'{indent}defer {{ phaseX1?.finish() }}\n')
    path.write_text(text[:offset] + insert + text[offset:])


def instrument(base):
    rules = "KadoRules"
    ai = "KadoAI"
    shutil.copy(Path(__file__).with_name("PhaseMeter.swift"), base / "Sources/KadoRules")
    inject(base, rules, "Position", "  public func legalMoves(for player:", "moves", "LegalMoves", True)
    if "func placementCounts" in (base / "Sources/KadoRules/Position.swift").read_text():
        inject(base, rules, "Position", "  package func placementCounts(", "moves", "PlacementCounts", True)
    inject(base, rules, "Position", "  package func placements()", "moves", "Placements", True)
    inject(base, rules, "PlayerState", "  func canMove(", "moves", "Pass", True)
    inject(base, ai, "PositionFeatures", "  package init(_ position: Position, perspective:", "encoding", "Encoding", True)
    inject(base, ai, "NeuralOpponent", "  func infer(", "inference", "Inference", True)
    inject(base, ai, "NeuralOpponent", "  private func reply(", "evaluation", "ReplyScore", True)
    inject(base, ai, "PolicyCandidates", "  package static func ranked(", "evaluation", "PolicyRank", True)
    inject(base, ai, "Playout", "      let territory = Territory(", "evaluation", "RolloutScores")
    inject(base, ai, "Playout", "        let field = Territory(", "evaluation", "PrincipalScores")
    inject(base, ai, "TournamentSearch", "    let territory = Territory(", "evaluation", "RootScores")
    inject(base, ai, "TournamentSearch", "    var contenders =", "playouts", "Playouts")
    inject(base, ai, "SoloSearch", "    self.reports = reports", "playouts", "Solo")
    inject(base, ai, "Opponent", "    let field = Evaluation(", "evaluation", "Shortlist")
    inject(base, ai, "ReplySearch", "  private func value(of choice:", "playouts", "Replies", True)
    inject(base, ai, "ReplySearch", "    let field = Evaluation(", "evaluation", "Reply")
    inject(base, ai, "SearchEvaluation", "    let territory = Territory(", "evaluation", "Analyser")
    inject(base, ai, "MoveAnalyser", "    let field = Evaluation(", "evaluation", "Development")
    inject(base, ai, "Playout", "  func principalValue(", "playouts", "Principal", True)
    path = base / "Sources/KadoAI/InferenceSession.swift"
    text = path.read_text().replace("import Synchronization", "import Darwin\nimport KadoRules\nimport Synchronization")
    text = text.replace("  let inputs: [PositionFeatures]", """  let owner = PhaseMeter.current
  let submitted = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
  let inputs: [PositionFeatures]""")
    text = text.replace("  func run() async {", """  func run() async {
    owner?.queued(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - submitted)""")
    path.write_text(text)


if __name__ == "__main__":
    instrument(Path(sys.argv[1]))
