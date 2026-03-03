# Arch Installer

This is a python script for installing my (nd-0r's) customized Arch Linux.

## Local Development

Dependencies:

- [`uv`](https://docs.astral.sh/uv/getting-started/).
- Python 3.14

First Steps:

- Create a virtual environment with `uv venv` (this will create a folder called `.venv`).
- Run `uv pip install --no-deps -r pyproject.toml`
  - Necessary to use `--no-deps` and the pip interface because `archinstall` depends on software only available on arch.

The script will not be runnable, but LSPs will at least work for editing.

## Building

Run `./build.sh` with argument `zipapp` to make the Python zipapp executable, or argument `pkg` to build the Arch Linux package.

The results will be placed in the `build` directory.
