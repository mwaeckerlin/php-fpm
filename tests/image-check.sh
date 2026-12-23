#!/usr/bin/env bash
# Runs a contract against the images that this run builds for this checkout,
# under tags of its own, so another checkout that builds the product tags in
# between cannot change what is checked. The lock of the stack is held from the
# build to the removal of the tags, and the tags are shared with the e2e runner.
#
# Usage: tests/image-check.sh image|config

set -uo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
    image | config) ;;
    *) echo "usage: tests/image-check.sh image|config" >&2; exit 2 ;;
esac

source tests/stack.sh
stack_use php-fpm-e2e
export E2E_IMAGE="php-fpm-test:${E2E_OWNER}"
export E2E_IMAGE_83="php-fpm-test:8.3-${E2E_OWNER}"
export E2E_IMAGE_84="php-fpm-test:8.4-${E2E_OWNER}"
export E2E_IMAGE_85="php-fpm-test:8.5-${E2E_OWNER}"
export E2E_IMAGE_BUILD="php-fpm-test:build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_83="php-fpm-test:8.3-build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_84="php-fpm-test:8.4-build-${E2E_OWNER}"
export E2E_IMAGE_BUILD_85="php-fpm-test:8.5-build-${E2E_OWNER}"
export E2E_IMAGE_MODULE="php-fpm-test:module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_83="php-fpm-test:8.3-module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_84="php-fpm-test:8.4-module-${E2E_OWNER}"
export E2E_IMAGE_MODULE_85="php-fpm-test:8.5-module-${E2E_OWNER}"
COMPOSE=(docker compose -f tests/e2e/docker-compose.yml)

# the private tags go away on every way out of this script, a signal included: bash runs
# the trap when the build or the contract in the foreground has ended, so nothing uses a
# tag any more when it goes; the status of the failure or of the signal stays, and a lookup or
# a removal that fails turns a green run red
IMAGES=("${E2E_IMAGE}" "${E2E_IMAGE_83}" "${E2E_IMAGE_84}" "${E2E_IMAGE_85}")
SERVICES=(base base-php83 base-php84 base-php85)
# the config check also builds the build stages and a module in each of them
if [[ "$1" == config ]]; then
    IMAGES+=("${E2E_IMAGE_BUILD}" "${E2E_IMAGE_BUILD_83}" "${E2E_IMAGE_BUILD_84}" "${E2E_IMAGE_BUILD_85}"
        "${E2E_IMAGE_MODULE}" "${E2E_IMAGE_MODULE_83}" "${E2E_IMAGE_MODULE_84}" "${E2E_IMAGE_MODULE_85}")
    SERVICES+=(base-build base-build-php83 base-build-php84 base-build-php85 module module-php83 module-php84 module-php85)
fi
finish() {
    local status=$?
    # the cleanup holds the lock: a second INT or TERM must not end it, so both are ignored until it is done
    trap '' INT TERM
    trap - EXIT
    if ! stack_image_rm "${IMAGES[@]}"; then
        echo "the images of this check could not be removed" >&2
        [[ ${status} -eq 0 ]] && status=1
    fi
    exit "${status}"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

STATUS=0
"${COMPOSE[@]}" build --quiet "${SERVICES[@]}" || STATUS=1
if [[ ${STATUS} -eq 0 ]]; then
    if [[ "$1" == image ]]; then
        bash tests/image-contract.sh "${E2E_IMAGE}" "${E2E_IMAGE_83}" "${E2E_IMAGE_84}" "${E2E_IMAGE_85}"
        STATUS=$?
    else
        # every contract runs, also after a red one, and any red one fails the check
        bash tests/config-contract.sh "${E2E_IMAGE}" || STATUS=1
        bash tests/module-contract.sh "${E2E_IMAGE}" || STATUS=1
        bash tests/build-contract.sh "${E2E_IMAGE_MODULE}" "${E2E_IMAGE_BUILD}" || STATUS=1
        bash tests/config-contract.sh "${E2E_IMAGE_83}" || STATUS=1
        bash tests/module-contract.sh "${E2E_IMAGE_83}" 8.3 || STATUS=1
        bash tests/build-contract.sh "${E2E_IMAGE_MODULE_83}" "${E2E_IMAGE_BUILD_83}" || STATUS=1
        bash tests/config-contract.sh "${E2E_IMAGE_84}" || STATUS=1
        bash tests/module-contract.sh "${E2E_IMAGE_84}" 8.4 || STATUS=1
        bash tests/build-contract.sh "${E2E_IMAGE_MODULE_84}" "${E2E_IMAGE_BUILD_84}" || STATUS=1
        bash tests/config-contract.sh "${E2E_IMAGE_85}" || STATUS=1
        bash tests/module-contract.sh "${E2E_IMAGE_85}" 8.5 || STATUS=1
        bash tests/build-contract.sh "${E2E_IMAGE_MODULE_85}" "${E2E_IMAGE_BUILD_85}" || STATUS=1
    fi
fi
exit "${STATUS}"
