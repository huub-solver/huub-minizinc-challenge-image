# Build in an isolated stage called builder.
FROM minizinc/mznc2026:latest AS builder

# Install basic tools.
RUN apt-get update -y && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y build-essential curl git

# Install Rust compiler toolchain (busting cache for stable version).
ADD https://static.rust-lang.org/dist/channel-rust-stable.toml /tmp/rust-stable.toml
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | bash -s -- -y
ENV PATH="/root/.cargo/bin:${PATH}"

# Clone the git repository (busting cache for latest commit on branch).
WORKDIR /src
ARG repo=huub-solver/huub
ARG branch=tmp/mznc-2026
ADD https://api.github.com/repos/${repo}/git/refs/heads/${branch} /tmp/huub-ref.json
RUN git clone --branch ${branch} --single-branch https://github.com/${repo}.git .

# Build Huub, tuned for the challenge CPU. `cpu` defaults to `cascadelake`, the
# exact microarchitecture of the challenge's Xeon Platinum 8260. Override it for
# a locally runnable image, e.g. `--build-arg cpu=x86-64-v2` (the cascadelake
# AVX-512 binary SIGILLs under emulated linux/amd64 and can't be smoke-tested).
ARG cpu=cascadelake
RUN RUSTFLAGS="-C target-cpu=${cpu}" \
    CFLAGS="-march=${cpu} -O3" CXXFLAGS="-march=${cpu} -O3" \
  cargo build --release --target x86_64-unknown-linux-gnu

RUN cargo xtask mzn-config --output-path share/minizinc/solvers/huub.msc

# Create our final image using this base.
FROM minizinc/mznc2026:latest

# Copy the Huub installation to /huub in the final image.
COPY --from=builder /src/target/x86_64-unknown-linux-gnu/release/huub /huub/bin/huub
COPY --from=builder /src/share /huub/share

# Add Huub to the MiniZinc search path and set it as the default solver.
RUN echo '{"mzn_solver_path": ["/huub/share/minizinc/solvers"],' > $HOME/.minizinc/Preferences.json && \
  echo '"tagDefaults": [["", "solutions.huub"]]}'           >> $HOME/.minizinc/Preferences.json
