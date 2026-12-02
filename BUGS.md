# Bugs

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
