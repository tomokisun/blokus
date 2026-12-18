import argparse
import asyncio
import hashlib
import json
from pathlib import Path

from coreai.authoring.asset import AIModelAsset
from coreai.runtime import NDArray
import numpy as np
import torch

from dataset import Samples, partition, policy_size, records, unpack
from network import load_model
from train import evaluate


async def parity(model, path, samples):
    selected = np.linspace(0, len(samples) - 1, num=512, dtype=np.int64)
    rows = samples[selected]
    boards = unpack(rows["cells"])
    context = torch.from_numpy(rows["context"].copy())
    asset = AIModelAsset.load(path)
    results = {}
    async with asset.executable() as compiled:
        for name, count, size in [("main", 32, 1), ("batch", 512, 4)]:
            function = compiled.load_function(name)
            differences = []
            for start in range(0, count, size):
                board = boards[start:start + size]
                features = context[start:start + size]
                inputs = {"board": NDArray(board), "context": NDArray(features)}
                outputs = await function(inputs)
                with torch.no_grad():
                    expected = model(board, features).numpy()
                actual = outputs["prediction"].numpy()
                np.testing.assert_allclose(expected, actual, rtol=1e-5, atol=1e-4)
                differences.append(np.abs(expected - actual))
            delta = np.concatenate(differences)
            results[name] = {
                "positions": count, "scalars": delta.size, "max_abs": float(delta.max()),
                "mean_abs": float(delta.mean()), "policy_max": float(delta[:, :policy_size].max()),
                "value_max": float(delta[:, policy_size:policy_size + 4].max()),
                "ownership_max": float(delta[:, policy_size + 4:].max(initial=0)),
            }
    return results


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("weights", type=Path)
    parser.add_argument("data", type=Path)
    parser.add_argument("asset", type=Path)
    parser.add_argument("--expert", type=int, choices=[26, 102])
    args = parser.parse_args()
    torch.set_num_threads(2)
    data = records(args.data)
    selected = data[partition(data["game"])["test"]]
    model = load_model(args.weights)
    print("parameters", sum(p.numel() for p in model.parameters()))
    print("model_sha256", hashlib.sha256((args.asset / "main.mlirb").read_bytes()).hexdigest())
    measured = asyncio.run(parity(model, args.asset, selected))
    print("parity", json.dumps(measured))
    if args.expert is None:
        samples = Samples(data, torch.device("mps"), testing=True)
        metrics = evaluate(model.to(samples.device), samples, "test", 512)
    else:
        from refine import NeuralGames, evaluate as evaluate_refinement

        samples = NeuralGames(data, args.expert, testing=True)
        metrics = evaluate_refinement(model.to(samples.device), samples, "test", 512)
    print("held_out", json.dumps(metrics))


if __name__ == "__main__":
    main()
