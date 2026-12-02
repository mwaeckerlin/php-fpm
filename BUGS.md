# Bugs

## B1: The pipeline builds the image a second time

Fixed in 1.2.16. The npm script `test:image` ran `npm run build` before `tests/image-check.sh`. The reusable workflow builds the image in its step `build` and runs `npm test` afterwards, so the test step built the image once more. That build resolved the parent images again, and when one had been published in between, the cache missed and the whole image was built a second time.

`test:image` now runs `tests/image-check.sh` alone, which builds its own private test images.

Regression: `tests/pipeline-contract.sh`, `test_reads_built_image`.
