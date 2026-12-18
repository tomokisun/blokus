import argparse
import json
from pathlib import Path


def collect(destination):
    source = Path(__file__).resolve().parents[2] / "Tests/KadoNeuralTests"
    index = 0
    with destination.open("x") as output:
        for name in ["Reference", "Refined"]:
            for entry in json.loads((source / (name + ".json")).read_text()):
                payload = {"index": index, "record": entry["record"]}
                output.write(json.dumps(payload, separators=(",", ":")) + "\n")
                index += 1


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("destination", type=Path)
    collect(cli.parse_args().destination)
