#!/usr/bin/env bash

set -e

cd "$(dirname "$0")"

mkdir -p build

docker buildx build --output type=local,dest=build .
