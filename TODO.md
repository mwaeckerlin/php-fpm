# Open Tasks

One line per task, newest on top: date, status, who asked. An entry is removed when the task is implemented, entered in [FEATURES.md](FEATURES.md), tested green and entered in [TESTS.md](TESTS.md).

## Maintainer orders

- 2026-11-26 · open, waits for apcu · Marc: `latest` goes back to `php:fpm-alpine` once apcu has a release that compiles with PHP 8.6 (latest release today: 5.1.28); the switch changes the default and the comment in `Dockerfile:1-4`, removes the `8.5` argument of `tests/module-contract.sh` in `package.json` `test:config`, and the 8.5 wording in README, FEATURES F1, ARCHITECTURE and TESTS.md

