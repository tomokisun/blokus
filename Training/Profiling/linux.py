import argparse
import hashlib
import os
from pathlib import Path
import subprocess


packages = {
    "g/gcc-10/libgcc-10-dev_10.2.1-6_amd64.deb":
        "3b711374092b84e732c4e73cf33e02cff02e34a5f105eb6467de8d9038e4cd9d",
    "g/gcc-10/libgcc-s1_10.2.1-6_amd64.deb":
        "e478f2709d8474165bb664de42e16950c391f30eaa55bc9b3573281d83a29daf",
    "g/glibc/libc6_2.31-13+deb11u11_amd64.deb":
        "05f7264da867b37f4c5ce49266b558ea1e81e05a9464f623152fca70f3550282",
    "g/glibc/libc6-dev_2.31-13+deb11u11_amd64.deb":
        "e7f7b45d9c5cfcf37609f0b6efd3c645272c812144703af89dfd32218fcb0fd3",
    "l/linux/linux-libc-dev_5.10.223-1_amd64.deb":
        "e3be603bd12377bb90fcfb0f2048ca3a81c886e49d6f09945b82159d1c54f7b2",
}


def sysroot(folder):
    root = folder / "root"
    root.mkdir(parents=True)
    for name, sha in packages.items():
        path = folder / Path(name).name
        url = "https://deb.debian.org/debian/pool/main/" + name
        subprocess.run(["curl", "-fsSL", "--retry", "2", url, "-o", path], check=True)
        if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
            raise ValueError(f"Unexpected package digest for {name}")
        archive = subprocess.check_output(["ar", "p", path, "data.tar.xz"])
        subprocess.run(["tar", "-xf", "-", "-C", root], input=archive, check=True)
    for path in root.rglob("*"):
        if path.is_symlink():
            link = os.readlink(path)
            if link.startswith("/"):
                path.unlink()
                path.symlink_to(os.path.relpath(root / link[1:], path.parent))
    return root


def build(folder, manifest):
    target = "x86_64-unknown-linux-gnu"
    os.environ.update(RUSTUP_HOME=str(folder / "rustup"), CARGO_HOME=str(folder / "cargo"),
                      CARGO_TARGET_DIR=str(folder / "target"), RUSTUP_IO_THREADS="2", CARGO_BUILD_JOBS="1",
                      SYSROOT=str(sysroot(folder / "debian")))
    subprocess.run(["rustup", "toolchain", "install", "1.91.1", "--profile", "minimal",
                    "--no-self-update", "--target", target], check=True)
    rustc = subprocess.check_output(["rustup", "which", "--toolchain", "1.91.1", "rustc"], text=True).strip()
    system = Path(subprocess.check_output([rustc, "--print", "sysroot"], text=True).strip())
    linker = folder / "ld.lld"
    linker.symlink_to(system / "lib/rustlib/aarch64-apple-darwin/bin/rust-lld")
    driver = folder / "link-linux.sh"
    driver.write_text('#!/bin/sh\nexec /usr/bin/clang --target=x86_64-unknown-linux-gnu '
                      '--sysroot="$SYSROOT" --gcc-toolchain="$SYSROOT/usr" '
                      '-fuse-ld="$LINKER" -Wl,--threads=2 "$@"\n')
    driver.chmod(0o700)
    os.environ.update(RUSTC=rustc, LINKER=str(linker), CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=str(driver))
    subprocess.run(["rustup", "run", "1.91.1", "cargo", "build", "--release", "--locked",
                    "--target", target, "--manifest-path", manifest], check=True)
    output = folder / "target" / target / "release"
    library = output / "libkado_pipeline.so"
    subprocess.run(["file", output / "kado-engine", library], check=True)
    symbols = subprocess.check_output(["xcrun", "nm", "-g", library], text=True)
    if " T kado_run\n" not in symbols:
        raise ValueError("Missing inference entry point")
    print("Found kado_run")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--manifest", type=Path, default=Path(__file__).resolve().parents[1] / "Engine/Cargo.toml")
    args = parser.parse_args()
    build(args.folder.resolve(), args.manifest.resolve())
