import argparse
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory


root = Path(__file__).resolve().parents[1]


def run(*args):
    return subprocess.check_output(args, cwd=root, text=True).strip()


def original_sources(revision, work):
    archive = work / "sources.tar"
    directory = work / "original"
    directory.mkdir()
    run("git", "archive", "--format=tar", "-o", archive, revision, "Package.swift", "Sources", "Tests")
    run("tar", "-xf", archive, "-C", directory)
    return directory


def link(project, work, sdk, include_model):
    scratch = work / ("model" if include_model else "baseline")
    target = "arm64-apple-ios27.0"
    module = "KadoNeural" if include_model else "KadoAI"
    run("swift", "build", "--package-path", project, "-c", "release", "--target", module,
        "--sdk", sdk, "--triple", target, "--scratch-path", scratch, "-j", "2")
    manifest = (scratch / "manifest.pif").read_text()
    package = re.search(r'"SWIFT_PACKAGE_NAME"\s*:\s*"([^"]+)"', manifest).group(1)
    products = scratch / "out/Products/Release-iphoneos"
    binary = scratch / "Client"
    flags = ["xcrun", "--sdk", "iphoneos", "swiftc", "-O", "-whole-module-optimization",
             "-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete",
             "-sdk", sdk, "-target", target, "-module-name", "KadoProbe", "-package-name",
             package, "-I", products, "-Xlinker", "-dead_strip", "-Xlinker", "-S"]
    files = [root / "Training/SizeProbe/Client.swift", products / "KadoAI.o",
             products / "KadoRules.o"]
    resources = 0
    if include_model:
        flags.extend(["-D", "NETWORK"])
        files.append(products / "KadoNeural.o")
        bundle = products / "Kado_KadoNeural.bundle"
        assets = list((root / "Sources/KadoNeural").glob("*.aimodel"))
        if not assets:
            raise ValueError("No model assets")
        for asset in sorted(assets):
            for file in asset.rglob("*"):
                if file.is_file() and (bundle / file.relative_to(asset.parent)).read_bytes() != file.read_bytes():
                    raise ValueError(f"Model bundle mismatch for {asset.name}/{file.name}")
            print(asset.name, sum(f.stat().st_size for f in asset.rglob("*") if f.is_file()))
        resources = sum(path.stat().st_size for path in bundle.rglob("*") if path.is_file())
    run(*flags, *files, "-o", binary)
    print(module, "binary", binary.stat().st_size, "bundle", resources)
    return binary.stat().st_size + resources


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="kado-size-") as folder:
        work = Path(folder)
        sdk = run("xcrun", "--sdk", "iphoneos", "--show-sdk-path")
        before = original_sources(args.baseline, work) if args.baseline else root
        baseline = link(before, work, sdk, False)
        neural = link(root, work, sdk, True)
        print("estimated increase", neural - baseline)


if __name__ == "__main__":
    main()
