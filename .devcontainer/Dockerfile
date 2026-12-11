# The workshop dev container image. CI builds it from image/.devcontainer.json, which
# adds .NET 11, Docker in Docker, the GitHub CLI, the Azure CLI and Copilot CLI as dev
# container features, and publishes it. See workshop/preflight/README.md.

# eShop's container images, saved as archives. A Docker build cannot run the Docker
# daemon that the container runs later, so skopeo copies each image from its registry
# into an archive without one. load-eshop-images.sh loads the archives into that daemon
# when the container is created. Each archive is named after its image, with / and :
# replaced by _, and holds the image for the architecture the image is built for.
FROM quay.io/skopeo/stable:v1.20.0 AS eshop-images
COPY eshop-images.txt /eshop-images.txt
RUN mkdir /images \
    && grep -v -E '^(#|$)' /eshop-images.txt | while read -r image; do \
         skopeo copy --quiet "docker://$image" \
           "docker-archive:/images/$(printf '%s' "$image" | tr '/:' '__').tar:$image" || exit 1; \
       done

FROM mcr.microsoft.com/devcontainers/base:3-ubuntu24.04

ENV ESHOP_USE_HTTP_ENDPOINTS=1 \
    PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright \
    PIPX_HOME=/opt/pipx \
    PIPX_BIN_DIR=/usr/local/bin

# pipx installs diff-cover. zstd unpacks the CodeQL bundle.
RUN apt-get update \
    && apt-get install -y --no-install-recommends pipx zstd xz-utils \
    && rm -rf /var/lib/apt/lists/*

# diff-cover, which the diff-coverage check in the Review lab runs.
ARG DIFF_COVER_VERSION=12.0.0
RUN pipx install "diff-cover==${DIFF_COVER_VERSION}" && diff-cover --version

# The CodeQL CLI with its query packs, which the security scan in the Review lab runs.
# On x64 it is the bundle with C# only. CodeQL publishes no such bundle for arm64, so
# arm64 gets the bundle with every language.
ARG CODEQL_VERSION=2.27.6
RUN case "$(dpkg --print-architecture)" in \
      amd64) bundle=codeql-bundle-csharp-linux64.tar.zst ;; \
      arm64) bundle=codeql-bundle-linux-arm64.tar.zst ;; \
      *) echo "no CodeQL bundle for $(dpkg --print-architecture)"; exit 1 ;; \
    esac \
    && curl -fsSL "https://github.com/github/codeql-action/releases/download/codeql-bundle-v${CODEQL_VERSION}/${bundle}" \
       | tar --zstd -x -C /opt \
    && ln -s /opt/codeql/codeql /usr/local/bin/codeql \
    && codeql resolve qlpacks | grep -q '^codeql/csharp-queries '

# Node.js, which the local MCP servers that workshop setup configures run on.
ARG NODE_VERSION=24.24.0
RUN case "$(dpkg --print-architecture)" in amd64) arch=x64 ;; arm64) arch=arm64 ;; esac \
    && curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${arch}.tar.xz" \
       | tar -xJ -C /usr/local --strip-components=1 --no-same-owner \
         --exclude='*/CHANGELOG.md' --exclude='*/README.md' --exclude='*/LICENSE' --exclude='*/doc' \
    && node --version

# The local MCP servers, at fixed versions: Playwright MCP, Azure MCP and the Azure
# DevOps MCP server. Workshop setup starts them by these commands: playwright-mcp,
# azmcp and mcp-server-azuredevops. Then Chromium, installed by the Playwright that
# Playwright MCP depends on, so that the two match, with the libraries it needs.
ARG PLAYWRIGHT_MCP_VERSION=0.0.87
ARG AZURE_MCP_VERSION=3.0.3
ARG AZURE_DEVOPS_MCP_VERSION=2.11.1
RUN npm install --global --no-fund --no-audit \
      "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}" \
      "@azure/mcp@${AZURE_MCP_VERSION}" \
      "@azure-devops/mcp@${AZURE_DEVOPS_MCP_VERSION}" \
    && node "$(npm root --global)/@playwright/mcp/node_modules/playwright/cli.js" install --with-deps chromium \
    && chmod -R a+rX "$PLAYWRIGHT_BROWSERS_PATH" \
    && rm -rf /var/lib/apt/lists/* \
    && npm cache clean --force

COPY --from=eshop-images /images /opt/eshop-images

# Copilot CLI keeps its sign-in in ~/.copilot. devcontainer.json mounts a volume there
# so that the sign-in survives a rebuild. The folder exists in the image so that the
# new volume belongs to vscode and not to root.
RUN mkdir -p /home/vscode/.copilot && chown vscode:vscode /home/vscode/.copilot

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

# PowerShell 7, which runs the PowerShell version of each workshop script. 7.6 is the
# long-term support release. libicu is the Unicode library it needs.
ARG POWERSHELL_VERSION=7.6.11
RUN case "$(dpkg --print-architecture)" in amd64) arch=x64 ;; arm64) arch=arm64 ;; esac \
    && apt-get update \
    && apt-get install -y --no-install-recommends libicu74 \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /opt/microsoft/powershell/7 \
    && curl -fsSL "https://github.com/PowerShell/PowerShell/releases/download/v${POWERSHELL_VERSION}/powershell-${POWERSHELL_VERSION}-linux-${arch}.tar.gz" \
       | tar -xz -C /opt/microsoft/powershell/7 \
    && chmod +x /opt/microsoft/powershell/7/pwsh \
    && ln -s /opt/microsoft/powershell/7/pwsh /usr/local/bin/pwsh \
    && pwsh -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
