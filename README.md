# Strata CLI

**Strata CLI** is a collection of Bash scripts that lets you run [Strata](https://github.com/Niko1221/Strata) on a GPU in Google Colab and interact with it through a local Web UI and an OpenAI-compatible API.

🇷🇺 Русская версия: [README_RU.md](README_RU.md)

## Requirements

- A modern Linux distribution with Bash (e.g. Ubuntu 22.04 or newer)
- A Google Colab plan that provides a GPU (e.g. A100)

## Repository layout

```
strata-colab-cli/
├── Client/   # Scripts run on your local machine
└── Server/   # Scripts executed on the Colab VM side
```

All commands below are run from the `Client/` directory.

## Quick start via Google Colab

The repository includes a ready-to-run notebook [strata_colab_cli.ipynb](strata_colab_cli.ipynb) that performs the installation and startup in one click (Run All):

[![Open in Colab](https://colab.research.google.com/assets/colab-badge.svg)](https://colab.research.google.com/github/0MC1/strata-colab-cli/blob/main/strata_colab_cli.ipynb)

> ⚠️ The notebook is designed to run locally (VS Code, Jupyter, etc.): it installs the `colab` CLI on your machine and sets up an SSH tunnel to `localhost:8080`. Interactive Google sign-in is required on the first run.

## Installation

1. Clone the repository and enter the project directory:
   ```bash
   git clone https://github.com/0MC1/strata-colab-cli.git
   cd strata-colab-cli/Client
   ```
2. Make all scripts executable (only needed once):
   ```bash
   chmod +x *.sh lib/*.sh
   ```
3. Run the setup script. It installs the `colab` CLI, downloads the model and creates the configuration files.
   ```bash
   ./setup.sh
   ```
4. Sign in to Google and grant the required permissions to the `colab` CLI.
5. (Optional) Edit `config.env` to change GPU, model, port and other settings. If you use a private Hugging Face repository, put the token in `config.local.env`.

## Usage

| Action                                | Command        |
|---------------------------------------|----------------|
| Start Strata and open the Web UI      | `./up.sh`      |
| Restart only Strata                   | `./restart.sh` |
| Stop the runtime and clean up data    | `./down.sh`    |
| Show status                           | `./status.sh`  |
| Show logs                             | `./logs.sh`    |
| Open an interactive shell in runtime  | `./ssh.sh`     |

After startup the server is available at:

- Web UI: <http://localhost:8080>
- OpenAI-compatible API: <http://localhost:8080/v1>

## Configuration (`config.env`)

| Variable            | Description                                              |
|---------------------|----------------------------------------------------------|
| `GPU`               | GPU type: `T4` / `L4` / `G4` / `H100` / `A100`           |
| `MODEL`             | Model size name (depends on the model family)           |
| `MODEL_FAMILY`      | Strata family: `qwen` / `swift` / `coder` etc.          |
| `MODEL_REPO`        | Custom Hugging Face GGUF repository (optional)          |
| `CONTEXT`           | Context size (default `16384`)                          |
| `LOCAL_PORT`        | Local port for the Web UI and API (default `8080`)      |
| `HEALTH_TIMEOUT_MIN`| Maximum startup wait time (minutes)                     |

The full list of variables with comments is in [Client/config.env](Client/config.env).

## Notes

- `./down.sh` completely removes the downloaded model. On the next run the model will be downloaded again.
- If you change settings in `config.env` (e.g. `CONTEXT` or `MODEL`), use `./restart.sh` instead of `./down.sh` to keep the model in memory.
- Only one SSH connection can be active at a time; connect via `./ssh.sh`.
- The interface language is taken from the system locale. To force a language, set `STRATA_LANG=ja` (Japanese) or `STRATA_LANG=en` (English) in `config.env`.

## Pushing changes to GitHub

The repository root contains a `push.sh` script that shows the repository state and sends changes to GitHub:

```bash
./push.sh "commit message"      # add + commit + push
./push.sh -y "message"          # skip confirmation
./push.sh                       # message is requested interactively
```

Push credentials are read from `credentials.env` in the repository root (the file is ignored by git):

```
GITHUB_USER=your_username
GITHUB_PASS=your_token   # Personal Access Token, not a password
```