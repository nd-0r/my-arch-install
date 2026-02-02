#!/bin/bash

set -e
set -x

ARCHISO_DIR="./archiso"
INSTALL_PY="./archinstall/install.py"
CONTAINER_WORKDIR="/tmp/archiso"

docker build -t archiso:latest .

mkdir -p ./outiso

docker run \
	--name archiso-builder \
	--rm \
	--privileged \
	-v pacman_cache:/var/cache/pacman \
	-v workdir_cache:"${CONTAINER_WORKDIR}" \
	-v "${ARCHISO_DIR}":/archiso \
	-v "${INSTALL_PY}":/archiso/airootfs/root/install.py \
	-v ./outiso:/outiso \
	archiso:latest \
  mkarchiso -v -w "${CONTAINER_WORKDIR}" -o /outiso . 


