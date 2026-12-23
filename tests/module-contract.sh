#!/usr/bin/env bash
# Module contract: php-fpm and the PHP CLI load every module of
# tests/expected-modules.txt.
#
# With a PHP branch such as 8.4, it also checks that php-fpm and the PHP CLI
# run exactly that branch, which the tag of the image promises, and that redis
# comes from its PECL release.
#
# Usage: tests/module-contract.sh IMAGE [PHP_BRANCH]

set -uo pipefail
# the labels of every container this contract starts: the run of the machine queue and the checkout
OWNER="${E2E_OWNER:-$(printf '%s' "$(dirname "$(dirname "$(realpath "$0")")")" | sha256sum | cut -c1-8)}"
LABELS=(--label "claude.machine-run=${PACTA_LOCK_HOLDER_MACHINE:-}" --label "php-fpm.e2e-owner=${OWNER}")
cd "$(dirname "$0")/.."

IMAGE="${1:?usage: tests/module-contract.sh IMAGE [PHP_BRANCH]}"
BRANCH="${2:-}"
PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

# the modules of a binary; the output of a call that failed is no list of modules, so the call fails
_modules() {
    local text
    text=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint "$1" "${IMAGE}" -m 2>&1) || return 1
    grep -v -E '^\[|^$' <<< "${text}" | tr '[:upper:]' '[:lower:]' | sort -u
}

echo "==> Module contract: ${IMAGE}"
echo "        PHP in the image: $(docker run --rm --pull=never "${LABELS[@]}" "${IMAGE}" -v 2>&1 | head -n 1)"

# a module written as name@8.5 is part of PHP from that branch on
if ! php_branch=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;' 2>&1); then
    _fail "php_branch_of_the_image_produced" "docker run of php failed, its output does not count: ${php_branch}"
    php_branch=""
fi
expected=$(grep -v -E '^#|^$' tests/expected-modules.txt | while IFS= read -r line; do
    module="${line%@*}"
    since="${line#"${module}"}"
    since="${since#@}"
    if [[ -z "${since}" || "$(printf '%s\n' "${since}" "${php_branch}" | sort -V | head -n 1)" == "${since}" ]]; then
        printf '%s\n' "${module}"
    fi
done | tr '[:upper:]' '[:lower:]' | sort -u)

for binary in /usr/sbin/php-fpm /usr/bin/php; do
    name="modules_of_$(basename "${binary}")"
    if ! loaded=$(_modules "${binary}"); then
        _fail "${name}_produced" "docker run of ${binary} -m failed, its output does not count"
        loaded=""
    fi
    missing=$(printf '%s\n' "${expected}" | comm -23 - <(printf '%s\n' "${loaded}"))
    echo "        loaded by ${binary}: $(echo ${loaded})"
    if [[ -z "${missing}" && -n "${loaded}" ]]; then
        _pass "${name}"
    else
        _fail "${name}" "missing: $(echo ${missing}); loaded: $(echo ${loaded})"
    fi
    if [[ -n "${BRANCH}" ]]; then
        if version=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint "${binary}" "${IMAGE}" -v 2>&1); then
            version=$(head -n 1 <<< "${version}")
        else
            _fail "php_branch_of_$(basename "${binary}")_produced" "docker run of ${binary} -v failed, its output does not count: ${version}"
            version="no version: the call failed"
        fi
        if [[ "${version}" == "PHP ${BRANCH}."* ]]; then
            _pass "php_branch_of_$(basename "${binary}") (${BRANCH})"
        else
            _fail "php_branch_of_$(basename "${binary}")" "expected PHP ${BRANCH}, got: ${version}"
        fi
    fi
done

# the PECL release of redis compiles on the older PHP branches, and install-php-extensions builds it with lzf, zstd
# and lz4; the default branch, the fallback where the release does not compile, comes without them
if [[ -n "${BRANCH}" ]]; then
    name="redis_from_its_release"
    if ! info=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" --ri redis 2>&1); then
        _fail "${name}" "php --ri redis failed, its output does not count: ${info}"
    elif compression=$(grep '^Available compression =>' <<< "${info}") \
        && grep -qw lzf <<< "${compression}" && grep -qw zstd <<< "${compression}" && grep -qw lz4 <<< "${compression}"; then
        _pass "${name} (${BRANCH})"
    else
        _fail "${name}" "$(grep -e '^Redis Version' -e '^Available compression' <<< "${info}" | tr '\n' ' ')"
    fi
fi

echo ""
echo "==> Module contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
