# opencode-docker

## Run OpenCode on Apple silicon

This [Docker](https://docs.docker.com/) template is used to run [OpenCode](https://opencode.ai/) in an isolated container on Apple silicon Mac running macOS.

Containers are isolated from macOS host (only explicitly mounted directories are shared) and run as non-root user with all capabilities dropped. OpenCode config and data are persisted using `opencode-config` and `opencode-data` volumes.

If you wish to support this project, please star [repo](https://github.com/sunknudsen/opencode-docker) and consider a [donation](https://sunknudsen.com/donate).

## Setup

### Step 1: clone repo

> Heads-up: running `git` will trigger “Command Line Tools” install unless already installed.

> Heads-up: replace `v1.1.0` with desired [release](https://github.com/sunknudsen/opencode-docker/releases) tag.

```console
$ git clone https://github.com/sunknudsen/opencode-docker.git

$ cd opencode-docker

$ git checkout v1.1.0
```

### Step 2: install [Homebrew](https://brew.sh/)

```console
$ /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/master/install.sh)"

$ echo 'export PATH=$PATH:/opt/homebrew/bin' >> ~/.zshrc && source ~/.zshrc
```

### Step 3: disable Homebrew analytics

```console
$ brew analytics off
```

### Step 4: install dependencies

```console
$ brew install colima docker docker-buildx
```

### Step 5: configure [Docker](https://docs.docker.com/)

```console
$ mkdir -p $HOME/.docker

$ cp config.json.sample $HOME/.docker/config.json
```

### Step 6: configure .env

> Heads-up: `.env` is passed to container using `--env-file` so variables such as `PROVIDER_BASE_URL` and `PROVIDER_API_KEY` can be referenced in `opencode.json` using `{env:VARIABLE}` syntax (see [setup](#setup) step 7), unset variables resolve to empty strings.

```console
$ cp .env.sample .env
```

### Step 7: configure opencode.json

> Heads-up: `opencode.json` is gitignored and copied into image at build time (see [setup](#setup) step 10) so config is personal and survives upgrades.

> Heads-up: sample is intentionally minimal, see [config](https://opencode.ai/docs/config/) and [providers](https://opencode.ai/docs/providers/) docs to configure providers and models (`.env` variables can be referenced using `{env:VARIABLE}` syntax).

> Heads-up: `opencode.json` and `AGENTS.md` are copied to `opencode-config` volume on first run only, so changes made after first run (including image rebuilds) must be applied by editing `~/.config/opencode/opencode.json` and `~/.config/opencode/AGENTS.md` in container, by running `utilities/update-config.sh` (`opencode.json` only, see [update OpenCode config](#update-opencode-config)) or by removing volume using `docker volume rm opencode-config` (requires Colima to be running).

```console
$ cp opencode.json.sample opencode.json
```

### Step 8: start [Colima](https://github.com/abiosoft/colima)

> Heads-up: `--mount none` disables Colima default which mounts home directory as writable (requires Colima 0.10.0 or later), bind mounts are configured by `utilities/run.sh`.

```console
$ colima start \
  --cpu 2 \
  --disk 20 \
  --memory 4 \
  --mount none \
  --profile opencode
```

### Step 9: cap build cache

> Heads-up: Docker keeps build cache of every image build (including ephemeral session images) until pruned, so cache grows unbounded — cap makes BuildKit delete least recently used cache once total exceeds budget (images, containers and volumes are not affected). Applies on next Colima start.

Edit `$HOME/.colima/opencode/colima.yaml` and replace `docker: {}` with following.

```yaml
docker:
  builder:
    gc:
      enabled: true
      defaultKeepStorage: 5GB
```

### Step 10: build opencode image

> Heads-up: OpenCode update checks are disabled (`"update": "disable"` in `opencode.json`) since container is ephemeral, rebuild image to upgrade OpenCode (see [upgrade](#upgrade)).

> Heads-up: use `--target opencode-node` to include [Node.js](https://nodejs.org/en) and `--build-arg node_version=<version>` to override default Node.js version.

> Heads-up: npm prefix is set to `~/.local` so `npm install --global` works as non-root user (globally installed packages do not persist when exiting container).

> Heads-up: npm is configured to ignore lifecycle scripts (`NPM_CONFIG_IGNORE_SCRIPTS=true`) so `npm install` behaves like `npm install --ignore-scripts` (use `npm install --ignore-scripts=false` to run scripts when required).

```console
$ docker build \
  --file Dockerfile \
  --tag opencode:latest \
  .
```

## Usage

**Use <kbd>Ctrl+D</kbd> to exit container and stop Colima (unless another instance is running).**

### Run OpenCode

> Heads-up: replace `$HOME/Code/project` with absolute path to project (more than one path can be specified, append `:ro` to mount path read-only, defaults to `:rw`).

> Heads-up: use `--publish <port>[:<port>]` to publish container port to host and `--no-stop` to keep Colima running when exiting container.

> Heads-up: to prevent leaking secrets to OpenCode, mounting directories that contain `.env` files (`.env.sample` and `.env.example` are ignored), home directory (or one of its parents) and `$HOME/.envs` (or one of its subdirectories) is refused.

> Heads-up: use `--allow-env <path|pattern>` to bypass safeguard for .env files matching path (file or directory) or glob pattern (for example `--allow-env "$HOME/Code/project/.env.*"`, patterns must be quoted and can be specified multiple times, and `--allow-env "*"` bypasses safeguard entirely).

> Heads-up: saved permissions (“always allow” approvals, which OpenCode otherwise persists per project) are reset when starting container so approvals only last for session (starting another instance also resets approvals of running instances), use `--keep-saved-permissions` to keep approvals saved during previous runs.

```console
$ utilities/run.sh $HOME/Code/project
```

### Run OpenCode with session packages

> Heads-up: replace `gnupg` with desired package (more than one package can be specified) and `$HOME/Code/project` with absolute path to project.

> Heads-up: session packages are installed in ephemeral session image which is automatically removed when exiting container.

```console
$ utilities/run.sh --package gnupg $HOME/Code/project
```

### Run OpenCode without bind mounts

> Heads-up: no host directories are shared and files created in container do not persist when exiting container (OpenCode config and data are persisted using `opencode-config` and `opencode-data` volumes).

```console
$ utilities/run.sh
```

## Upgrade

### Step 1: upgrade dependencies

```console
$ brew upgrade colima docker docker-buildx
```

### Step 2: upgrade repo

> Heads-up: replace `v1.1.0` with desired [release](https://github.com/sunknudsen/opencode-docker/releases) tag (use `utilities/run.sh --version` to show current version).

```console
$ git fetch

$ git checkout v1.1.0
```

### Step 3: rebuild opencode image

> Heads-up: requires Colima to be running (see [setup](#setup) step 8).

> Heads-up: rebuilding image will automatically upgrade OpenCode.

> Heads-up: use `--target opencode-node` if image was built with Node.js (see [setup](#setup) step 10).

```console
$ docker build \
  --file Dockerfile \
  --no-cache \
  --tag opencode:latest \
  .
```

### Step 4: reclaim disk space

> Heads-up: rebuilding image leaves previous image dangling and new build cache behind, see [maintenance](#maintenance).

```console
$ utilities/prune.sh
```

## Maintenance

### Reclaim disk space

> Heads-up: can be run from another terminal while OpenCode is running (Colima is left running) or on its own (Colima is started and stopped).

> Heads-up: `opencode-config` and `opencode-data` volumes are never touched — they hold OpenCode config and data and are detached (hence “unused” to Docker) whenever no container is running, so never run `docker volume prune` or `docker system prune --volumes` on opencode profile.

Removes dangling images (previous opencode images left behind by rebuilds) and build cache (recreated on demand by session image builds and opencode image rebuilds), then releases freed space to macOS (Colima disk is sparse file, so space is only released once freed blocks are trimmed).

```console
$ utilities/prune.sh
```

### Update OpenCode config

> Heads-up: running OpenCode instances must be restarted to load updated config.

> Heads-up: updated config persists across runs and image rebuilds (`opencode-config` volume is persistent), but `opencode.json` in image is not updated, so rebuild image if `opencode-config` volume is ever removed.

Copies `opencode.json` to `opencode-config` volume (replacing `~/.config/opencode/opencode.json` in container, `AGENTS.md` is never touched) so config changes can be applied without rebuilding image or removing volume.

```console
$ utilities/update-config.sh
```

## Extras

### Create alias

> Heads-up: replace `$HOME/opencode-docker` with path to opencode-docker folder and `$HOME/Code/project` with absolute path to project (more than one path can be specified, append `:ro` to mount path read-only, defaults to `:rw`).

Once alias has been created, one can run `opencode $HOME/Code/project` to start OpenCode.

**Use <kbd>Ctrl+D</kbd> to exit container and stop Colima (unless another instance is running).**

```console
$ cat << 'EOF' >> $HOME/.zshrc
# Set opencode-docker alias
alias opencode="$HOME/opencode-docker/utilities/run.sh"
EOF

$ source $HOME/.zshrc
```
