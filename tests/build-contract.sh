#!/usr/bin/env bash
# Build contract: a module compiled in the build stage of mwaeckerlin/php-fpm
# loads in the runtime of the same PHP branch, with the libraries it links.
#
# IMAGE is an image built from tests/e2e/module/Dockerfile, the recipe of the
# README: xsl compiled in the build stage, then copied with its configuration
# and libraries into the runtime. php-fpm and the PHP CLI must list xsl, start
# without a warning, and the CLI must transform a document with it.
#
# BUILD_IMAGE is the build stage itself, where install-php-extensions compiles
# a PECL module with pecl: it must carry PEAR and pecl.
#
# Usage: tests/build-contract.sh IMAGE BUILD_IMAGE

set -uo pipefail
# the labels of every container this contract starts: the run of the machine queue and the checkout
OWNER="${E2E_OWNER:-$(printf '%s' "$(dirname "$(dirname "$(realpath "$0")")")" | sha256sum | cut -c1-8)}"
LABELS=(--label "claude.machine-run=${PACTA_LOCK_HOLDER_MACHINE:-}" --label "php-fpm.e2e-owner=${OWNER}")

IMAGE="${1:?usage: tests/build-contract.sh IMAGE BUILD_IMAGE}"
BUILD_IMAGE="${2:?usage: tests/build-contract.sh IMAGE BUILD_IMAGE}"
PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

echo "==> Build contract: ${IMAGE}, ${BUILD_IMAGE}"

# the official image ships PEAR up to PHP 8.5 only, so the build stage installs it where it is missing
name="pear_and_pecl_in_the_build_stage"
script='echo is_file("/usr/local/lib/php/PEAR.php") ? "PEAR" : "no PEAR", " ", is_executable("/usr/local/bin/pecl") ? "pecl" : "no pecl";'
if ! output=$(docker run --rm --pull=never "${LABELS[@]}" --user www-data --entrypoint /usr/local/bin/php "${BUILD_IMAGE}" -r "${script}" 2>&1); then
    _fail "${name}" "php failed in the build stage, its output does not count: ${output}"
elif [[ "${output}" == "PEAR pecl" ]]; then
    _pass "${name}"
else
    _fail "${name}" "expected «PEAR pecl», got: ${output}"
fi

for binary in /usr/sbin/php-fpm /usr/bin/php; do
    name="module_from_the_build_stage_loads_in_$(basename "${binary}")"
    # stderr too: PHP reports a module built for another PHP as a startup warning
    if ! output=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint "${binary}" "${IMAGE}" -m 2>&1); then
        _fail "${name}" "docker run of ${binary} -m failed, its output does not count: ${output}"
        continue
    fi
    if grep -q -i -E 'warning|unable to load|error' <<< "${output}"; then
        _fail "${name}" "${binary} reports a problem at start: $(grep -i -E 'warning|unable to load|error' <<< "${output}")"
    elif grep -q -x -i 'xsl' <<< "${output}"; then
        _pass "${name}"
    else
        _fail "${name}" "xsl is not loaded; loaded: $(echo ${output})"
    fi
done

name="module_from_the_build_stage_works"
script='$x = new DOMDocument(); $x->loadXML("<a>built</a>");
$s = new DOMDocument(); $s->loadXML("<xsl:stylesheet version=\"1.0\" xmlns:xsl=\"http://www.w3.org/1999/XSL/Transform\"><xsl:output method=\"text\"/><xsl:template match=\"/\">module <xsl:value-of select=\"a\"/></xsl:template></xsl:stylesheet>");
$p = new XSLTProcessor(); $p->importStylesheet($s); echo $p->transformToXML($x);'
if ! output=$(docker run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" -r "${script}" 2>&1); then
    _fail "${name}" "the transformation failed: ${output}"
elif [[ "${output}" == "module built" ]]; then
    _pass "${name}"
else
    _fail "${name}" "expected «module built», got: ${output}"
fi

echo ""
echo "==> Build contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
