import argparse
import base64
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile

import numpy as np
import torch
from torch import nn

from dataset import records, unpack
from network import KadoNet, load_model


def layers():
    yield from ["stem.0", "inventory.0", "broadcast"]
    for i in range(4):
        yield f"tower.{i}.first.0"
        yield f"tower.{i}.second.0"
    yield from ["spatial.0.0", "spatial.2", "owners.0.0", "owners.2", "summary.0", "pieces", "values"]


def parameters(source, name):
    binary = (source / f"{name}.aimodel/main.mlirb").read_bytes()
    digest = hashlib.sha256(binary).hexdigest()
    layout = (source / "SimulatorParameters.swift").read_text()
    registry = (source / "KadoNetwork.swift").read_text()
    if name == "Kado":
        expected = re.search(r'static let digest = "(\w+)"', layout)[1]
    else:
        expected = re.search(r'case .refined: "([0-9a-f]{64})"', registry)[1]
    if digest != expected:
        raise ValueError(f"Unknown layout for {name}")
    pattern = r"Layer\(weights: (\d+), bias: (\d+), shape: \[([\d, ]+)\]\)"

    def tensor(offset, shape):
        values = np.frombuffer(binary, dtype="<f4", count=math.prod(shape), offset=int(offset))
        return torch.from_numpy(values.copy().reshape(shape))

    for layer, (weights, bias, shape) in zip(layers(), re.findall(pattern, layout), strict=True):
        dimensions = tuple(map(int, shape.split(",")))
        yield layer, tensor(weights, dimensions), tensor(bias, dimensions[:1])


@torch.no_grad()
def restore(source, name, destination):
    architecture = dict(width=48, blocks=4, ownership=True)
    model = KadoNet(**architecture).eval()
    for path, weight, bias in parameters(source, name):
        layer = model.get_submodule(path)
        if weight.shape != layer.weight.shape:
            raise ValueError(f"Wrong shape for {path}")
        layer.weight.copy_(weight)
        if layer.bias is not None:
            layer.bias.copy_(bias)
        else:
            norm = model.get_submodule(path.rsplit(".", 1)[0] + ".1")
            if not isinstance(norm, nn.BatchNorm2d):
                raise ValueError(f"Missing normalization for {path}")
            norm.running_mean.zero_()
            norm.running_var.fill_(1 - norm.eps)
            norm.weight.fill_(1)
            norm.bias.copy_(bias)
    with destination.open("xb") as file:
        torch.save(dict(architecture=architecture, weights=model.state_dict(), fused_source=name), file)


@torch.inference_mode()
def verify(engine, model_path, reference, work, level):
    cases = json.loads(reference.read_text())
    directory = work / str(level)
    directory.mkdir()
    game_file = directory / "fixtures.json"
    game_file.write_text(json.dumps([case["record"] for case in cases]))
    subprocess.run([engine, "fixtures", game_file, directory], check=True)
    rows = records(directory / "positions.bin")
    samples = []
    outputs = []
    for index, case in enumerate(cases):
        game = rows[rows["game"] == index]
        if len(game) != len(case["record"]["moves"]):
            raise ValueError("Incomplete fixture")
        samples.append(game[case["plies"]])
        outputs.extend(np.frombuffer(base64.b64decode(data), dtype="<f4") for data in case["outputs"])
    samples = np.concatenate(samples)
    model = load_model(model_path)
    board, context = unpack(samples["cells"]), torch.from_numpy(samples["context"].copy())
    reference = torch.from_numpy(np.stack(outputs))
    for device in ["cpu"] + (["mps"] if torch.backends.mps.is_available() else []):
        result = model.to(device)(board.to(device), context.to(device)).cpu()
        error = (result - reference).abs()
        print(json.dumps(dict(level=level, device=device, positions=len(samples), scalars=result.numel(),
                              max_abs=error.max().item(), mean_abs=error.mean().item())))
        torch.testing.assert_close(result, reference, atol=1e-4, rtol=1e-4)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("destination", type=Path)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(2)
    with tempfile.TemporaryDirectory(dir=args.destination) as work:
        for level, name, ref in [(27, "Kado", "Reference"), (28, "KadoTree", "Refined")]:
            checkpoint = args.destination / f"level{level}.pt"
            restore(args.project / "Sources/KadoNeural", name, checkpoint)
            verify(args.engine.resolve(), checkpoint, args.project / f"Tests/KadoNeuralTests/{ref}.json",
                   Path(work), level)
