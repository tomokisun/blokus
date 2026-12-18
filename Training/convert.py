import argparse
import base64
import json
from pathlib import Path

from coreai_torch import TorchConverter, get_decomp_table
import numpy as np
import torch
from torch import nn
from torch.nn.utils.fusion import fuse_conv_bn_eval

from dataset import context_size, partition, planes, records, unpack
from network import load_model


def converted_network(model):
    for layer in list(model.modules()):
        if isinstance(layer, nn.Sequential) and isinstance(layer[0], nn.Conv2d):
            if isinstance(layer[1], nn.BatchNorm2d):
                layer[0] = fuse_conv_bn_eval(layer[0], layer[1])
                layer[1] = nn.Identity()
    return model


def save_asset(model, path):
    converter = TorchConverter(mode=TorchConverter.Mode.RELEASE)
    for size, name in [(1, "main"), (4, "batch")]:
        example = (torch.zeros(size, planes, 20, 20), torch.zeros(size, context_size))
        exported = torch.export.export(model, args=example)
        lowered = exported.run_decompositions(get_decomp_table())
        converter.add_exported_program(
            lowered, input_names=["board", "context"], output_names=["prediction"],
            entrypoint_name=name,
        )
    program = converter.to_coreai()
    program.save_asset(path)


@torch.no_grad()
def reference(model, fused, data, games, output):
    rows = records(data)
    test = partition(rows["game"])["test"]
    cases = []
    by_game = np.unique(rows["game"][test])
    selected = set(int(g) for g in by_game[:4])
    with games.open() as source:
        for line in source:
            game = json.loads(line)
            if game["index"] not in selected:
                continue
            samples = rows[rows["game"] == game["index"]]
            plies = [1, 18, 35, len(samples) - 4]
            positions = samples[plies]
            inputs = unpack(positions["cells"]), torch.from_numpy(positions["context"].copy())
            expected = model(*inputs)
            torch.testing.assert_close(fused(*inputs), expected, atol=1e-4, rtol=1e-4)
            outputs = [base64.b64encode(row.numpy().astype("<f4").tobytes()).decode("ascii")
                       for row in expected]
            cases.append({"index": game["index"], "record": game["record"], "plies": plies,
                          "outputs": outputs})
            if len(cases) == len(selected):
                break
    if len(cases) != 4:
        raise ValueError("Four independent held-out games are required")
    output.write_text(json.dumps(cases, separators=(",", ":")) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("weights", type=Path)
    parser.add_argument("data", type=Path)
    parser.add_argument("games", type=Path)
    parser.add_argument("asset", type=Path)
    parser.add_argument("reference", type=Path)
    args = parser.parse_args()
    torch.set_num_threads(2)
    model = load_model(args.weights)
    if model.owners is None:
        raise ValueError("The Swift asset requires training with --owners")
    fused = converted_network(load_model(args.weights))
    reference(model, fused, args.data, args.games, args.reference)
    save_asset(fused, args.asset)
    print("asset bytes", sum(f.stat().st_size for f in args.asset.rglob("*") if f.is_file()))


if __name__ == "__main__":
    main()
