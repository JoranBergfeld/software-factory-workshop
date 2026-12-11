# Preflight

Preflight says whether a dev container is fit for the labs. It is a Bash script that runs deterministic checks. It needs no model and never calls Copilot.

## Run it

In a terminal inside the dev container, from any folder of the repository:

```bash
bash workshop/preflight/preflight.sh
```

It prints one line per check and exits 0 when no check fails. A container that is fit for the labs prints this:

```
PASS dotnet: .NET SDK 11.0.101
PASS aspire: Aspire CLI 17.0.0+2d325b13709752ba6d9a943635c5e2940a2530c0
PASS docker: the Docker daemon answers
PASS eshop-images: all 5 eShop images are in the container's Docker daemon
PASS web-app: the web app answered 200 at http://localhost:5045/
SKIP tracker: the Markdown tracker needs no token
```

The first run in a new container is the slow one, because the `web-app` check restores eShop's NuGet packages and builds eShop before it starts it. On the 24-core machine this was written on, the first run took 2 minutes and a later run took 30 seconds. A run takes under a second when the AppHost is already running.

## The checks

Each check is a script in `checks/`. They run in the order of the number in the file name.

| Check | Script | Passes when |
| --- | --- | --- |
| `dotnet` | `checks/10-dotnet.sh` | `dotnet --version`, run at the repository root, prints a version that starts with `11.`. At the root `dotnet` reads eShop's `global.json` and fails when no installed SDK satisfies it. |
| `aspire` | `checks/20-aspire.sh` | `aspire --version` prints a version. |
| `docker` | `checks/30-docker.sh` | `docker info` succeeds, which means the Docker daemon inside the container answers. |
| `eshop-images` | `checks/40-eshop-images.sh` | `docker image inspect` finds every image listed in `.devcontainer/eshop-images.txt` in the container's own Docker daemon. An image pulled on the host is not in that daemon. |
| `web-app` | `checks/50-web-app.sh` | `GET http://localhost:5045/` answers 200. |
| `tracker` | `checks/60-tracker.sh` | For a hosted tracker chosen in workshop setup, the token in the variable that `workshop/config.yml` names lists one ticket, through `bash workshop/tracker/tracker.sh probe`. It skips for the Markdown tracker. |

The `web-app` check first asks the web app. If it answers 200, the AppHost is already running and the check passes and leaves it running. Otherwise the check runs `aspire start` at the repository root, waits with `aspire wait webapp` until the web app is healthy, asks again, and runs `aspire stop`. The AppHost is as the check found it afterwards. The PostgreSQL and RabbitMQ containers keep running after `aspire stop`, because eShop gives them a persistent lifetime.

The check sets `ESHOP_USE_HTTP_ENDPOINTS=1` for the AppHost it starts. With that variable eShop serves the web app on plain HTTP at port 5045. Without it eShop serves the web app on HTTPS at port 7298. The dev container sets the variable for every terminal.

### The images

`.devcontainer/eshop-images.txt` lists the images the AppHost needs:

| Image | Used for |
| --- | --- |
| `ankane/pgvector:latest` | PostgreSQL. eShop uses this image and not `postgres`. |
| `rabbitmq:4.4` | The event bus |
| `redis:8.10` | The baskets that the Basket API stores |
| `mcr.microsoft.com/dotnet/nightly/yarp:2.3-preview` | The reverse proxy for the mobile client, `mobile-bff` |
| `mcr.microsoft.com/azurelinux/base/core:3.0` | The base of a tunnel image that Aspire builds at the first start, so that `mobile-bff` can reach the projects |

`.devcontainer/pull-eshop-images.sh` pulls them when the container is created.

## Read a failure

A failed check prints a line that starts with `FAIL`, then the name of the check, then what it found. Preflight then exits 1. The other checks still run.

```
FAIL eshop-images: missing from the container's Docker daemon: redis:8.10. Pull them with: bash .devcontainer/pull-eshop-images.sh
```

When a check wrote more than its one line, the line ends with `Details:` and the path of a file that holds the rest, such as the output of `aspire start`. The files are in `/tmp/workshop-preflight/`, one per check, and each run replaces them.

| Line starts with | What to do |
| --- | --- |
| `FAIL dotnet` | The terminal is not inside the dev container, or the container was built from another definition. Reopen the repository in the dev container, or rebuild the container. |
| `FAIL aspire` | The same as for `dotnet`. |
| `FAIL docker` | The Docker daemon inside the container is not running. Rebuild the container. The checks `eshop-images` and `web-app` fail with it. |
| `FAIL eshop-images` | The line names each missing image. Run `bash .devcontainer/pull-eshop-images.sh` and run preflight again. |
| `FAIL web-app: the AppHost did not start` | `aspire start` failed or ran longer than 20 minutes. The details file holds its output. |
| `FAIL web-app: the web app did not answer 200` | The AppHost started, and the web app failed to start or was not healthy 10 minutes later. The details file holds what `aspire wait webapp` printed. For the web app's own output, start eShop with `aspire start` and run `aspire logs webapp`. |
| `FAIL tracker` | The line says what failed: the token variable is not set, the token could not list a ticket, or the project has no ticket yet. Set the variable, check the token's scopes on the tracker's page in `workshop/setup/`, or create one ticket. |

Two environment variables change the time limits of the `web-app` check, in seconds: `PREFLIGHT_START_TIMEOUT` for `aspire start` (1200 when not set) and `PREFLIGHT_WAIT_TIMEOUT` for `aspire wait webapp` (600 when not set).

## Add a check

Add a script to `checks/` named `<number>-<check>.sh`. Preflight runs every script in that folder, so `preflight.sh` does not change.

- The last line the script writes to standard output is the message on its line.
- Exit code 0 prints `PASS`. Exit code 77 prints `SKIP` and does not fail preflight: use it when the check does not apply, such as an optional lane that is off. Any other exit code prints `FAIL`, and preflight exits 1.
- What the script writes to standard error goes to the details file.
- The variable `PREFLIGHT_REPO_ROOT` holds the path of the repository root.
- A check calls no model and does not run `copilot`.

## Tests

```bash
bash workshop/preflight/tests/preflight-test.sh
```

The tests run preflight with stand-ins for `dotnet`, `aspire`, `docker`, `curl`, `gh` and `copilot` first on the `PATH`, so they need no dev container. They assert the lines preflight prints and its exit code: for a container that is fit, a missing image, a web app that does not answer, an AppHost that does not start, a .NET 10 SDK, a Docker daemon that does not answer, and a GitHub tracker whose token works, is wrong or is not set. One test fails if preflight runs `copilot` or, with the Markdown tracker, sends a request to a host other than `localhost`. With a hosted tracker, the `tracker` check sends one request to that tracker.

## CI

`.github/workflows/preflight.yml` runs the tests, builds the dev container and runs preflight inside it. It runs on a push to `main` or to a branch under `integration/`, and on a pull request, when the change touches `.devcontainer/`, `workshop/preflight/` or the workflow file. It can also be started by hand.

The workflow has not run on GitHub yet, because the change that added it was not pushed. Its two commands were run by hand on Windows with Docker Desktop and the devcontainer CLI 0.92.0: `devcontainer up` built and started the container, and `bash workshop/preflight/preflight.sh` inside it exited 0. actionlint reports no problem in the workflow file.
