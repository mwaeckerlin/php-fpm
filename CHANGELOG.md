# Changelog

- 2026-12-23 **1.2.20**
    - `require 'PEAR.php'` works on PHP 8.6 again, and the build tag `build` carries `pecl` again: pear.php.net serves an empty PEAR installer, so the build installs PEAR from the source repository of that installer; from 2026-12-17 on no image was published
    - redis on PHP 8.3, 8.4 and 8.5 comes from its PECL release again, with lzf, zstd and lz4 compression: redis 6.4.0 asks a configure question that `install-php-extensions` answers only for the release PECL names as stable, so the build installs that release

- 2026-12-02 **1.2.19**
    - `require 'PEAR.php'` works on PHP 8.6 too: the official image builds PHP 8.6 without PEAR and its include path is only `.`, so `php.ini` sets `.:/usr/local/lib/php`, where `install-php-extensions` puts PEAR; on PHP 8.3 to 8.5 this is the default it replaces
    - The module `mbstring` is in the default set: the official image compiles it in up to PHP 8.5 only, so PHP 8.6 would have lost it

- 2026-12-02 **1.2.18**
    - The image is published on PHP 8.6: the PECL release of redis does not compile with PHP 8.6 either, and pecl refuses its default branch, whose archive lacks the submodule `liblzf`, so the build compiles that branch with `docker-php-ext-install`, as for APCu; APCu, imagick and redis all stand in `PHP_MODULE_SOURCES`, with a configure option after a colon

- 2026-12-02 **1.2.17**
    - The PECL release of imagick does not compile with PHP 8.6 either and stopped the build of 1.2.16, so imagick and redis come from the default branch of their source repositories where their release does not compile, like APCu; the build argument `PHP_MODULE_SOURCES` names these sources

- 2026-12-02 **1.2.16**
    - `npm test` no longer builds the product image before its checks, which build their own private test image; the extra build resolved the parent images again and could build the whole image a second time in the pipeline
    - `latest` is built on `php:fpm-alpine` again, PHP 8.6: APCu comes from its PECL release, or from the default branch of its source repository where the release does not compile, as 5.1.28 with PHP 8.6
    - `mwaeckerlin/php-fpm:8.5` is published from `php:8.5-fpm-alpine`, for applications and modules that do not run on PHP 8.6 yet
    - Each runtime tag has a build tag from the same build, `build`, `8.5-build`, `8.4-build` and `8.3-build`: the PHP stage with the modules of the runtime, `install-php-extensions`, `phpize` and the headers, so a derived image compiles a module with `FROM mwaeckerlin/php-fpm:build` and names no PHP version
    - `npm test` no longer builds the product image before its checks, which build their own private test images; the extra build resolved the parent images again and could build the whole image a second time in the pipeline
    - Publication diagrams show the run-specific architecture tags and explain that these staging tags remain in the registry. Runtime tags keep their existing names.
    - The guide separates runtime settings, PHP versions, module selection and development, and explains the nginx and PHP-FPM pairing.
    - The WordPress Compose example declares its database network and connects the PHP service to it.

- 2026-11-27 **1.2.15**
    - `latest` is built on PHP 8.5 from `php:8.5-fpm-alpine`: `php:fpm-alpine` moved to PHP 8.6 on 2026-11-19, and apcu 5.1.28, its latest release, does not compile with PHP 8.6, so no image was published since; `latest` goes back to `php:fpm-alpine` once apcu has a release for PHP 8.6
    - The module `gettext` is in the default set, so an image built on this one, such as `mwaeckerlin/lam`, no longer compiles it against another PHP
    - ARCHITECTURE.md describes how the image is built, configured, run and published, with its diagrams
    - PHP searches included files in `/usr/local/lib/php`, the default of the official image, where PEAR lies; the configuration had named `/usr/share/php7`, which the image does not have, so `require 'PEAR.php'` failed
    - The example stack and the end to end suite copy their PHP files into images derived from this one and from mwaeckerlin/nginx instead of mounting them from the host, so the tests run the file layout of a real application image
    - `BIND_ADDRESS` limits the port that the example stack and the examples of the README publish to one address of the host, `127.0.0.1` for the local machine alone; without it the port stays on every address, IPv4 and IPv6, as before
    - The WordPress examples of the README match the published images: the nginx image names its PHP-FPM service in `PHP_FPM_HOST`, and the PHP-FPM image sets no database password and no key or salt

- 2026-10-31 **1.2.14**
    - `mwaeckerlin/php-fpm:8.3` and `mwaeckerlin/php-fpm:8.4` are published: the test of 1.2.13 expected the modules `lexbor` and `uri`, which PHP carries from 8.5 on only, and stopped every image of that version before publication

- 2026-10-31 **1.2.13**
    - The image is also published on the older PHP branches that still get security fixes: `mwaeckerlin/php-fpm:8.4` with PHP 8.4 and `mwaeckerlin/php-fpm:8.3` with PHP 8.3, both on the releases of 21 October 2026 that fix CVE-2026-109618 and CVE-2026-109619, for applications that do not run on PHP 8.5 yet

- 2026-10-23 **1.2.12**
    - PHP reports `exec`, `shell_exec`, `system` and `passthru` as disabled: the image has no shell, so they could never run a command, and an application that checks `function_exists()` now takes its own way; `proc_open` stays available. Whoever calls these four without checking gets an error from PHP instead of a failed fork
    - The config contract no longer fails at random: checks that piped the output of `php-fpm -tt` into `grep -q` failed whenever `grep` stopped reading first and php-fpm died on the closed pipe; it happened once on arm64

- 2026-10-23 **1.2.11**
    - The module `redis` is in the default set; Nextcloud uses it for file locking and the distributed cache
    - The memory of OPcache is set by `OPCACHE_MEMORY_CONSUMPTION` (default `128`) and `OPCACHE_INTERNED_STRINGS_BUFFER` (default `32`, before PHP's own `8`, below which Nextcloud warns)
    - Session upload progress and fatal error backtraces stay off for good; the release PHP 8.5.12 is reported to be still open to upload-progress key injection

- 2026-10-22 **1.2.10**
    - The PHP limits and the number of PHP processes are environment variables: `MEMORY_LIMIT`, `UPLOAD_MAX_FILESIZE`, `POST_MAX_SIZE`, `MAX_FILE_UPLOADS`, `MAX_EXECUTION_TIME`, `MAX_INPUT_TIME`, `MAX_CHILDREN`, with the values of before as defaults; a derived image no longer has to replace `php.ini`

- 2026-10-21 **1.2.9**
    - The modules `pcntl` and `bz2` are back in the default set; Nextcloud recommends both, `occ` uses `pcntl` for signals and the app updates use `bz2` to unpack. `pcntl` had been missing since 2018
    - The image reports its health to Docker: `HEALTHCHECK` runs `/usr/local/bin/health.php`, which asks the ping page `/ping` of php-fpm over FastCGI; the client `/usr/local/bin/fastcgi.php` is there for derived images too

- 2026-10-21 **1.2.8**
    - Every build takes the latest release of `install-php-extensions` instead of a fixed version with a fixed checksum

- 2026-10-21 **1.2.7**
    - The build tries the PHP modules up to ten times: pecl.php.net answered the download of apcu with 504 Gateway Timeout on the day of the PHP security release, and the whole build stopped

- 2026-10-21 **1.2.6**
    - PHP comes from the official image `php:fpm-alpine` instead of the PHP packages of Alpine: a PHP security release reaches the image within hours, where the Alpine packages took up to a day; every module is compiled against that PHP, and all modules of 1.2.5 load
    - The image carries the PHP CLI at `/usr/bin/php`, with the same modules and configuration as php-fpm; images built on it no longer copy a CLI of their own
    - `PHP_MODULES` names PHP modules as `install-php-extensions` knows them instead of Alpine packages; `PHP_IMAGE` selects another PHP branch

- 2026-10-21 **1.2.5**
    - Fatal error backtraces are off, locked in the pool: the advisory of CVE-2026-109619 names them as the producer of the confirmed remote code execution on PHP 8.5; the only complete fix is PHP 8.5.12

- 2026-10-21 **1.2.4**
    - Session upload progress is off, the mitigation named with the leaked details of the remote code execution announced as CVE-2026-109618 and CVE-2026-109619, locked in the pool so a `.user.ini` cannot switch it on again, until the fixed PHP release reaches the Alpine packages

- 2026-09-26 **1.2.3**
    - The test suite installs its Python packages without a warning

- 2026-09-26 **1.2.2**
    - The image is published for amd64 and arm64 under one tag, built and published automatically on every change and every week

- 2026-07-27 **1.2.1**
    - New end to end test suite runs the image together with mwaeckerlin/nginx and verifies the complete pairing without any extra configuration: PHP execution, front controller routing, HTTPS signalling from the proxy, hidden PHP signature and hardened session cookies
        - these combination tests moved here from the nginx project, whose suite now runs entirely without PHP
    - Feature and test registers added (FEATURES.md, TESTS.md) with an automatic guard: every feature must have a test, and no test may be skipped

- 2026-07-17 **1.2.0**
    - Error messages are never delivered to the client anymore, only written to the container log — previously the image showed PHP errors including paths and internals in the browser (information leak); applications can no longer re-enable this by accident
        - automatically safeguarded by a new configuration contract test
    - PHP no longer reveals itself in the HTTP header (signature disabled)
    - Sessions hardened out of the box: session fixation protection active, session cookie inaccessible to JavaScript and only sent on same-site navigation
    - The process refuses to start as root — the image always runs as an unprivileged user
    - Documentation added: deliberate security trade-offs (visible environment variables, large upload limits, internal port) are now described with rationale
    - README states the role explicitly: runtime image for the final build stage, never a build image

- 2026-07-14 **1.1.0**
    - The shipped image is now automatically verified to contain no shell and no scripting language — an attacker who reaches code execution in the container finds no tool to pivot with

- 2026-07-09 **1.0.1**
    - Fix TLS certificate verification. The image now ships OpenSSL's default CA file (/etc/ssl/cert.pem), which was dropped by the selective copy into the final scratch image — only /etc/ssl/certs was included, but not the cert.pem entry point OpenSSL reads by default. As a result any PHP connection with verify_peer failed with "unknown ca" (e.g. IMAP/SMTP over TLS in webmail). Derived images (rainloop/SnappyMail, postfixadmin) need a rebuild to pick this up.
