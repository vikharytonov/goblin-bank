FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        lua5.1 \
        lua-check \
        findutils \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace
