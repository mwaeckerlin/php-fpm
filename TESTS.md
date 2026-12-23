# Tests

Register of all tests, grouped by kind and sorted by the [FEATURES.md](FEATURES.md) number each test covers. `npm test` runs everything; the guard `tests/docs-contract.sh` fails when a feature has no test entry here or when any test carries a skip/xfail marker — tests are never skipped.

The e2e stack (`tests/e2e/`) runs this image **together with mwaeckerlin/nginx** and tests the real pairing — nginx is a sibling project and consumed as a prebuilt image (a locally built one takes precedence over the hub version). The nginx-only behaviour (static, SPA, languages, PHP optionality) is tested in the nginx project, which runs entirely without PHP. The test application under `tests/e2e/apps/php/` is copied into an image derived from the image of this run and into one derived from mwaeckerlin/nginx; nothing is mounted from the host.

## End-to-end

pytest runs against the real compose stack.

- **F1** `tests/e2e/test_php.py` › test_php_executes — a PHP script is executed and answers over the full nginx→FastCGI path.
- **F2** `tests/e2e/test_php.py` › test_front_controller_fallback — an unknown route reaches `index.php` with the original URI.
- **F2** `tests/e2e/test_php.py` › test_static_asset_in_php_app — a static asset is served by nginx, not routed through PHP.
- **F2** `tests/e2e/test_php.py` › test_missing_php_file_returns_404 — a PHP file that exists nowhere answers 404.
- **F4** `tests/e2e/test_php.py` › test_no_php_signature_header — no `X-Powered-By` in the response.
- **F5** `tests/e2e/test_php.py` › test_session_cookie_hardened — the session cookie carries `HttpOnly` and `SameSite=Lax`.
- **F6** `tests/e2e/test_php.py` › test_https_empty_on_plain_http — plain HTTP does not report HTTPS to the application.
- **F6** `tests/e2e/test_php.py` › test_https_on_with_forwarded_proto_https — a TLS terminating proxy sets `HTTPS=on`.
- **F6** `tests/e2e/test_php.py` › test_https_empty_with_forwarded_proto_http — a spoofed `X-Forwarded-Proto: http` cannot downgrade.

## Image contract

- **F1** `tests/module-contract.sh` › modules_of_php-fpm, modules_of_php — php-fpm and the PHP CLI load every module of `tests/expected-modules.txt`, the modules of the image built on `php:*-fpm-alpine`; a module marked `@8.5` there, such as `lexbor` and `uri`, is expected from PHP 8.5 on.
- **F1** `tests/config-contract.sh` › include_path_default_in_php_fpm, include_path_finds_pear_in_cli — `php-fpm -i` reports the include path `.:/usr/local/lib/php`, and the PHP CLI resolves `PEAR.php` to `/usr/local/lib/php/PEAR.php` (regression: pear.php.net served an empty PEAR installer, and PHP 8.6 lost PEAR; BUGS.md B5).
- **F1** `tests/module-contract.sh` › redis_from_its_release — on `mwaeckerlin/php-fpm:8.3`, `8.4` and `8.5`, where the PECL release of redis compiles, `php --ri redis` reports the compression `lzf, zstd, lz4` of that release, which the default branch of phpredis lacks (regression: redis 6.4.0 got a configure answer meant for another question and the build fell back to the default branch; BUGS.md B6).
- **F1** `tests/config-contract.sh` › module_imagick — the conditional imagick install step really ran.
- **F3** `tests/config-contract.sh` › display_errors_off, display_startup_errors_off — errors are never displayed to clients.
- **F5** `tests/config-contract.sh` › fatal_error_backtraces_locked — the pool locks `fatal_error_backtraces` off with `php_admin_flag`.
- **F5** `tests/config-contract.sh` › session_upload_progress_locked, session_upload_progress_off — `php-fpm -i` reports `session.upload_progress.enabled` as Off, and the pool locks it with `php_admin_flag`.
- **F3** `tests/config-contract.sh` › log_errors_on — errors still reach the container log.
- **F10** `tests/config-contract.sh` › php_limits_default, php_limits_from_environment, max_children_default, max_children_from_environment, opcache_default, opcache_from_environment — `php-fpm -i` and `php-fpm -tt` report the defaults, and the values passed with `-e` replace them.
- **F9** `tests/config-contract.sh` › unhealthy_without_php_fpm, healthy_with_php_fpm, healthcheck_declared — `health.php` fails without a running php-fpm, gets `pong` from the running one, and the image declares it as `HEALTHCHECK`.
- **F7** `tests/config-contract.sh` › shell_functions_disabled_in_php_fpm, shell_functions_disabled_in_cli_proc_open_kept — `php-fpm -i` lists `exec,shell_exec,system,passthru` in `disable_functions`, and the PHP CLI sees those four as missing and `proc_open` as present.
- **F7** `tests/image-contract.sh` › no sh, no bash, no busybox, no perl — the shipped image is headless.
- **F11** `tests/image-contract.sh`, `tests/config-contract.sh` and `tests/module-contract.sh` run every check above also against `mwaeckerlin/php-fpm:8.3`, `mwaeckerlin/php-fpm:8.4` and `mwaeckerlin/php-fpm:8.5`.
- **F11** `tests/module-contract.sh` › php_branch_of_php-fpm, php_branch_of_php: php-fpm and the PHP CLI of `mwaeckerlin/php-fpm:8.3` report PHP 8.3, those of `mwaeckerlin/php-fpm:8.4` PHP 8.4, those of `mwaeckerlin/php-fpm:8.5` PHP 8.5.
- **F1** `tests/module-contract.sh` › modules_of_php-fpm, modules_of_php: `mwaeckerlin/php-fpm`, built on `php:fpm-alpine`, loads `apcu`, `imagick`, `redis` and `gettext` (regression: `php:fpm-alpine` moved to PHP 8.6, the releases of apcu 5.1.28 and imagick did not compile, and no image was published from 2026-11-19 on; BUGS.md B2).
- **F13** `tests/build-contract.sh` › module_from_the_build_stage_loads_in_php-fpm, module_from_the_build_stage_loads_in_php, module_from_the_build_stage_works — `tests/e2e/module/Dockerfile`, the recipe of the README, compiles `xsl` in the build stage and copies it with its configuration and libraries into the runtime; php-fpm and the PHP CLI list `xsl` and report no warning at start, and the CLI transforms a document with it. Run by `tests/image-check.sh config` for `latest`, `8.3`, `8.4` and `8.5`; a build stage of another PHP branch than the runtime turns it red.
- **F13** `tests/build-contract.sh` › pear_and_pecl_in_the_build_stage — the build tags `build`, `8.3-build`, `8.4-build` and `8.5-build` carry `/usr/local/lib/php/PEAR.php` and an executable `/usr/local/bin/pecl`, which `install-php-extensions` needs for a PECL module (regression: the build tag of PHP 8.6 lost PEAR and `pecl`; BUGS.md B5).
- **F11** `tests/config-contract.sh` › fatal_error_backtraces_locked, pool_settings_known: from PHP 8.5 on the pool locks `fatal_error_backtraces` off, on PHP 8.3 and 8.4 the setting does not exist and the pool does not name it; the start log of php-fpm carries no «Unable to set».

## Compose contract

- **F12** `tests/compose-contract.sh` › docker-compose_ports_bind_address, readme_example_ports_bind_address, selftest_fixed_address_detected — every port published in `docker-compose.yml` and in the YAML examples of the README starts with `${BIND_ADDRESS:+${BIND_ADDRESS:-}:}`, and an entry without it or with a fixed default address is detected.
- **F12** `tests/compose-contract.sh` › docker-compose_rendered_every_address, docker-compose_renders_without_warning, docker-compose_rendered_bind_address — `docker compose config` renders without a warning, and it renders every port of `docker-compose.yml` without a host address when `BIND_ADDRESS` is unset or empty, which Docker publishes on every IPv4 and IPv6 address, and with exactly the address that `BIND_ADDRESS` names when it is set.

## Workflow contract

- **F8** `tests/pipeline-contract.sh` › test_reads_built_image — no npm script named `test` or `test:*`, no pre or post script and no script they call with `npm run` builds an image, so the test step of the pipeline tests the image of its build step (regression: `npm run build` inside `test:image` built the image a second time and resolved its parent images again).
- **F8** `tests/workflow-contract.sh` of `mwaeckerlin/scratch` — the reusable workflow selects exactly the images a repository publishes; this repository calls it from `.github/workflows/docker.yml`.
