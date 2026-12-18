import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


training = Path(__file__).resolve().parents[1]
revision = "a0458a3dd4b0dc5b4875f5e3ece29d846616bd24"


def archive(destination):
    files = ["train.py", "dataset.py", "network.py", "refine.py", "convert.py"]
    destination.mkdir(parents=True, exist_ok=True)
    for file in files:
        source = subprocess.check_output(["git", "show", revision + ":Training/" + file], cwd=training)
        path = destination / file
        if path.exists() and path.read_bytes() != source:
            raise ValueError(f"Different source in {path}")
        path.write_bytes(source)


def digest(path):
    checksum = hashlib.sha256()
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1024 * 1024), b""):
            checksum.update(block)
    return checksum.hexdigest()


def replay(command, directory, expected):
    verified = []
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as child:
        try:
            for line in child.stdout:
                print(line, flush=True, end="")
                if not line.startswith("{"):
                    continue
                result = json.loads(line)
                if "epoch" not in result:
                    continue
                archived = expected[len(verified)]
                mismatch = {key: [val, result.get(key)] for key, val in archived.items()
                            if key not in {"seconds", "elapsed"} and result.get(key) != val}
                if mismatch:
                    (directory / "mismatch.json").write_text(json.dumps(mismatch, indent=2) + "\n")
                    raise ValueError(f"Different archived validation at epoch {result['epoch']}")
                verified.append(result["epoch"])
        finally:
            if child.poll() is None:
                try:
                    child.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    child.terminate()
        if child.wait() or len(verified) != len(expected):
            raise RuntimeError("Incomplete training replay")
    return verified


def restore(root, phase):
    history = root / "historical"
    source = history / "archive/Training"
    archive(source)
    directory = history / phase
    first = phase == "first"
    record = "training" if first else "refinement"
    report = json.loads((training / f"Results/{record}.json").read_text())
    expected = report["dataset_sha256" if first else "sha256"]
    data, owners = directory / "positions.bin", directory / "owners.bin"
    for path in (data, owners):
        if digest(path) != expected[path.name]:
            raise ValueError(f"Different input in {path}")
    final = directory / "kado.pt"
    if final.exists():
        raise FileExistsError(final)
    with tempfile.TemporaryDirectory(dir=directory) as scratch:
        output = Path(scratch) / "kado.pt"
        receipt = reconstruct(history, source, phase, output, report)
        output.rename(final)
    (directory / "restoration.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps(receipt))


def reconstruct(history, source, phase, output, report):
    first = phase == "first"
    directory = history / phase
    data, owners = directory / "positions.bin", directory / "owners.bin"
    args = [sys.executable, "-u"]
    if first:
        args.extend([source / "train.py", data, output, "--owners", owners, "--width", "48", "--blocks", "4",
                     "--epochs", "10", "--batch", "512", "--lr", "0.003", "--seed", "271226"])
    else:
        args.extend([source / "refine.py", history / "first/kado.pt", data, owners, output])
    epochs = replay(args, directory, report["validation"])
    if first:
        sys.path.insert(0, str(training))
        import torch
        from engine import inference_model
        from recover import parameters
        torch.set_num_threads(2)
        net = inference_model(output, torch.device("cpu"))
        for name, weight, bias in parameters(training.parent / "Sources/KadoNeural", "Kado"):
            module = net.get_submodule(name)
            if not torch.equal(weight, module.weight) or not torch.equal(bias, module.bias):
                raise ValueError("Different fused weights at " + name)
        identity = report["weights_sha256"]
    else:
        asset = output.parent / "Refined.aimodel"
        subprocess.run([sys.executable, source / "convert.py", output, data, history / "neural.jsonl",
                        asset, output.parent / "Reference.json"], check=True)
        identity = digest(asset / "main.mlirb")
        if identity != report["sha256"]["Refined.aimodel/main.mlirb"]:
            raise ValueError("Different model program")
        asset.rename(directory / asset.name)
        (output.parent / "Reference.json").rename(directory / "Reference.json")
    return dict(revision=revision, phase=phase, validated_epochs=epochs, graph_sha256=identity)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("phase", choices=["first", "deep"])
    args = parser.parse_args()
    os.environ.update(OMP_NUM_THREADS="2", VECLIB_MAXIMUM_THREADS="2")
    restore(args.root.resolve(), args.phase)
