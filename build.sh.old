#!/usr/bin/env bash

set -e
set -x

ARCHISO_DIR="./archiso"
INSTALL_PY="./archinstall/install.py"
CONTAINER_WORKDIR="/tmp/archiso"
IMAGE_TAG="mkarchiso-build:latest"

if [[ $# -gt 0 && "$1" != "--force" ]]; then
	echo "Usage: $(basename "$0") [--force]" >&2
	exit 1
elif [[ $# -gt 0 ]]; then
	REMOVE_WORKDIR_ARG="-r"
fi


docker build --target build -t "${IMAGE_TAG}" .

mkdir -p ./outiso

make -C ./archiso


# `mkarchiso` makes it a real pain-in-the-ass to only rebuild parts
# of the iso.
	# -v workdir_cache:"${CONTAINER_WORKDIR}" \
docker run \
	--name archiso-builder \
	--rm \
	--privileged \
	-v pacman_cache:/var/cache/pacman \
	-v "${ARCHISO_DIR}":/archiso \
	-v ./outiso:/outiso \
	-v ./mkarchiso.trace.log:/var/log/mkarchiso.trace.log \
	"${IMAGE_TAG}" \
  -v -w "${CONTAINER_WORKDIR}" -o /outiso . 


