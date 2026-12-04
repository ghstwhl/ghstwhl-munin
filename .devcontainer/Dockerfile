FROM mcr.microsoft.com/devcontainers/base:ubuntu26.04

ARG DEBIAN_FRONTEND=noninteractive

# Ruby and the native build dependencies for hiera-eyaml-gpg (gpgme).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        curl \
        gpg \
        gnupg \
        libgpgme-dev \
        pkg-config \
        ruby-dev \
        ruby-full \
    && gem install --no-document hiera-eyaml hiera-eyaml-gpg gpgme \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*
