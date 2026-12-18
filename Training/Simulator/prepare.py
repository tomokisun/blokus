from pathlib import Path
import subprocess
import tempfile


here = Path(__file__).resolve().parent
project = here.parents[1]
destination = Path(tempfile.mkdtemp(prefix="kado-turn-probe-"))
client = destination / "Client"
client.mkdir()


def unpack(where, revision, *files):
    data = subprocess.check_output(["git", "archive", revision, *files], cwd=project)
    subprocess.run(["tar", "-xf", "-", "-C", where], input=data, check=True)


def replace(file, old, new):
    text = file.read_text()
    if text.count(old) != 1:
        raise ValueError(f"Expected one matching statement in {file.name}")
    file.write_text(text.replace(old, new))


unpack(destination, "HEAD", "Package.swift", "Sources", "Training/Export", "Tests")
unpack(client, "74ab3a0876d443dd5a5730f7a9a213f3451efcdf:App")
table = destination / "Sources/KadoMatchmaking/ComputerTable.swift"
if "static let neuralTable" not in table.read_text():
    table.write_text(table.read_text() + """
#if DEBUG
extension ComputerTable {
  public static let neuralTable = ComputerTable(
    yellow: Level(rawValue: 25)!, red: Level(rawValue: 26)!, green: Level(rawValue: 25)!)
}
#endif
""")
table.write_text(table.read_text() + """
#if DEBUG
extension ComputerTable {
  public static let longThinkTable = ComputerTable(
    yellow: .strongest, red: .strongest, green: .strongest)
}
#endif
""")
scenario = client / "Kado/Debug/Scenario.swift"
replace(scenario, "case .thinking: 33", 'case .thinking: 33\n      case .resume: ProcessInfo.processInfo.arguments.contains("-long-think-table") ? 33 : 32')
replace(scenario, "var match = Match(table: data.profile.nextTable, seed: showcase.seed)",
        """let extended = ProcessInfo.processInfo.arguments.contains("-long-think-table")
        var match = Match(table: extended ? .longThinkTable : data.profile.nextTable, seed: showcase.seed)""")
replace(scenario, "if arguments.contains(\"-neural-table\") { model.tableOverride = .neuralTable }",
        """if arguments.contains("-neural-table") { model.tableOverride = .neuralTable }
      if arguments.contains("-long-think-table") { model.tableOverride = .longThinkTable }""")
trace = client / "Kado/Debug/NeuralTrace.swift"
replace(trace, 'arguments.contains("-neural-table")', 'arguments.contains("-long-think-table")')
replace(trace, "try await opponent.chooseMove(in: position, seed: seed)",
        "try await TurnProbe.shared.run(opponent, in: position, seed: seed, counter: counter)")
trace.write_text(trace.read_text() + "\n" + (here / "LongTurn.swift").read_text())
engine = client / "Kado/Model/ComputerEngine.swift"
replace(engine, 'NeuralTrace.record("prewarm ready")', '''NeuralTrace.record("prewarm ready")
        await MainActor.run { TurnProbe.shared.ready = true }''')
replace(engine, "enum ComputerEngine {", """enum ComputerEngine {
  static func thinking(in position: Position, level: Level, seed: UInt64) -> ThinkingSequence {
    Opponent(level: level).thinking(in: position, seed: seed)
  }
""")
root = client / "Kado/KadoApp.swift"
replace(root, '.onChange(of: model.page, initial: true)', '''.overlay(alignment: .bottom) { if NeuralTrace.enabled { ProbeHUD() } }
      .onChange(of: model.page, initial: true)''')
game = client / "Kado/Model/GameModel.swift"
replace(game, '    menuPresented = presented', """    #if DEBUG
    if presented && NeuralTrace.enabled { TurnProbe.shared.menu() }
    #endif
    menuPresented = presented""")
test = client / "KadoUITests/PlayTests.swift"
test.write_text(test.read_text() + "\n" + (here / "ProbeTests.swift").read_text())
print(destination)
