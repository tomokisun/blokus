import argparse
import hashlib
from pathlib import Path

from convert import converted_network
from network import load_model


def generate(checkpoint, asset):
    model = converted_network(load_model(checkpoint))
    tensors = model.state_dict()
    binary = (asset / "main.mlirb").read_bytes()
    digest = hashlib.sha256(binary).hexdigest()

    def offset(tensor):
        data = tensor.detach().numpy().astype("<f4").tobytes()
        if binary.count(data) != 1:
            raise ValueError("Expected one exact copy of the fused parameter in the asset")
        return binary.index(data)

    def layer(name):
        weight = tensors.pop(f"{name}.weight")
        bias = tensors.pop(f"{name}.bias")
        assert weight.shape[0] == bias.numel()
        return f"Layer(weights: {offset(weight)}, bias: {offset(bias)}, shape: {list(weight.shape)})"

    lines = [
        "#if targetEnvironment(simulator) || os(macOS)",
        "  enum SimulatorParameters {",
        "    struct Layer {",
        "      let weights: Int",
        "      let bias: Int",
        "      let shape: [Int]",
        "    }",
        "",
        f'    static let digest = "{digest}"',
        f'    static let stem = {layer("stem.0")}',
        f'    static let inventory = {layer("inventory.0")}',
        f'    static let broadcast = {layer("broadcast")}',
        "    static let tower = [",
    ]
    for index in range(len(model.tower)):
        lines.extend([
            "      (",
            f'        {layer(f"tower.{index}.first.0")},',
            f'        {layer(f"tower.{index}.second.0")}',
            "      ),",
        ])
    lines.append("    ]")
    for key, name in [
        ("spatial", "spatial.0.0"), ("maps", "spatial.2"),
        ("ownership", "owners.0.0"), ("owners", "owners.2"),
        ("summary", "summary.0"), ("pieces", "pieces"), ("values", "values"),
    ]:
        lines.append(f'    static let {key} = {layer(name)}')
    if tensors:
        raise ValueError(f"Unused layers: {list(tensors)}")
    return "\n".join(lines + ["  }", "#endif", ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("asset", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.write_text(generate(args.checkpoint, args.asset))
