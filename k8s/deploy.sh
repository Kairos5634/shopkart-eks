#!/bin/bash
# Usage: k8s/deploy.sh <staging|prod> <image-tag>
set -euo pipefail
ENV=$1; TAG=$2
kubectl kustomize "$(dirname "$0")/overlays/$ENV" | sed "s/IMAGE_TAG/$TAG/g" | kubectl apply -f -
kubectl -n "$ENV" rollout status deploy/backend --timeout=180s
kubectl -n "$ENV" rollout status deploy/frontend --timeout=180s
