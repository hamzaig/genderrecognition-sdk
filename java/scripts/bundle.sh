#!/usr/bin/env bash
# Builds and signs the bundle that is uploaded to Maven Central (see PUBLISHING.md).
# Needs Docker and the Docker volume "gvr-maven-gpg" that holds the release signing key.
# Uploads nothing to Maven Central. Usage: java/scripts/bundle.sh <output folder>
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT=$(mkdir -p "${1:?give an output folder}" && cd "$1" && pwd)
docker run --rm -v "$HERE":/src:ro -v "$OUT":/out -v "$HERE/scripts/bundle-inner.sh":/run.sh:ro \
  -v gvr-sdk-java-m2:/root/.m2 -v gvr-maven-gpg:/gpg maven:3-eclipse-temurin-11 sh /run.sh
echo "Saved in: $OUT"
