# Bugs

## B5: PEAR missing on PHP 8.6 again

Fixed in 1.2.20. Since 2026-12-16, pear.php.net answers `https://pear.php.net/install-pear-nozlib.phar` with status 200 and an empty body, and its CDN keeps that answer for 90 days. The official image builds PHP 8.6 without PEAR, and 1.2.19 got PEAR only from `install-php-extensions`, which downloads that installer, runs the empty file without an error and goes on without `pear` and `pecl`. The modules of `PHP_MODULE_SOURCES` still compiled through `docker-php-ext-install`, but `/usr/local/lib/php/PEAR.php` was missing, and every build from 2026-12-17 on failed the config contract, so no image was published. The build stage now installs PEAR itself where the base image has no `pecl`, with the same installer from its source repository `pear/pearweb_phars`. It downloads the installer again, with growing waits, until it receives a phar, and the build fails when `pecl` does not run afterwards.

Regression: `tests/config-contract.sh` › include_path_finds_pear_in_cli and `tests/build-contract.sh` › pear_and_pecl_in_the_build_stage, which fail on the images of 1.2.19 built from `php:fpm-alpine`.

## B6: redis without compression on PHP 8.3 to 8.5

Fixed in 1.2.20. redis 6.4.0, released on PECL on 2026-12-22, asks one configure question more, for the serializer `phpser`. `install-php-extensions` answers it only when the release pecl.php.net names as stable is 6.4.0 or newer; pecl.php.net still names 6.3.0, while pecl installs the newest release, 6.4.0. The answers are read in order, so `phpser` got the `yes` meant for lz4, and configure stopped with `Cannot find php_phpser_api.h`. The build then took redis from the default branch of phpredis, which compiles without lzf, zstd and lz4. `PHP_MODULE_SOURCES` now names `redis-stable`, so `install-php-extensions` installs exactly the release whose questions it answers.

Regression: `tests/module-contract.sh` › redis_from_its_release, which fails on the images of 1.2.19 built from `php:8.3-fpm-alpine`, `php:8.4-fpm-alpine` and `php:8.5-fpm-alpine`.

## B3: PEAR.php not found on PHP 8.6

Fixed in 1.2.19. The official image builds PHP 8.6 without `--with-pear`, so its compiled include path is `.:` and `require 'PEAR.php'` fails, although `install-php-extensions` installs PEAR into `/usr/local/lib/php`. `php.ini` sets `include_path = ".:/usr/local/lib/php"` on every branch.

Regression: `tests/config-contract.sh`, `include_path_default_in_php_fpm` and `include_path_finds_pear_in_cli`, which failed on the image of 1.2.18 built from `php:fpm-alpine`.

## B4: mbstring missing on PHP 8.6

Fixed in 1.2.19. The official image passes `--enable-mbstring` up to PHP 8.5 only, so the image built on PHP 8.6 lacks the module. `mbstring` is in the default `PHP_MODULES`; on PHP 8.3 to 8.5 `install-php-extensions` skips it as already there.

Regression: `tests/module-contract.sh`, `modules_of_php-fpm` and `modules_of_php`, which expect `mbstring` from `tests/expected-modules.txt` on every branch.

## B2: No image on PHP 8.6, imagick and redis do not compile

Fixed in 1.2.18. The PECL releases of imagick and redis use `XtOffsetOf`, which PHP 8.6 removed, and redis also `zval_dtor`, so the builds of 1.2.16 and 1.2.17 stopped on `php:fpm-alpine`, as APCu 5.1.28 had stopped 1.2.15. Where a release does not compile, the module comes from the default branch of its source repository, named in `PHP_MODULE_SOURCES`: imagick fixed PHP 8.6 there in commit `b580a70`, phpredis builds PHP 8.6 in its CI since commit `83f2399`. pecl refuses the default branch of redis, because its GitHub archive lacks the submodule `liblzf`, and that of APCu, because of the version `5.1.29-dev`; both are compiled with `docker-php-ext-install`.

Regression: `tests/module-contract.sh`, `modules_of_php-fpm` and `modules_of_php` on the image built from `php:fpm-alpine`, which load `imagick`, `redis` and `apcu`.

## B1: The pipeline builds the image a second time

Fixed in 1.2.16. The npm script `test:image` ran `npm run build` before `tests/image-check.sh`. The reusable workflow builds the image in its step `build` and runs `npm test` afterwards, so the test step built the image once more. That build resolved the parent images again, and when one had been published in between, the cache missed and the whole image was built a second time.

`test:image` now runs `tests/image-check.sh` alone, which builds its own private test images.

Regression: `tests/pipeline-contract.sh`, `test_reads_built_image`.
