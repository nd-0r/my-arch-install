#!/usr/bin/env bash

set -e

set -x

BUILDER="arch-iso-insecure-builder"
DOCKERFILE="./Dockerfile"
BUILD_DIR="./build"
CACHE_DIR="${BUILD_DIR}/cache"
FREEZE_FILE="${BUILD_DIR}/freeze"
CONTAINER_OUTDIR="/var/run/out"

declare -i no_cache=0
build_mode=dev

while getopts 'fr' flag; do
    case "$flag" in
        f)
            no_cache=1
            ;;
        r)
            build_mode=release
            no_cache=1
            ;;
        *)
            ;;
    esac
done

if (( ${no_cache} == 1 )); then
  docker buildx rm -f ${BUILDER} || true
  rm "${FREEZE_FILE}" || true
fi

mkdir -p "${BUILD_DIR}"
[[ -f "${FREEZE_FILE}" ]] || touch "${FREEZE_FILE}"

SOURCE_DATE_EPOCH=$(stat -t '%s' -f '%B' "${FREEZE_FILE}")

ISO_NAME=nd-0r-arch
ISO_VERSION="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d')"
IMAGE_NAME="${ISO_NAME}_${ISO_VERSION}_${build_mode}.iso"

function cleanup() {
  docker buildx rm --keep-state -f ${BUILDER} || true
  # [[ -d "${CACHE_DIR}-new" ]] && rm -rf "${CACHE_DIR}" && mv "${CACHE_DIR}-new" "${CACHE_DIR}"
}

trap 'cleanup' EXIT

if [[ "${build_mode}" == "release" ]]; then
  ./installer/build.sh pkg
fi

{
  docker buildx ls --format json | jq -r '.Name' | grep "${BUILDER}"
} || {
  docker buildx create --driver-opt image=moby/buildkit:master \
                       --name "${BUILDER}" \
                       --buildkitd-flags '--allow-insecure-entitlement security.insecure'
}

declare -a build_args=(
  --builder "${BUILDER}"
  --progress plain
  --allow security.insecure
  --build-arg BUILD_MODE="${build_mode}"
  --build-arg AIROOTFS_SOURCE="airootfs.${build_mode}"
  --build-arg SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}"
  --build-arg ISO_VERSION="${ISO_VERSION}"
  --build-arg ISO_UUID="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d-%H-%M-%S-00')"
  --build-arg INSTALLER_PKG_FILE="$(find ./installer/build/ -type f -name '*.pkg.tar.zst' | head -n 1)"
  --build-arg ISO_NAME="${ISO_NAME}"
  --build-arg IMAGE_NAME="${IMAGE_NAME}"
  --output type=local,dest="${BUILD_DIR}"
  -f "${DOCKERFILE}"
)

if (( ${no_cache} == 1 )); then
  build_args+=(
    --no-cache
  )
fi

docker buildx build ${build_args[@]} . 2>&1 | tee "${BUILD_DIR}/build.log"
