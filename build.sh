#!/usr/bin/env bash

set -e

BUILDER="arch-iso-insecure-builder"
DOCKERFILE="./Dockerfile"
BUILD_DIR="./build"
CACHE_DIR="${BUILD_DIR}/cache"
FREEZE_FILE="${BUILD_DIR}/freeze"

mkdir -p "${BUILD_DIR}"
[[ -f "${FREEZE_FILE}" ]] || touch "${FREEZE_FILE}"

SOURCE_DATE_EPOCH=$(stat -t '%s' -f '%B' "${FREEZE_FILE}")

function cleanup() {
  # docker buildx rm -f ${BUILDER} || true
  [[ -d "${CACHE_DIR}-new" ]] && rm -rf "${CACHE_DIR}" && mv "${CACHE_DIR}-new" "${CACHE_DIR}"
}

trap 'cleanup' EXIT

./installer/build.sh

{
  docker buildx ls --format json | jq -r '.Name' | grep  "${BUILDER}"
} || {
  docker buildx create --driver-opt image=moby/buildkit:master  \
                       --name "${BUILDER}" \
                       --buildkitd-flags '--allow-insecure-entitlement security.insecure'
}

docker buildx build \
  --builder "${BUILDER}" \
  --cache-to type=local,dest="${CACHE_DIR}-new" \
  --cache-from type=local,src="${CACHE_DIR}" \
  --allow security.insecure \
  --progress plain \
  --build-arg SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" \
  --build-arg ISO_VERSION="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d')" \
  --build-arg ISO_UUID="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d-%H-%M-%S-00')" \
  --build-arg INSTALLER_PKG_FILE="$(find ./installer/build/ -type f -name '*.pkg.tar.zst' | head -n 1)" \
  --output type=local,dest="${BUILD_DIR}" \
  -f "${DOCKERFILE}" .



