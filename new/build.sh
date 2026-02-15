#!/usr/bin/env bash

set -e

BUILDER="arch-iso-insecure-builder"
# SOURCE_DATE_EPOCH="$(date -u '+%s')"
SOURCE_DATE_EPOCH="1771054440"

function cleanup() {
  # docker buildx rm -f ${BUILDER} || true
  [[ -d ./cache-new ]] && rm -rf ./cache && mv ./cache-new ./cache
}

trap 'cleanup' EXIT

{
  docker buildx ls --format json | jq -r '.Name' | grep  "${BUILDER}"
} || {
  docker buildx create --driver-opt image=moby/buildkit:master  \
                       --name "${BUILDER}" \
                       --buildkitd-flags '--allow-insecure-entitlement security.insecure'
}

docker buildx build \
  --builder "${BUILDER}" \
  --cache-to type=local,dest=./cache-new \
  --cache-from type=local,src=./cache \
  --allow security.insecure \
  --progress plain \
  --build-arg SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH}" \
  --build-arg ISO_VERSION="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d')" \
  --build-arg ISO_UUID="$(date -u -j -f '%s' ${SOURCE_DATE_EPOCH} '+%Y-%m-%d-%H-%M-%S-00')" \
  --output type=local,dest=. \
  -f ./Dockerfile.new .



