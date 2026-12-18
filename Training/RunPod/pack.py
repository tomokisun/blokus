import argparse
import hashlib
import json
from pathlib import Path
import shutil
import stat
import sys
import tempfile


training = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(training))


def regular(base, relative):
    parts = Path(relative)
    if parts.is_absolute() or ".." in parts.parts or not parts.parts:
        raise ValueError("Use a relative input path")
    path = base
    for part in parts.parts:
        path = path / part
        if path.is_symlink():
            raise ValueError("Symlinks are not allowed")
    if path.resolve(strict=True) != path:
        raise ValueError("Symlinks are not allowed")
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError("Expected a regular unlinked file")
    return path


def filtered_model(checkpoint, destination):
    import torch
    from engine import inference_model
    from network import load_model
    from recover import parameters

    torch.set_num_threads(2)
    model = load_model(checkpoint)
    fused = inference_model(checkpoint, torch.device("cpu"))
    for name, weight, bias in parameters(training.parent / "Sources/KadoNeural", "KadoTree"):
        module = fused.get_submodule(name)
        if not torch.equal(module.weight, weight) or not torch.equal(module.bias, bias):
            raise ValueError("Expected the level 28 network")
    content = torch.load(checkpoint, weights_only=True, map_location="cpu")
    architecture = dict(width=48, blocks=4, ownership=True)
    if content["architecture"] != architecture:
        raise ValueError("Incompatible base architecture")
    weights = {key: value.detach().cpu().contiguous().clone() for key, value in model.state_dict().items()}
    fixed = bool(content.get("fixed_statistics") or content.get("fused_source"))
    destination.parent.mkdir()
    with destination.open("xb") as output:
        torch.save(dict(architecture=architecture, weights=weights, fixed_statistics=fixed), output)


def inputs():
    manifest = regular(training, "RunPod/upload.txt")
    for name in manifest.read_text().splitlines():
        path = Path(name)
        if any(part.startswith(".") for part in path.parts) or "runs" in path.parts:
            raise ValueError("Unexpected hidden or generated path")
        allowed = (
            (len(path.parts) == 1 and path.suffix == ".py")
            or (path.parts[0] == "Engine" and (path.suffix == ".rs" or path.name in {"Cargo.toml", "Cargo.lock"}))
            or name in {"RunPod/Dockerfile", "RunPod/iteration.py", "RunPod/job.py",
                        "RunPod/plan.json", "RunPod/smoke.json"}
        )
        if not allowed:
            raise ValueError(f"Unexpected input {name}")
        yield name, regular(training, name)


def package(checkpoint_name):
    if training.name != "Training":
        raise ValueError("Run from the Training tree")
    path = {"original": "runs/trees/kado.pt", "restored": "runs/x1/checkpoints/level28.pt"}[checkpoint_name]
    checkpoint = regular(training, path)
    output = training / "runs"
    if output.resolve(strict=True) != output:
        raise ValueError("Symlinked runs directory")
    folder = Path(tempfile.mkdtemp(prefix="context-", dir=output))
    context = folder / "Training"
    for name, source in inputs():
        dest = context / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        with source.open("rb") as file, dest.open("xb") as copy:
            shutil.copyfileobj(file, copy)
    filtered_model(checkpoint, context / "input/level28.pt")
    hashes = {str(item.relative_to(folder)): hashlib.sha256(item.read_bytes()).hexdigest()
              for item in sorted(context.rglob("*")) if item.is_file()}
    folder.with_suffix(".sha256.json").write_text(json.dumps(hashes, indent=2) + "\n")
    print(folder)


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--checkpoint", choices=["original", "restored"], default="original")
    package(cli.parse_args().checkpoint)
