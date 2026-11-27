# Architecture

| | |
| --- | --- |
| **Recipient** | Operators and developers of images built on mwaeckerlin/php-fpm |
| **Date** | 2026-10-30 |
| **Basis** | The repository at version 1.2.15, the published image of 2026-10-29 and its source labels, the images `8.3` and `8.4` of 2026-10-31 |
| **Purpose** | How the PHP-FPM runtime image is built, configured, run and published |

## 1. Introduction and Goals

### 1.1 Requirements Overview

mwaeckerlin/php-fpm runs PHP applications behind mwaeckerlin/nginx. An application image copies its PHP files into `/app` of this image; nginx forwards every request for a PHP file over FastCGI to port `9000`. The image carries php-fpm, the PHP CLI and a default set of PHP modules, and nothing else: no shell, no package manager, no second interpreter. Every feature is listed in [FEATURES.md](FEATURES.md).

### 1.2 Quality Goals

| Goal | What it means here |
| --- | --- |
| Small attack surface | No shell and no tool besides php-fpm and PHP; `exec`, `shell_exec`, `system` and `passthru` are reported as disabled |
| Current PHP | A PHP security release reaches the image with the next scheduled build of the [build service](#ext-build-service) |
| Configuration without files | Every limit an operator sets is an environment variable with a default |
| Safe defaults | Errors never reach the client, sessions are hardened |

### 1.3 Stakeholders

| Stakeholder | Interest |
| --- | --- |
| Operator | Starts an application image, sets limits through the environment |
| Developer of an application image | Copies an application into `/app`, adds PHP modules, adds a health check |
| Maintainer | Keeps the PHP version, the modules and the hardening current |

## 2. Architecture Constraints

- The final stage is `mwaeckerlin/scratch`, the runtime base of the family: unprivileged user, no shell.
- PHP comes from the [official PHP build](#ext-php-build) in a build stage; the version is never written into a file of the repository.
- Builds, starts and tests run through the npm scripts of `package.json`.
- Every image of the family is published for amd64 and arm64 by the shared workflow of `mwaeckerlin/scratch`.

## 3. Context and Scope

### 3.1 Business Context

![Context](context.svg)

<details>

<summary>PlantUML source</summary>

```plantuml
@startuml context
left to right direction
actor "Browser" as browser
node "Application image\nbuilt on mwaeckerlin/php-fpm" as app
node "mwaeckerlin/nginx" as nginx
database "[[#ext-database Database]]" as db
cloud "[[#ext-registry Image registry]]" as registry
browser --> nginx : HTTP
nginx --> app : FastCGI, port 9000
app --> db : SQL, optional
registry --> app : pull
@enduml
```

</details>

nginx serves static files itself and forwards PHP files; the application image answers them. A database is optional and configured by the application.

### 3.2 Technical Context

| Interface | Direction | Protocol |
| --- | --- | --- |
| Port `9000` | nginx → php-fpm | FastCGI, inside the container network only |
| `/ping` | health check → php-fpm | FastCGI, answer `pong` |
| Environment | operator → php-fpm | variables read at container start |
| `stderr` | php-fpm → container log | errors and the access log |

## 4. Solution Strategy

- A multi-stage build compiles the modules against the PHP of the [official PHP build](#ext-php-build) with the [module installer](#ext-module-installer), then copies php-fpm, PHP, the modules and exactly the libraries they link into `mwaeckerlin/scratch`.
- `php.ini` and `www.conf` reference environment variables (`${MEMORY_LIMIT}`), which PHP resolves at start; the Dockerfile sets the defaults.
- Security settings that an application must not change are set with `php_admin_flag` in the pool.
- Health is checked by PHP itself over FastCGI, because the image has no shell and no HTTP client.

## 5. Building Block View

![Building blocks](building-blocks.svg)

<details>

<summary>PlantUML source</summary>

```plantuml
@startuml building-blocks
left to right direction
package "mwaeckerlin" {
  package "Build stage" {
    component "PHP modules\nPHP_MODULES" as modules
    component "Library copy\ntar of ldd" as copy
  }
  package "Runtime image" {
    component "php-fpm and PHP CLI" as fpm
    component "php.ini, php-fpm.conf,\nwww.conf" as config
    component "health.php,\nfastcgi.php" as health
  }
  component "mwaeckerlin/scratch" as scratch
}
package "Docker Official Images" {
  component "[[#ext-php-build Official PHP build]]" as php
}
package "Michele Locati" {
  component "[[#ext-module-installer Module installer]]" as installer
}
php --> modules
installer --> modules
modules --> copy
copy --> fpm
scratch --> fpm : final stage
config --> fpm
health --> fpm
@enduml
```

</details>

| Block | Content |
| --- | --- |
| `Dockerfile` | build stage on the [official PHP build](#ext-php-build), final stage on `mwaeckerlin/scratch` |
| `php.ini` | the production defaults of PHP, the limits from the environment, `disable_functions` |
| `php-fpm.conf`, `www.conf` | the pool on port `9000`, `pm.max_children` from `MAX_CHILDREN`, the locked settings, the ping page |
| `health.php`, `fastcgi.php` | the health check and the FastCGI client it uses |
| `index.php` | the PHP-Info page of the example stack |

## 6. Runtime View

### 6.1 A PHP Request

![PHP request](request.svg)

<details>

<summary>PlantUML source</summary>

```plantuml
@startuml request
actor Browser
participant "mwaeckerlin/nginx" as nginx
participant "php-fpm" as fpm
participant "Application\n/app" as app
Browser -> nginx : GET /article/42
nginx -> nginx : no such file,\nfront controller index.php
nginx -> fpm : FastCGI SCRIPT_FILENAME=/app/index.php
fpm -> app : run index.php
app --> fpm : response
fpm --> nginx : response, no X-Powered-By
nginx --> Browser : 200
@enduml
```

</details>

### 6.2 Container Start and Health

php-fpm starts in the foreground as the unprivileged user and refuses to start as root. PHP reads `php.ini` and the pool and replaces every `${VARIABLE}` with the value of the environment. Every 30 seconds Docker runs `/usr/bin/php /usr/local/bin/health.php`, which sends a FastCGI request for `/ping` and reports healthy when php-fpm answers `pong`.

## 7. Deployment View

![Publication](publication.svg)

<details>

<summary>PlantUML source</summary>

```plantuml
@startuml publication
left to right direction
package "GitHub" {
  node "[[#ext-build-service Build service]]\namd64 runner" as amd
  node "[[#ext-build-service Build service]]\narm64 runner" as arm
}
package "Docker Inc." {
  database "[[#ext-registry Image registry]]\nmwaeckerlin/php-fpm" as hub
}
package "mwaeckerlin" {
  component "docker-image.yml\nof mwaeckerlin/scratch" as workflow
}
workflow --> amd : build, npm test
workflow --> arm : build, npm test
amd --> hub : latest-amd64
arm --> hub : latest-arm64
hub --> hub : latest, 8.3, 8.4, YYYYMMDD,\nversion, version-YYYYMMDD
@enduml
```

</details>

A push to `master`, a manual start and the hourly check start the workflow. The hourly check builds only when a parent image or a download changed, or when the image is seven days old. Only when both architectures are green, the deploy job joins them into every tag. The service `php-fpm` builds `latest` with the default `PHP_IMAGE` of the `Dockerfile`, `php:8.5-fpm-alpine` for now. The services `php-fpm-8.3` and `php-fpm-8.4` of `docker-compose.yml` build the same `Dockerfile` with `PHP_IMAGE` `php:8.3-fpm-alpine` and `php:8.4-fpm-alpine`, start no container, and the same run publishes them as `8.3` and `8.4`, for applications that do not run on PHP 8.5 yet.

## 8. Cross-cutting Concepts

### 8.1 Configuration

The limits are environment variables with the defaults of the Dockerfile; [README.md](README.md) lists them. A `-d` option of php-fpm and a `php_value` in a pool file still override them.

### 8.2 Security

- `display_errors`, `display_startup_errors`, `session.upload_progress.enabled` and `fatal_error_backtraces` are locked off with `php_admin_flag`; PHP 8.3 and 8.4 have no `fatal_error_backtraces`, and their pool does not name it.
- `exec`, `shell_exec`, `system` and `passthru` are disabled; `proc_open` stays.
- The include path is the default of the official PHP build, `.:/usr/local/lib/php`.
- The example stack publishes nginx on every address of the host unless `BIND_ADDRESS` names one.

### 8.3 Testing

`npm test` runs the docs contract, the compose contract, the image contract, the config contract, the module contract and the end-to-end suite. The end-to-end suite builds the image of the run, derives an application image and an nginx image from it with the test application, and measures the pairing over HTTP. Every test is listed in [TESTS.md](TESTS.md).

## 9. Architecture Decisions

| Number | Decision | Reason |
| --- | --- | --- |
| 9.1 | PHP from the [official PHP build](#ext-php-build) instead of the PHP packages of Alpine | A PHP security release reached the official build within hours, the Alpine packages took up to a day |
| 9.2 | Limits as environment variables | An operator sets them at start; no configuration file has to be mounted |
| 9.3 | Shell functions reported as disabled | The image has no shell; an application that checks `function_exists()` takes its own way |
| 9.4 | Health check in PHP over FastCGI | The image has neither a shell nor an HTTP client |

## 10. Quality Requirements

| Requirement | Measured by |
| --- | --- |
| No shell, no busybox, no perl | `tests/image-contract.sh` |
| Every default module loads in php-fpm and the CLI | `tests/module-contract.sh` |
| Locked settings and limits as documented | `tests/config-contract.sh` |
| Pairing with nginx works without configuration | `tests/e2e/` |

## 11. Risks and Technical Debt

| Risk | Consequence |
| --- | --- |
| The build stage uses an image from outside the family | The family rule names `mwaeckerlin/…` for build stages; the [official PHP build](#ext-php-build) is used for the speed of PHP security releases |
| A module needs files besides its libraries | The `tar` command of the Dockerfile has to name them, as for ImageMagick and ICU |
| The [module installer](#ext-module-installer) or pecl.php.net does not answer | The build repeats the installation up to ten times |
| A module of the default set has no release for the newest PHP | `latest` stays on the last PHP branch on which every module compiles; today `php:8.5-fpm-alpine`, because apcu 5.1.28 does not compile with PHP 8.6, and the switch back to `php:fpm-alpine` waits for an apcu release ([TODO.md](TODO.md)) |

## 12. Glossary

### 12.1 External Functions

| Logical designation | Description | Supplier |
| --- | --- | --- |
| <a id="ext-php-build"></a>Official PHP build | The PHP images `php:8.5-fpm-alpine` for `latest`, `php:8.4-fpm-alpine` and `php:8.3-fpm-alpine`, built from the releases of php.net; `latest` returns to `php:fpm-alpine` once apcu has a release for PHP 8.6 | Docker Official Images |
| <a id="ext-module-installer"></a>Module installer | `install-php-extensions`, compiles PHP modules with their libraries | Michele Locati, open source |
| <a id="ext-registry"></a>Image registry | Stores and serves the published images | Docker Hub, Docker Inc. |
| <a id="ext-build-service"></a>Build service | Runs the workflow on native amd64 and arm64 runners | GitHub Actions, GitHub |
| <a id="ext-database"></a>Database | The SQL server an application connects to | MySQL or MariaDB, chosen by the operator |

### 12.2 Terms

| Term | Meaning |
| --- | --- |
| <a id="term-fastcgi"></a>FastCGI | The protocol between nginx and php-fpm |
| <a id="term-pool"></a>Pool | The php-fpm worker configuration `www.conf` |
| <a id="term-front-controller"></a>Front controller | `index.php`, which answers every path without a file of its own |
