#!/usr/bin/env bash
# Config contract: the shipped image must be production-safe.
#
# A production php-fpm must never display errors to clients (information
# leak: paths, stack context, configuration details) and the default module
# set must actually be present — a silently skipped install step would ship
# a crippled image.
#
# The checks run the shipped binary itself instead of inspecting files:
#   php-fpm -tt  dumps the effective pool configuration,
#   php-fpm -m   lists the compiled-in and loaded modules.
# `--pull=never` keeps docker from silently pulling a stale image from the
# registry when the local build is missing; that would test the wrong artefact.
#
# Usage: tests/config-contract.sh IMAGE

set -uo pipefail

# the labels of every container this contract starts: the run of the machine queue and the checkout
OWNER="${E2E_OWNER:-$(printf '%s' "$(dirname "$(dirname "$(realpath "$0")")")" | sha256sum | cut -c1-8)}"
# every container of this invocation carries a label of its own, so a container the daemon created whose answer never
# arrived is found again by the label; the label of another invocation of this checkout is never swept
INVOCATION="${OWNER}-$$-$(date +%s%N)"
LABELS=(--label "claude.machine-run=${PACTA_LOCK_HOLDER_MACHINE:-}" --label "php-fpm.e2e-owner=${OWNER}" --label "php-fpm.invocation=${INVOCATION}")

IMAGE="${1:?usage: tests/config-contract.sh IMAGE}"

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

# the containers this contract started and has not removed yet, by their ids: an id stays in the list until its removal
# has succeeded
CONTAINERS=()
CONTAINER=""
_forget() {
    local kept=() id
    for id in "${CONTAINERS[@]}"; do
        [[ "${id}" == "$1" ]] || kept+=("${id}")
    done
    CONTAINERS=("${kept[@]}")
}
# removes the containers of the list and the ones the daemon lists under the label of this invocation; a listing or a
# removal that fails is reported and fails the call
_remove_all() {
    local listed id seen=" " remaining=() status=0
    if ! listed=$(docker ps -a --quiet --no-trunc --filter "label=php-fpm.invocation=${INVOCATION}" --filter "label=php-fpm.e2e-owner=${OWNER}"); then
        echo "the containers of this invocation could not be listed" >&2
        status=1
        listed=""
    fi
    for id in "${CONTAINERS[@]}" ${listed}; do
        [[ -n "${id}" && "${seen}" != *" ${id} "* ]] || continue
        seen+="${id} "
        if ! docker rm -f "${id}" > /dev/null 2>&1; then
            echo "the container ${id} could not be removed" >&2
            remaining+=("${id}")
            status=1
        fi
    done
    CONTAINERS=("${remaining[@]}")
    return "${status}"
}

# _produce <variable> <name> <docker arguments>: the output of a docker call that succeeded goes into <variable>; a
# call that fails leaves <variable> empty and fails <name>, so the text of a failed producer never counts
_produce() {
    local variable="$1" name="$2" output
    shift 2
    if output=$(docker "$@" 2>&1); then
        printf -v "${variable}" '%s' "${output}"
    else
        printf -v "${variable}" '%s' ""
        _fail "${IMAGE}_${name}_produced" "docker $1 failed, its output does not count: ${output}"
    fi
}

# the id that `docker run -d` printed last, left in CONTAINER_ID; every later
# call names this id, never a name another container may hold
_created_id() {
    local last="${1##*$'\n'}"
    [[ "${last}" =~ ^[0-9a-f]{64}$ ]] && CONTAINER_ID="${last}" || CONTAINER_ID=""
    [[ -n "${CONTAINER_ID}" ]]
}

# a container that cannot be removed fails the test: it would stay behind
_remove_container() {
    local id="$1" test_name="$2" output
    if ! output=$(docker rm -f "${id}" 2>&1); then
        _fail "${test_name}_container_removed" "container ${id} could not be removed: ${output}"
        return 1
    fi
    _forget "${id}"
    CONTAINER=""
    return 0
}

# the last call, also after an interrupt: the container of this contract is removed by its id,
# and a removal that fails turns a green run red
finish() {
    local status=$?
    # the cleanup holds the lock: a second INT or TERM must not end it, so both are ignored until it is done
    trap '' INT TERM
    trap - EXIT
    if ! _remove_all; then
        [[ ${status} -eq 0 ]] && status=1
    fi
    exit "${status}"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "==> Config contract: production-safe php-fpm"

if ! docker image inspect "${IMAGE}" > /dev/null 2>&1; then
    _fail "${IMAGE}_image_exists" "image not built — run 'npm run build' first"
else
    _produce CONFIG pool_configuration run --rm --pull=never "${LABELS[@]}" "${IMAGE}" -tt

    # display_errors must be forced off for every pool (php_admin_flag, so an
    # application cannot re-enable it); errors still go to stderr via log_errors.
    if grep -Eq 'display_errors\] = (on|yes|1)' <<<"${CONFIG}"; then
        _fail "${IMAGE}_display_errors_off" "pool forces display_errors on — errors would be shown to clients"
    else
        _pass "${IMAGE}_display_errors_off"
    fi
    if grep -Eq 'display_startup_errors\] = (on|yes|1)' <<<"${CONFIG}"; then
        _fail "${IMAGE}_display_startup_errors_off" "pool forces display_startup_errors on"
    else
        _pass "${IMAGE}_display_startup_errors_off"
    fi

    # errors must still be logged (observability must not be lost by the fix)
    if grep -Eq 'log_errors\] = (on|yes|1)' <<<"${CONFIG}"; then
        _pass "${IMAGE}_log_errors_on"
    else
        _fail "${IMAGE}_log_errors_on" "pool does not log errors to stderr"
    fi

    # CVE-2026-109619; PHP before 8.5 has no fatal_error_backtraces and writes none
    _produce BACKTRACES fatal_error_backtraces run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" -r 'echo ini_get("fatal_error_backtraces") === false ? "absent" : "present";'
    if [[ "${BACKTRACES}" == absent ]] && ! grep -q 'fatal_error_backtraces' <<<"${CONFIG}"; then
        _pass "${IMAGE}_fatal_error_backtraces_locked (PHP without the setting)"
    elif [[ "${BACKTRACES}" == present ]] && grep -Eq 'fatal_error_backtraces\] = (off|no|0)' <<<"${CONFIG}"; then
        _pass "${IMAGE}_fatal_error_backtraces_locked"
    else
        _fail "${IMAGE}_fatal_error_backtraces_locked" "the pool does not lock fatal_error_backtraces off"
    fi
    if grep -Eq 'session\.upload_progress\.enabled\] = (off|no|0)' <<<"${CONFIG}"; then
        _pass "${IMAGE}_session_upload_progress_locked"
    else
        _fail "${IMAGE}_session_upload_progress_locked" "the pool does not lock session.upload_progress.enabled off"
    fi
    _produce INFO php_info run --rm --pull=never "${LABELS[@]}" "${IMAGE}" -i
    if grep -Eiq 'session\.upload_progress\.enabled( => |</td><td class="v">)(Off|0)' <<<"${INFO}"; then
        _pass "${IMAGE}_session_upload_progress_off"
    else
        _fail "${IMAGE}_session_upload_progress_off" "$(grep -i 'session.upload_progress.enabled' <<<"${INFO}" || echo 'setting not reported')"
    fi

    # the image has no shell, so a caller must see these functions as unavailable and take its own way
    if grep -q '^disable_functions => exec,shell_exec,system,passthru' <<<"${INFO}"; then
        _pass "${IMAGE}_shell_functions_disabled_in_php_fpm"
    else
        _fail "${IMAGE}_shell_functions_disabled_in_php_fpm" "$(grep '^disable_functions' <<<"${INFO}" || echo 'setting not reported')"
    fi
    _produce CLI cli_functions run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" -r 'foreach (["exec", "shell_exec", "system", "passthru", "proc_open"] as $f) echo $f, "=", function_exists($f) ? "on" : "off", "\n";'
    if [[ "${CLI}" == $'exec=off\nshell_exec=off\nsystem=off\npassthru=off\nproc_open=on' ]]; then
        _pass "${IMAGE}_shell_functions_disabled_in_cli_proc_open_kept"
    else
        _fail "${IMAGE}_shell_functions_disabled_in_cli_proc_open_kept" "$(echo ${CLI})"
    fi

    # include_path is the compiled default of the official image, where PEAR lies
    if grep -q '^include_path => \.:/usr/local/lib/php => ' <<<"${INFO}"; then
        _pass "${IMAGE}_include_path_default_in_php_fpm"
    else
        _fail "${IMAGE}_include_path_default_in_php_fpm" "$(grep '^include_path' <<<"${INFO}" || echo 'setting not reported')"
    fi
    _produce PEAR pear_path run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" -r 'echo stream_resolve_include_path("PEAR.php") ?: "not found";'
    if [[ "${PEAR}" == "/usr/local/lib/php/PEAR.php" ]]; then
        _pass "${IMAGE}_include_path_finds_pear_in_cli"
    else
        _fail "${IMAGE}_include_path_finds_pear_in_cli" "PEAR.php resolves to: ${PEAR}"
    fi

    # the default module set includes php-imagick; its pecl loader is installed
    # by a conditional Dockerfile step — if that step is silently skipped, the
    # module is missing even though the package list requests it.
    _produce MODULES modules run --rm --pull=never "${LABELS[@]}" "${IMAGE}" -m
    if grep -qi '^imagick$' <<<"${MODULES}"; then
        _pass "${IMAGE}_module_imagick"
    else
        _fail "${IMAGE}_module_imagick" "imagick module missing — conditional install step did not run"
    fi

    # php-fpm -i reports the values the FastCGI SAPI uses; the CLI forces its own time limits
    _limits() {
        local text
        text=$(docker run --rm --pull=never "${LABELS[@]}" "$@" "${IMAGE}" -i 2>&1) || return 1
        sed -n -E 's/^(memory_limit|upload_max_filesize|post_max_size|max_file_uploads|max_execution_time|max_input_time) => ([^ ]+) => .*/\1=\2/p' <<< "${text}"
    }
    EXPECTED=$'max_execution_time=30\nmax_file_uploads=1000\nmax_input_time=60\nmemory_limit=512M\npost_max_size=100G\nupload_max_filesize=10G'
    DEFAULTS=$(_limits) || _fail "${IMAGE}_php_limits_default_produced" "php-fpm -i failed, its output does not count"
    if [[ "${DEFAULTS}" == "${EXPECTED}" ]]; then
        _pass "${IMAGE}_php_limits_default"
    else
        _fail "${IMAGE}_php_limits_default" "$(echo ${DEFAULTS})"
    fi
    EXPECTED=$'max_execution_time=11\nmax_file_uploads=7\nmax_input_time=12\nmemory_limit=256M\npost_max_size=3G\nupload_max_filesize=2G'
    SET=$(_limits -e MEMORY_LIMIT=256M -e UPLOAD_MAX_FILESIZE=2G -e POST_MAX_SIZE=3G \
        -e MAX_FILE_UPLOADS=7 -e MAX_EXECUTION_TIME=11 -e MAX_INPUT_TIME=12) \
        || _fail "${IMAGE}_php_limits_from_environment_produced" "php-fpm -i failed, its output does not count"
    if [[ "${SET}" == "${EXPECTED}" ]]; then
        _pass "${IMAGE}_php_limits_from_environment"
    else
        _fail "${IMAGE}_php_limits_from_environment" "$(echo ${SET})"
    fi
    _opcache() {
        local text
        text=$(docker run --rm --pull=never "${LABELS[@]}" "$@" "${IMAGE}" -i 2>&1) || return 1
        sed -n -E 's/^(opcache\.memory_consumption|opcache\.interned_strings_buffer) => ([^ ]+) => .*/\1=\2/p' <<< "${text}"
    }
    EXPECTED=$'opcache.interned_strings_buffer=32\nopcache.memory_consumption=128'
    DEFAULTS=$(_opcache) || _fail "${IMAGE}_opcache_default_produced" "php-fpm -i failed, its output does not count"
    if [[ "${DEFAULTS}" == "${EXPECTED}" ]]; then
        _pass "${IMAGE}_opcache_default"
    else
        _fail "${IMAGE}_opcache_default" "$(echo ${DEFAULTS})"
    fi
    EXPECTED=$'opcache.interned_strings_buffer=64\nopcache.memory_consumption=256'
    SET=$(_opcache -e OPCACHE_INTERNED_STRINGS_BUFFER=64 -e OPCACHE_MEMORY_CONSUMPTION=256) \
        || _fail "${IMAGE}_opcache_from_environment_produced" "php-fpm -i failed, its output does not count"
    if [[ "${SET}" == "${EXPECTED}" ]]; then
        _pass "${IMAGE}_opcache_from_environment"
    else
        _fail "${IMAGE}_opcache_from_environment" "$(echo ${SET})"
    fi

    # grep reads the whole output: grep -q stops at the first match, php-fpm then dies on SIGPIPE and pipefail fails the check
    if grep -q 'pm.max_children = 50$' <<<"${CONFIG}"; then
        _pass "${IMAGE}_max_children_default"
    else
        _fail "${IMAGE}_max_children_default" "pm.max_children is not 50"
    fi
    _produce SET_CONFIG pool_configuration_with_max_children run --rm --pull=never "${LABELS[@]}" -e MAX_CHILDREN=9 "${IMAGE}" -tt
    if grep -q 'pm.max_children = 9$' <<<"${SET_CONFIG}"; then
        _pass "${IMAGE}_max_children_from_environment"
    else
        _fail "${IMAGE}_max_children_from_environment" "MAX_CHILDREN=9 does not reach pm.max_children"
    fi

    # health.php ends with 0 when php-fpm answers pong and with 1 when it does not; every other status comes from docker
    # or from PHP itself and shows nothing about the health of php-fpm
    docker run --rm --pull=never "${LABELS[@]}" --entrypoint /usr/bin/php "${IMAGE}" /usr/local/bin/health.php > /dev/null 2>&1
    HEALTH_STATUS=$?
    case "${HEALTH_STATUS}" in
        0) _fail "${IMAGE}_unhealthy_without_php_fpm" "health.php reports healthy although php-fpm does not run" ;;
        1) _pass "${IMAGE}_unhealthy_without_php_fpm" ;;
        *) _fail "${IMAGE}_unhealthy_without_php_fpm" "the call ended with status ${HEALTH_STATUS}, not with the 1 of health.php, so it shows nothing about php-fpm" ;;
    esac
    if ! STARTED=$(docker run -d --pull=never "${LABELS[@]}" "${IMAGE}" 2>&1) || ! _created_id "${STARTED}"; then
        _fail "${IMAGE}_pool_settings_known" "the container could not be started: ${STARTED}"
        _fail "${IMAGE}_healthy_with_php_fpm" "the container could not be started: ${STARTED}"
    else
        CONTAINER="${CONTAINER_ID}"
        CONTAINERS+=("${CONTAINER}")
        HEALTHY=no
        for attempt in 1 2 3 4 5 6 7 8 9 10; do
            if docker exec "${CONTAINER}" /usr/bin/php /usr/local/bin/health.php > /dev/null 2>&1; then
                HEALTHY=yes
                break
            fi
            sleep 1
        done
        # php-fpm logs «Unable to set php_admin_value» for a pool setting its PHP does not know
        STARTLOG_READ=yes
        STARTLOG=$(docker logs "${CONTAINER}" 2>&1) || STARTLOG_READ=no
        _remove_container "${CONTAINER}" "${IMAGE}_health"
        if [[ "${STARTLOG_READ}" == no ]]; then
            _fail "${IMAGE}_pool_settings_known" "the log of the container could not be read: ${STARTLOG}"
        elif grep -q 'Unable to set' <<<"${STARTLOG}"; then
            _fail "${IMAGE}_pool_settings_known" "$(grep 'Unable to set' <<<"${STARTLOG}" | tr '\n' ' ')"
        else
            _pass "${IMAGE}_pool_settings_known"
        fi
        if [[ "${HEALTHY}" == yes ]]; then
            _pass "${IMAGE}_healthy_with_php_fpm"
        else
            _fail "${IMAGE}_healthy_with_php_fpm" "health.php got no pong from the running php-fpm"
        fi
    fi
    if docker image inspect --format '{{json .Config.Healthcheck.Test}}' "${IMAGE}" | grep -q 'health.php'; then
        _pass "${IMAGE}_healthcheck_declared"
    else
        _fail "${IMAGE}_healthcheck_declared" "the image declares no HEALTHCHECK with health.php"
    fi
fi

echo ""
echo "==> Config contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
