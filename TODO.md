# Open Tasks

One line per task, newest on top: date, status, who asked. An entry is removed when the task is implemented, entered in [FEATURES.md](FEATURES.md), tested green and entered in [TESTS.md](TESTS.md).

## Maintainer orders

- 2026-12-01 · implemented in 1.2.16 to 1.2.18 (APCu, imagick and redis from their default branch on PHP 8.6), waits for the green pipeline and the npnp proof of `tests/build-contract.sh` · session mwaeckerlin: `latest` back on `php:fpm-alpine` without a written PHP version (APCu from its default branch where its release does not compile), the tag `8.5` (F11), and the build tags `build`, `8.3-build`, `8.4-build`, `8.5-build` for derived images (F13)

## From other sessions

- 2026-12-01, in progress, session mwaeckerlin: B1, the pipeline builds the image a second time because a test script ran npm run build; tests/pipeline-contract.sh, then commit, push and pipeline.

