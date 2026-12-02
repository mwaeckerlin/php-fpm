#!/usr/bin/env bash
# Run the php-fpm e2e test suite: the shipped image together with
# mwaeckerlin/nginx as FastCGI front end (PHP execution, front controller,
# HTTPS forwarding). nginx is a sibling project consumed as a prebuilt
# image — build it there first if you want to test against a local build.
# Usage: bash tests/run-e2e.sh [pytest-args...]
set -euo pipefail

COMPOSE_FILE="tests/e2e/docker-compose.yml"
cd "$(dirname "$0")/.."

source tests/stack.sh
stack_use php-fpm-e2e
COMPOSE=(docker compose -f "${COMPOSE_FILE}")
# the images under test, built by this run from this checkout under its own
# tags; the application image derives from exactly this build
export E2E_IMAGE="php-fpm-test:${E2E_OWNER}"
export E2E_IMAGE_83="php-fpm-test:8.3-${E2E_OWNER}"
export E2E_IMAGE_84="php-fpm-test:8.4-${E2E_OWNER}"
# named in the compose file for tests/image-check.sh, which builds them; this runner builds none of them
export E2E_IMAGE_85="php-fpm-test:8.5-${E2E_OWNER}"
export E2E_IMAGE_BUILD="php-fpm-test:build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_83="php-fpm-test:8.3-build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_84="php-fpm-test:8.4-build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_85="php-fpm-test:8.5-build-${E2E_OWNER}"
export E2E_IMAGE_MODULE="php-fpm-test:module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_83="php-fpm-test:8.3-module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_84="php-fpm-test:8.4-module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_85="php-fpm-test:8.5-module-${E2E_OWNER}"
# the images the services of the stack were built as
STACK_DOWN_ARGS=(--rmi local)

# the stack with its derived images, then the images under test of this
# checkout; a stack of another owner stays
cleanup() {
    stack_down && stack_image_rm "${E2E_IMAGE}" "${E2E_IMAGE_83}" "${E2E_IMAGE_84}"
}
stack_down || exit 1
STACK_CLEANUP=cleanup
trap stack_finish EXIT

echo "==> Building test stack..."
"${COMPOSE[@]}" build --quiet

echo "==> Starting services..."
"${COMPOSE[@]}" up -d --remove-orphans php-fpm nginx

echo "==> Running tests..."
EXIT=0
"${COMPOSE[@]}" run --rm test-runner "$@" || EXIT=$?

if [[ $EXIT -ne 0 ]]; then
    echo "==> Collecting logs on failure..."
    "${COMPOSE[@]}" logs 2>&1 | tail -120
fi

exit $EXIT
