# Preflight

Preflight says whether a dev container is fit for the labs. Run it before the workshop, fix what it reports, and run it again at the start of the day. It runs deterministic checks, prints one line per check and exits 0 when none fails. It needs no model and never calls Copilot.

Preflight has a Bash version, `preflight.sh`, and a PowerShell 7 version, `preflight.ps1`. They print the same lines and exit with the same codes, and the dev container has both shells. Every command below shows the Bash version first and the PowerShell version second: run whichever you work in.

## Before the workshop

Do these at home, a day or more before the workshop. Step 2 downloads an image of several gigabytes.

1. Install a container runtime, such as Docker Desktop, and an editor that opens dev containers, such as VS Code with the Dev Containers extension. Nothing else goes on the host.
2. Open the repository in the dev container. The editor pulls the published image, `ghcr.io/joranbergfeld/software-factory-workshop/devcontainer:latest`, and builds nothing. Creating the container loads eShop's container images into the container's own Docker daemon: see [the images](#the-eshop-images).
3. Sign in to Copilot CLI once: run `copilot login` in a terminal in the container. The sign-in is kept on a volume and survives a rebuild of the container: see [the image](#the-image).
4. Run workshop setup, which writes `workshop/config.yml` and runs preflight last. Choose the optional lanes you want: [workshop/setup/README.md](../setup/README.md) describes them. For the `azure` lane, sign in with `az login --use-device-code` first.
5. Fix every `FAIL` line, with [Read a failure](#read-a-failure), until preflight exits 0. The first run takes minutes, because it builds eShop.

## At the start of the workshop

The workshop gives preflight the first ten minutes. In a terminal in the container, run it again:

```bash
bash workshop/preflight/preflight.sh
```

```powershell
pwsh workshop/preflight/preflight.ps1
```

It confirms that eShop starts and serves the web app, that the tracker you chose answers, and that each optional lane you switched on still passes its check, such as an Azure sign-in that has not expired. It runs faster than the first run at home, because eShop is already built.

## If preflight fails on the day

A participant whose preflight still fails on the day moves to Codespaces and does not debug the container. Codespaces opens the same `.devcontainer/devcontainer.json`, with the same image:

1. On the repository's page on GitHub, choose Code, then Codespaces, then Create codespace on main.
2. When the codespace opens, run `copilot login`, run workshop setup with the same answers, and run preflight.

The definition asks for 8 CPUs, so Codespaces picks an 8-core machine. An 8-core machine uses the free monthly allowance four times as fast as a 2-core one: the 120 core hours of a personal account last 15 hours on it. A prebuild, when the repository has one, makes the codespace start without loading the eShop images again: see [Codespaces prebuild](#codespaces-prebuild).

## Run it

In a terminal inside the dev container, from any folder of the repository:

```bash
bash workshop/preflight/preflight.sh
```

```powershell
pwsh workshop/preflight/preflight.ps1
```

It prints one line per check and exits 0 when no check fails. A container that is fit for the labs prints this:

```
PASS dotnet: .NET SDK 11.0.101
PASS aspire: Aspire CLI 17.0.0+2d325b13709752ba6d9a943635c5e2940a2530c0
PASS docker: the Docker daemon answers
PASS eshop-images: all 5 eShop images are in the container's Docker daemon
PASS web-app: the web app answered 200 at http://localhost:5045/
SKIP tracker: the Markdown tracker needs no token
SKIP azure: the azure lane is off in workshop/config.yml
SKIP scanner: the hosted-review lane is off in workshop/config.yml
SKIP chromium: the playwright-mcp lane is off in workshop/config.yml
```

The first run in a new container is the slow one, because the `web-app` check restores eShop's NuGet packages and builds eShop before it starts it. On the 24-core machine this was written on, the first run took 2 minutes and a later run took 30 seconds. A run takes under a second when the AppHost is already running.

### On a Windows host

Outside the dev container, on a Windows host with PowerShell 7, `pwsh workshop/preflight/preflight.ps1` runs the same checks against the host's own tools. A check whose tool is missing from the host fails with a line that names the tool, such as `FAIL aspire: the Aspire CLI is not on the PATH, or aspire --version failed` or `FAIL azure: the Azure CLI, az, is not on the PATH`. The labs expect the dev container, so a host that fails a check is a reason to open the container and not to install the tool.

## The checks

Each check is a pair of scripts in `checks/`: `checks/10-dotnet.sh` for `preflight.sh` and `checks/10-dotnet.ps1` for `preflight.ps1`, and so on. They run in the order of the number in the file name. The table names the Bash script.

| Check | Script | Passes when |
| --- | --- | --- |
| `dotnet` | `checks/10-dotnet.sh` | `dotnet --version`, run at the repository root, prints a version that starts with `11.`. At the root `dotnet` reads eShop's `global.json` and fails when no installed SDK satisfies it. |
| `aspire` | `checks/20-aspire.sh` | `aspire --version` prints a version. |
| `docker` | `checks/30-docker.sh` | `docker info` succeeds, which means the Docker daemon inside the container answers. |
| `eshop-images` | `checks/40-eshop-images.sh` | `docker image inspect` finds every image listed in `.devcontainer/eshop-images.txt` in the container's own Docker daemon. An image pulled on the host is not in that daemon. |
| `web-app` | `checks/50-web-app.sh` | `GET http://localhost:5045/` answers 200. |
| `tracker` | `checks/60-tracker.sh` | For a hosted tracker chosen in workshop setup, the token in the variable that `workshop/config.yml` names lists one ticket, through `bash workshop/tracker/tracker.sh probe`, or `tracker.ps1 probe` from the PowerShell version. It skips for the Markdown tracker. |
| `azure` | `checks/70-azure.sh` | `az account show` succeeds, which means the Azure CLI is signed in. It names the subscription. |
| `scanner` | `checks/80-scanner.sh` | `codeql version` prints a version, and `codeql resolve qlpacks` lists the `codeql/csharp-queries` pack, so the security scan downloads nothing. |
| `chromium` | `checks/90-chromium.sh` | The browsers folder, `$PLAYWRIGHT_BROWSERS_PATH` (`/opt/ms-playwright` in the image), holds a `chromium-` folder. |

The last three checks belong to the optional lanes, and each runs only when its lane is on in `workshop/config.yml`. Otherwise it prints `SKIP`. `bash workshop/preflight/lane-on.sh <lane>`, or `pwsh workshop/preflight/lane-on.ps1 <lane>`, reads the file and exits 0 when the lane is on.

| Lane | Check |
| --- | --- |
| `azure` | `azure` |
| `hosted-review` | `scanner` |
| `playwright-mcp` | `chromium` |

The hosted tracker has its own check, `tracker`, which runs when `workshop/config.yml` names a tracker other than `markdown`. Preflight does not check Copilot: it does not run `copilot`, and it does not check the sign-in.

The `web-app` check first asks the web app. If it answers 200, the AppHost is already running and the check passes and leaves it running. Otherwise the check runs `aspire start` at the repository root, waits with `aspire wait webapp` until the web app is healthy, asks again, and runs `aspire stop`. The AppHost is as the check found it afterwards. The PostgreSQL and RabbitMQ containers keep running after `aspire stop`, because eShop gives them a persistent lifetime.

The check sets `ESHOP_USE_HTTP_ENDPOINTS=1` for the AppHost it starts. With that variable eShop serves the web app on plain HTTP at port 5045. Without it eShop serves the web app on HTTPS at port 7298. The dev container sets the variable for every terminal.

### The eShop images

`.devcontainer/eshop-images.txt` lists the images the AppHost needs:

| Image | Used for |
| --- | --- |
| `ankane/pgvector:latest` | PostgreSQL. eShop uses this image and not `postgres`. |
| `rabbitmq:4.4` | The event bus |
| `redis:8.10` | The baskets that the Basket API stores |
| `mcr.microsoft.com/dotnet/nightly/yarp:2.3-preview` | The reverse proxy for the mobile client, `mobile-bff` |
| `mcr.microsoft.com/azurelinux/base/core:3.0` | The base of a tunnel image that Aspire builds at the first start, so that `mobile-bff` can reach the projects |

The eShop images are baked into the published image as archives. A Docker build cannot start the Docker daemon that the container runs later, so the Dockerfile copies each image from its registry with skopeo into an archive in `/opt/eshop-images/`. When the container is created, its `onCreateCommand` runs `bash .devcontainer/load-eshop-images.sh`, which loads each archive into the container's Docker daemon. Loading needs no network. An image with no archive, such as one added to the list after the image was built, is pulled instead. Run the script by hand when the `eshop-images` check fails.

The daemon keeps its images on a volume. When the command runs again, after a rebuild, it skips each image the daemon already has.

## Read a failure

A failed check prints a line that starts with `FAIL`, then the name of the check, then what it found. Preflight then exits 1. The other checks still run.

```
FAIL eshop-images: missing from the container's Docker daemon: redis:8.10. Load them with: bash .devcontainer/load-eshop-images.sh
```

When a check wrote more than its one line, the line ends with `Details:` and the path of a file that holds the rest, such as the output of `aspire start`. The files are in `/tmp/workshop-preflight/` in the container, or `workshop-preflight` in the temporary folder on a Windows host, one per check, and each run replaces them.

| Line starts with | What to do |
| --- | --- |
| `FAIL dotnet` | The terminal is not inside the dev container, or the container was built from another definition. Reopen the repository in the dev container, or rebuild the container. |
| `FAIL aspire` | The same as for `dotnet`. |
| `FAIL docker` | The Docker daemon inside the container is not running. Rebuild the container. The checks `eshop-images` and `web-app` fail with it. |
| `FAIL eshop-images` | The line names each missing image. Run `bash .devcontainer/load-eshop-images.sh` and run preflight again. |
| `FAIL web-app: the AppHost did not start` | `aspire start` failed or ran longer than 20 minutes. The details file holds its output. |
| `FAIL web-app: the web app did not answer 200` | The AppHost started, and the web app failed to start or was not healthy 10 minutes later. The details file holds what `aspire wait webapp` printed. For the web app's own output, start eShop with `aspire start` and run `aspire logs webapp`. |
| `FAIL tracker` | The line says what failed: the token variable is not set, the token could not list a ticket, or the project has no ticket yet. Set the variable, check the token's scopes on the tracker's page in `workshop/setup/`, or create one ticket. |
| `FAIL azure` | The Azure CLI is not signed in, or its sign-in expired. Run `az login --use-device-code`. |
| `FAIL scanner` | The CodeQL CLI or its C# queries are missing, so the container was not created from the published image. Reopen the repository in the dev container, or rebuild the container. |
| `FAIL chromium` | The same as for `scanner`, for Playwright's Chromium. |

Two environment variables change the time limits of the `web-app` check, in seconds: `PREFLIGHT_START_TIMEOUT` for `aspire start` (1200 when not set) and `PREFLIGHT_WAIT_TIMEOUT` for `aspire wait webapp` (600 when not set).

## Add a check

Add two scripts to `checks/`: `<number>-<check>.sh` and `<number>-<check>.ps1`, which prints the same lines and exits with the same codes. `preflight.sh` runs every `.sh` in that folder and `preflight.ps1` every `.ps1`, so neither changes. [MAINTAINERS.md](../MAINTAINERS.md#bash-and-powershell-versions) has the rules for the two versions.

- The last line the script writes to standard output is the message on its line.
- Exit code 0 prints `PASS`. Exit code 77 prints `SKIP` and does not fail preflight: use it when the check does not apply, such as an optional lane that is off. Any other exit code prints `FAIL`, and preflight exits 1.
- What the script writes to standard error goes to the details file.
- The variable `PREFLIGHT_REPO_ROOT` holds the path of the repository root.
- A check calls no model and does not run `copilot`.

## The image

`.devcontainer/devcontainer.json` is the definition a participant opens, locally or in Codespaces. It names the published image and builds nothing. CI builds that image from a second definition, `.devcontainer/image/.devcontainer.json`, which runs `.devcontainer/Dockerfile` and adds dev container features. VS Code offers a definition named `devcontainer.json` in a subfolder of `.devcontainer/`. The second definition's file name starts with a dot so that VS Code does not offer it next to the first. That was not tried in VS Code.

| Tool | Installed by | Version |
| --- | --- | --- |
| .NET SDK | the `dotnet` feature | 11.0 |
| Aspire CLI | the Dockerfile | 17.0.0, the version eShop pins |
| Docker in Docker | the `docker-in-docker` feature | |
| GitHub CLI | the `github-cli` feature | |
| Azure CLI | the `azure-cli` feature | |
| Copilot CLI | the `copilot-cli` feature | |
| PowerShell | the Dockerfile | 7.6.11 |
| diff-cover | the Dockerfile, with `pipx` | 12.0.0 |
| CodeQL CLI and its C# queries | the Dockerfile | the 2.27.6 bundle. On x64 the bundle has C# only. CodeQL has no such bundle for arm64, so arm64 gets the bundle with every language. |
| Node.js | the Dockerfile | 24.24.0 |
| Playwright MCP, Azure MCP and the Azure DevOps MCP server | the Dockerfile, with `npm` | 0.0.87, 3.0.3 and 2.11.1 |
| Playwright's Chromium, in `/opt/ms-playwright` | the Playwright that Playwright MCP depends on | |
| eShop's container images, as archives | the Dockerfile, with skopeo | the tags in `.devcontainer/eshop-images.txt` |

The tools of the optional lanes are always installed. `workshop/config.yml` switches the lanes on, and the image does not change.

`bash .devcontainer/check-tools.sh` runs each command in `.devcontainer/tools.txt` with the arguments that print its version, and checks that Chromium is in the browsers folder. It prints one `PASS` or `FAIL` line per tool and exits 1 when a tool is missing. It runs `copilot --version`, which calls no model. CI runs it in the image before it publishes it.

Copilot CLI keeps its sign-in in `~/.copilot`. The definition mounts a volume there, `workshop-copilot-<id>`, where the id is the dev container's id for the repository folder. A rebuild creates a new container and keeps the volume, so the sign-in survives it. The Dockerfile creates the folder in the image, so the new volume belongs to the `vscode` user.

### Codespaces prebuild

GitHub keeps prebuild configurations in the repository's settings, not in a file, so a maintainer creates one by hand: Settings, then Codespaces, then Set up prebuild.

| Setting | Value |
| --- | --- |
| Branch | `main` |
| Dev container configuration | `.devcontainer/devcontainer.json` |
| Prebuild triggers | Configuration change |
| Region availability | The regions of the participants |
| Template history | 1 |

A prebuild runs `onCreateCommand`, so a codespace from it starts with the eShop images loaded. With the trigger set to configuration change, a new prebuild runs when `.devcontainer/devcontainer.json` changes. A new image published under the same tag does not trigger one: start it by hand from the same settings page after CI publishes.

### Publish the image

CI publishes the image to `ghcr.io/joranbergfeld/software-factory-workshop/devcontainer`. Participants pull it without signing in, so a maintainer sets the package's visibility to public once, on the package's settings page, after the first publish.

## Tests

```bash
bash workshop/preflight/tests/preflight-test.sh
bash workshop/preflight/tests/devcontainer-test.sh
```

The tests are Bash scripts. To run the preflight tests against the PowerShell versions:

```bash
WORKSHOP_SHELL=pwsh bash workshop/preflight/tests/preflight-test.sh
```

The preflight tests run preflight with stand-ins for `dotnet`, `aspire`, `docker`, `curl`, `gh`, `az`, `codeql` and `copilot` first on the `PATH`, so they need no dev container. They assert the lines preflight prints and its exit code: for a container that is fit, a missing image, a web app that does not answer, an AppHost that does not start, a .NET 10 SDK, a Docker daemon that does not answer, and a GitHub tracker whose token works, is wrong or is not set. For the optional lanes they write `workshop/config.yml` with workshop setup and assert that each lane's check skips when its lane is off, passes when its tool is present, and fails with its own name when the Azure CLI is not signed in, CodeQL or its C# queries are missing, or Chromium is missing. One test fails if preflight runs `copilot` or, with the Markdown tracker, sends a request to a host other than `localhost`. With a hosted tracker, the `tracker` check sends one request to that tracker.

The dev container tests run `check-tools.sh` with a stand-in for each tool and assert a `FAIL` line for a missing tool and for missing Chromium. They assert that `tools.txt` lists `pwsh`, that the Dockerfile pins PowerShell 7, and that each script in `.devcontainer/` has a PowerShell version or is listed in [MAINTAINERS.md](../MAINTAINERS.md#bash-and-powershell-versions) as one of the container's own build scripts. `check-tools.sh` and `load-eshop-images.sh` are listed there: they run only inside the Linux container. They read the two definitions with `jq` and assert that the participant's definition pulls the image the workflow publishes and builds nothing, mounts the volume at `~/.copilot`, loads the eShop images in `onCreateCommand` and asks for 8 CPUs.

## CI

`.github/workflows/preflight.yml` has three jobs. It runs on a push to `main` or to a branch under `integration/`, and on a pull request, when the change touches `.devcontainer/`, `workshop/preflight/` or the workflow file. It can also be started by hand.

1. `tests` runs the two test files, and the preflight tests a second time against the PowerShell versions.
2. `image` builds the image from `.devcontainer/image/.devcontainer.json` twice, on an x64 runner and on an arm64 runner. In each image, with the default `workshop/config.yml`, it loads the eShop images, runs `check-tools.sh`, runs `preflight.sh` and runs `preflight.ps1`. On a push to `main`, and only when all four pass, it pushes the image as `<commit>-amd64` and `<commit>-arm64`.
3. `publish` runs on a push to `main` after both builds pass. It tags the two images as one, `latest` and `<commit>`, and Docker picks the architecture of the host.

The workflow has not run on GitHub, because the change that added it was not pushed, and no image has been published. Its steps were run by hand on 2026-12-11, on Windows x64 with Docker Desktop and the devcontainer CLI 0.92.0:

- `devcontainer build` built the image from `.devcontainer/image/.devcontainer.json` in 13 minutes. The image is 8.69 GB.
- The image was tagged on the machine with the published name, and `devcontainer up` started `.devcontainer/devcontainer.json` from it without a build. `onCreateCommand` loaded the five eShop images from their archives in one minute.
- `bash .devcontainer/check-tools.sh` printed `PASS` for every tool and for Chromium.
- `bash workshop/preflight/preflight.sh` with the default configuration exited 0. The first run took 1 minute 40 seconds.
- With every lane on, the `scanner` and `chromium` checks passed, and the `azure` check failed with its message, because the Azure CLI was not signed in.
- `playwright-mcp --headless --isolated --browser chromium` opened a page when it was sent an MCP request to navigate. `--browser chromium` is not in its help, which lists `chrome`, `firefox`, `webkit` and `msedge`.
- A file written to `~/.copilot` was still there after `devcontainer up --remove-existing-container` created the container again. The eShop images were still in the daemon, and `onCreateCommand` loaded none of them again.

The PowerShell versions were added later. On 2026-12-11 `docker build` built `.devcontainer/Dockerfile` with PowerShell 7.6.11, and `pwsh` ran in the build step. In that image, without the dev container features, the preflight, dev container, setup and greenfield tests passed with `WORKSHOP_SHELL=bash` and with `WORKSHOP_SHELL=pwsh`, run against the tracker's PowerShell version from its own branch. The dev container test's comparison of the image name failed there only because the Windows checkout mounted into the container has CRLF line endings in `.github/workflows/preflight.yml`. In the same image, which has no .NET SDK and no Docker daemon, `preflight.sh` and `preflight.ps1` both exited 1 and printed the same nine lines, except the `dotnet` line: the PowerShell version says `dotnet is not on the PATH` where the Bash version quotes Bash's `command not found`. The image built from `.devcontainer/image/.devcontainer.json`, with its features and PowerShell, has not been built, so neither version has run against the full set of tools.

Not run: the arm64 build, the push to the registry and the `publish` job, Codespaces and its prebuild, and VS Code. `copilot login` was not run, so the sign-in that survived the rebuild was a stand-in file. The [toolchain research](../../docs/research/participant-toolchain.md) says that Copilot CLI on Linux keeps its token in the Secret Service keyring when one runs, and otherwise offers to keep it in `~/.copilot/config.json`. The image runs no keyring, so the token is expected in that file, on the volume.
