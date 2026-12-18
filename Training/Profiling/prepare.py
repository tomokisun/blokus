import argparse
from pathlib import Path
import shutil
import subprocess

from instrument import instrument


tools = Path(__file__).resolve().parent
project = tools.parents[1]
baseline = "38ebda0601edb4fff5ee35b1d75334348a62dde7"


def build(output, revision, measured, stages=False):
    output.mkdir(parents=True)
    archive = subprocess.check_output(
        ["git", "archive", revision, "Package.swift", "Sources", "Tests", "Training/Export"], cwd=project
    )
    subprocess.run(["tar", "-xf", "-", "-C", output], input=archive, check=True)
    export = output / "Training/Export"
    shutil.copy(tools / "Driver.swift", export)
    shutil.copy(tools / "Decisions.swift", export)
    shutil.copy(tools / "TreeTape.swift", export)
    entry = export / "Export.swift"
    hook = '    if args == ["--help"] {'
    dispatch = """    if args.first == "tape" {
      try await TreeTape.run(Array(args.dropFirst()))
      return
    }
    if args.first == "decisions" {
      try await Decisions.run(Array(args.dropFirst()))
      return
    }
    if args.first == "pace" {
      try await Driver.run(Array(args.dropFirst()))
      return
    }
"""
    if stages:
        shutil.copy(tools / "Stages.swift", output / "Sources/KadoAI")
        dispatch += """    if args.count == 3, args[0] == "stages", let seed = UInt64(args[2]) {
      let bytes = try Data(contentsOf: URL(fileURLWithPath: args[1]))
      let records = try bytes.split(separator: 10).map {
        try JSONDecoder().decode(TrainingGame.self, from: $0).record
      }
      let stages = try Stages.run(records, seed: seed)
      try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(stages))
      return
    }
"""
    source = entry.read_text()
    if source.count(hook) != 1:
        raise ValueError("unsupported exporter")
    entry.write_text(source.replace(hook, dispatch + hook))
    flags = []
    if measured:
        instrument(output)
        flags = ["-Xswiftc", "-DX1_METERS"]
    subprocess.run(
        ["swift", "build", "--package-path", output, "-c", "release", "--product", "KadoTraining", "-j", "2", *flags],
        cwd=project,
        check=True,
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("stem", choices=["original", "optimized", "stages"])
    args = parser.parse_args()
    if args.stem == "stages":
        build(args.root.resolve() / args.stem, baseline, False, True)
        raise SystemExit(0)
    revision = baseline if args.stem == "original" else "HEAD"
    for measured in [False, True]:
        build(args.root.resolve() / (args.stem + ("-meter" if measured else "")), revision, measured)
