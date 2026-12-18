FROM rust:1.91.1-bullseye@sha256:ed6afcf912afc6aeddf0d1ff0dc6894c9b1c8f865964ef3f533e3ea77a64ffea AS engine
WORKDIR /build
COPY Training/Engine/ ./
RUN cargo build --release --locked --jobs 4
RUN cargo test --release --locked --jobs 4 -- --test-threads=4

FROM pytorch/pytorch:2.8.0-cuda12.8-cudnn9-runtime@sha256:417bd75df6365104c283ea4c1651fb3530d9eb5a4c2fafa51943cff2a94e6385
WORKDIR /opt/kado/Training
ENV PYTHONDONTWRITEBYTECODE=1 OMP_NUM_THREADS=2 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=2
RUN python -m pip install --no-cache-dir --only-binary=:all: numpy==2.2.6
COPY Training/ ./
COPY --from=engine /build/target/release/kado-engine /build/target/release/libkado_pipeline.so Engine/target/release/
RUN python -c "import ctypes, torch, numpy; assert torch.__version__.split('+')[0] == '2.8.0'; assert torch.version.cuda == '12.8'; ctypes.CDLL('Engine/target/release/libkado_pipeline.so')"
ENTRYPOINT ["python", "-u", "RunPod/job.py", "--pod"]
CMD []
