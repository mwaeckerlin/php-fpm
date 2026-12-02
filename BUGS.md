# Bugs

## B2: No image on PHP 8.6, imagick does not compile

Fixed in 1.2.17. The PECL release of imagick uses `XtOffsetOf`, which PHP 8.6 removed, so the build of 1.2.16 stopped at imagick on `php:fpm-alpine`, as APCu 5.1.28 had stopped 1.2.15. imagick and redis now come from the default branch of their source repositories where their release does not compile, named in `PHP_MODULE_SOURCES`; imagick fixed PHP 8.6 there in commit `b580a70`.

Regression: `tests/module-contract.sh`, `modules_of_php-fpm` and `modules_of_php` on the image built from `php:fpm-alpine`, which load `imagick`, `redis` and `apcu`.

## B1: The pipeline builds the image a second time

Fixed in 1.2.16. The npm script `test:image` ran `npm run build` before `tests/image-check.sh`. The reusable workflow builds the image in its step `build` and runs `npm test` afterwards, so the test step built the image once more. That build resolved the parent images again, and when one had been published in between, the cache missed and the whole image was built a second time.

`test:image` now runs `tests/image-check.sh` alone, which builds its own private test images.

Regression: `tests/pipeline-contract.sh`, `test_reads_built_image`.
