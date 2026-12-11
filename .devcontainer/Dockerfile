FROM mcr.microsoft.com/devcontainers/base:3-ubuntu24.04

# The Aspire CLI, at the version eShop pins in aspire.config.json. The Aspire dev
# container feature has no version option and installs the newest release.
# The CLI keeps its state and writes its files in the folder above its bin folder,
# so it is installed in the home folder of the user who runs it. Copied to
# /usr/local/bin it stops with "Access to the path '/usr/local/cli' is denied".
ARG ASPIRE_VERSION=17.0.0
USER vscode
RUN curl -fsSL https://aspire.dev/install.sh \
    | bash -s -- --version "${ASPIRE_VERSION}" --install-path /home/vscode/.aspire/bin --skip-path \
    && /home/vscode/.aspire/bin/aspire --version
USER root
ENV PATH="/home/vscode/.aspire/bin:${PATH}"

# Pandoc renders the instructor's slide deck in workshop/slides/ to reveal.js HTML.
# Ubuntu 24.04 ships pandoc 3.1.3.
RUN apt-get update \
    && apt-get install -y --no-install-recommends pandoc \
    && rm -rf /var/lib/apt/lists/* \
    && pandoc --version
