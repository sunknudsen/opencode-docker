FROM debian:trixie-slim AS base

FROM base AS opencode

# Install adduser, curl, git, nano and sqlite3
RUN apt-get update && \
    apt-get install --yes adduser curl git nano sqlite3 && \
    apt-get clean && \
    rm --force --recursive /var/lib/apt/lists/*

# Create non-root user
RUN addgroup --gid 1001 --system  opencode && \
    adduser --home /home/opencode --uid 1001 --system opencode

# Copy defaults (copied to opencode-config volume on first run, see docker-entrypoint.sh)
RUN mkdir --mode=755 /usr/share/opencode-docker
COPY --chmod=644 assets/AGENTS.md /usr/share/opencode-docker/AGENTS.md
COPY --chmod=644 opencode.json /usr/share/opencode-docker/opencode.json

# Copy version (compared to repo version by utilities/run.sh to detect stale image)
COPY --chmod=644 VERSION /usr/share/opencode-docker/VERSION

# Copy entrypoint
COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/

USER opencode

# Install OpenCode
RUN curl --fail --location --proto '=https' --show-error --silent https://opencode.ai/v2/install | bash -s -- --no-modify-path

# Create config and data directories so named volumes inherit ownership
RUN mkdir --parents /home/opencode/.config/opencode /home/opencode/.local/share/opencode

# Set path
ENV PATH="/home/opencode/.opencode/bin:/home/opencode/.local/bin:${PATH}"

# Set workdir
WORKDIR /home/opencode

# Set entry point
ENTRYPOINT ["docker-entrypoint.sh"]

FROM opencode AS opencode-node

USER root

# Install Node.js
ARG node_version=22.23.2
RUN dpkg_architecture=$(dpkg --print-architecture) && \
    case "${dpkg_architecture}" in \
      amd64) node_architecture="x64" ;; \
      arm64) node_architecture="arm64" ;; \
      *) echo "Error: unsupported architecture: ${dpkg_architecture}" && exit 1 ;; \
    esac && \
    cd /tmp && \
    curl --fail --location --proto '=https' --show-error --silent --remote-name "https://nodejs.org/dist/v${node_version}/node-v${node_version}-linux-${node_architecture}.tar.gz" && \
    curl --fail --location --proto '=https' --show-error --silent --remote-name "https://nodejs.org/dist/v${node_version}/SHASUMS256.txt" && \
    grep " node-v${node_version}-linux-${node_architecture}.tar.gz$" SHASUMS256.txt | sha256sum --check && \
    tar --directory /usr/local --extract --file "node-v${node_version}-linux-${node_architecture}.tar.gz" --no-same-owner --strip-components 1 && \
    rm --force "node-v${node_version}-linux-${node_architecture}.tar.gz" SHASUMS256.txt /usr/local/CHANGELOG.md /usr/local/README.md

USER opencode

# Set npm prefix so npm install --global works as non-root user
ENV NPM_CONFIG_PREFIX=/home/opencode/.local

# Ignore lifecycle scripts (preinstall, postinstall, prepare, etc…) so npm install behaves like npm install --ignore-scripts
ENV NPM_CONFIG_IGNORE_SCRIPTS=true

# Default to opencode stage (use --target opencode-node to include Node.js)
FROM opencode