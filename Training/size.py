from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory


root = Path(__file__).resolve().parents[1]


def run(*args):
    return subprocess.check_output(args, cwd=root, text=True).strip()


def main():
    with TemporaryDirectory(prefix="kado-size-") as folder:
        work = Path(folder)
        sdk = run("xcrun", "--sdk", "iphoneos", "--show-sdk-path")
        target = "arm64-apple-ios27.0"
        run("swift", "build", "-c", "release", "--target", "KadoNeural", "--sdk", sdk,
            "--triple", target, "--scratch-path", work, "-j", "3")
        manifest = (work / "manifest.pif").read_text()
        package = re.search(r'"SWIFT_PACKAGE_NAME"\s*:\s*"([^"]+)"', manifest).group(1)
        products = work / "out/Products/Release-iphoneos"
        bundle = products / "Kado_KadoNeural.bundle"
        source = root / "Sources/KadoNeural/Kado.aimodel/main.mlirb"
        if (bundle / "Kado.aimodel/main.mlirb").read_bytes() != source.read_bytes():
            raise ValueError("The embedded model does not match the checked-in asset")
        flags = ["xcrun", "--sdk", "iphoneos", "swiftc", "-O", "-whole-module-optimization",
                 "-parse-as-library", "-swift-version", "6", "-strict-concurrency=complete",
                 "-sdk", sdk, "-target", target, "-module-name", "KadoProbe", "-package-name",
                 package, "-I", products, "-Xlinker", "-dead_strip", "-Xlinker", "-S"]
        files = [root / "Training/SizeProbe/Client.swift", products / "KadoAI.o",
                 products / "KadoRules.o"]
        baseline = work / "Reference"
        neural = work / "Neural"
        run(*flags, *files, "-o", baseline)
        run(*flags, "-D", "NETWORK", *files, products / "KadoNeural.o", "-o", neural)
        resources = sum(path.stat().st_size for path in bundle.rglob("*") if path.is_file())
        print("baseline", baseline.stat().st_size, "neural", neural.stat().st_size,
              "bundle", resources)
        print("estimated increase", neural.stat().st_size - baseline.stat().st_size + resources)


if __name__ == "__main__":
    main()
