# The workshop dev container image. CI builds it from image/.devcontainer.json, which
# adds the GitHub CLI, the Azure CLI and Copilot CLI as dev container features, and
# publishes it. See workshop/preflight/README.md.

FROM mcr.microsoft.com/devcontainers/base:3-ubuntu24.04

ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright \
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
# The bundle includes the JavaScript queries. A scan of app/ uses --build-mode=none.
ARG CODEQL_VERSION=2.27.6
RUN case "$(dpkg --print-architecture)" in \
      amd64) bundle=codeql-bundle-linux64.tar.zst ;; \
      arm64) bundle=codeql-bundle-linux-arm64.tar.zst ;; \
      *) echo "no CodeQL bundle for $(dpkg --print-architecture)"; exit 1 ;; \
    esac \
    && curl -fsSL "https://github.com/github/codeql-action/releases/download/codeql-bundle-v${CODEQL_VERSION}/${bundle}" \
       | tar --zstd -x -C /opt \
    && ln -s /opt/codeql/codeql /usr/local/bin/codeql \
    && codeql resolve qlpacks | grep -q '^codeql/javascript-queries '

# Node.js, which serves the shop, runs its logic tests, and runs the local MCP servers.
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

# Copilot CLI keeps its sign-in in ~/.copilot. devcontainer.json mounts a volume there
# so that the sign-in survives a rebuild. The folder exists in the image so that the
# new volume belongs to vscode and not to root.
RUN mkdir -p /home/vscode/.copilot && chown vscode:vscode /home/vscode/.copilot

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
