# Minimalistic Secure Docker Image for PHP Server

This image is about 74MB in size and has no shell, so it is small, fast and secure. If built minimalistically without any additional PHP module (`docker compose build --build-arg PHP_MODULES=""`), then the image size is only about 12MB.

Serves PHP [FPM] when attached to [mwaeckerlin/nginx] and optionally connects to [mysql]. Used to serve a PHP project.

This is the most lean and secure image for PHP servers:
 - extremely small size, minimalistic dependencies
 - no shell, only the server command
 - small attack surface
 - starts as non root user

Run this production runtime image as the **final stage** of a multi-stage build (copy your PHP project into `/app`). It is a runtime image, never a build image; PHP comes from the official image [php:fpm-alpine], which follows the newest PHP release, and ships on the runtime base [mwaeckerlin/scratch]. For now `latest` is built on `php:8.5-fpm-alpine`, PHP 8.5: apcu 5.1.28, its latest release, does not compile with PHP 8.6, and `latest` returns to `php:fpm-alpine` once apcu has a release for PHP 8.6. The image carries `php-fpm` at `/usr/sbin/php-fpm` and the PHP CLI at `/usr/bin/php`, with the same modules and configuration.

For applications that do not run on the newest PHP yet, the same image is also published on the older PHP branches that still get security fixes: `mwaeckerlin/php-fpm:8.4` from `php:8.4-fpm-alpine` and `mwaeckerlin/php-fpm:8.3` from `php:8.3-fpm-alpine`, each also with the day of the build and the version, e.g. `8.4-20261031` and `8.4-1.2.14`. They carry the same modules and configuration and are rebuilt in the same hourly check as `latest`. On PHP 8.3 and 8.4 the pool has no `fatal_error_backtraces`, which PHP introduced with 8.5.

To build on another PHP branch yourself, pass the official image: `docker compose build --build-arg PHP_IMAGE=php:8.4-fpm-alpine`.


## PHP Modules

By default all often used PHP modules are included in build time argument `PHP_MODULES`, so that you can use this image out of the box in most contexts.

If you need additional PHP modules, or if you want to remove non-needed modules, you may pass your customized `PHP_MODULES` list in `--build-arg`. It is a space separated list of PHP module names as [install-php-extensions] knows them, for example `apcu gd imagick intl`; each module is compiled against the PHP of the image, together with the Alpine libraries it needs. The modules the official image compiles in (among them `ctype`, `curl`, `dom`, `mbstring`, `openssl`, `session`, `sodium` and Zend OPcache) are always there. Be aware, that additional files other than the libraries the modules link are not automatically copied into the final target image; they must be added to the `tar` command, such as e.g. `/usr/share/ImageMagick*` or `/usr/share/icu`.

An image built on this one adds a module of its own in a build stage on the same PHP as this image, `FROM php:8.5-fpm-alpine` for `latest` and `FROM php:8.4-fpm-alpine` for `8.4`, with `install-php-extensions`, because a module compiled for another PHP is not loaded, and copies the module from `/usr/local/lib/php/extensions` and its ini file from `/usr/local/etc/php/conf.d` into the same paths of this image.

Feel free to suggest additional modules that should be part of the default image.


## Ports

Port `9000` exposes PHP-FPM inside the container network. Never publish this port to the host or the internet — only the attached [mwaeckerlin/nginx] container needs to reach it.

The example `docker-compose.yml` and the examples below publish the nginx container on every address of the host, IPv4 and IPv6, as long as `BIND_ADDRESS` is unset or empty. `BIND_ADDRESS` limits it to one address of the host: `127.0.0.1` serves the local machine alone, an IPv6 address stands in brackets, such as `[::1]`. `0.0.0.0` publishes on every IPv4 address and on no IPv6 address.

## Health Check

The image declares a `HEALTHCHECK` that runs `/usr/bin/php /usr/local/bin/health.php`: it sends a FastCGI request for the ping page `/ping` of php-fpm and is healthy when php-fpm answers `pong`. The FastCGI client is `/usr/local/bin/fastcgi.php`; an image built on this one may `require` it and call `fastcgiGet(<script file>, <script name>)` for a check of its own, and declares its own `HEALTHCHECK` to replace this one.

## Security Trade-Offs

- **Environment is visible to PHP** (`clear_env = no`): applications are configured through environment variables (e.g. database credentials read by `wp-config.php`), so every PHP script can read the full container environment. Consequence: anything that leaks PHP variables (`phpinfo()`, debug pages) leaks your secrets too — never ship such pages, and only pass the environment variables the application really needs into the container.
- **Errors are never displayed to clients**: `display_errors` is forced off at pool level (applications cannot re-enable it); errors go to the container log (`stderr`) with full `E_ALL` reporting instead. Verified by `tests/config-contract.sh`.
- **Large uploads allowed by default** (`upload_max_filesize = 10G`, `post_max_size = 100G`, `max_file_uploads = 1000`): chosen so cloud applications (Nextcloud & co.) work out of the box. If your application does not need huge uploads, lower them with `UPLOAD_MAX_FILESIZE`, `POST_MAX_SIZE` and `MAX_FILE_UPLOADS` to reduce the resource-exhaustion surface.
- **Session hardening on by default**: `session.use_strict_mode = 1`, `session.cookie_httponly = 1`, `session.cookie_samesite = "Lax"`. Applications may override these in their own configuration if they must.
- **Session upload progress off** (`session.upload_progress.enabled = Off`): the mitigation named with the leaked details of the remote code execution announced as CVE-2026-109618 and CVE-2026-109619. The pool locks it with `php_admin_flag`, so a `.user.ini` cannot switch it on again. An application loses the upload progress PHP writes into `$_SESSION`; uploads themselves work. The pool also locks `fatal_error_backtraces` off, which the advisory of CVE-2026-109619 names as the producer of the confirmed remote code execution on PHP 8.5. Both stay off with PHP 8.5.12 as well: upload-progress key injection is reported to work against that release too. Verified by `tests/config-contract.sh`.
- **`exec`, `shell_exec`, `system` and `passthru` disabled** (`disable_functions`): the image has no shell, so these four could never run a command. Reported as disabled, an application that checks `function_exists()` first takes its own way instead of failing, as Nextcloud does for `sendmail` and Talk for its web server check. `proc_open` stays available for programs started without a shell. Verified by `tests/config-contract.sh`.


## Configuration and Testing

The limits are environment variables with these defaults:

- `MEMORY_LIMIT`: `memory_limit`, default `512M`
- `UPLOAD_MAX_FILESIZE`: `upload_max_filesize`, default `10G`
- `POST_MAX_SIZE`: `post_max_size`, default `100G`
- `MAX_FILE_UPLOADS`: `max_file_uploads`, default `1000`
- `MAX_EXECUTION_TIME`: `max_execution_time` in seconds, default `30`
- `MAX_INPUT_TIME`: `max_input_time` in seconds, default `60`
- `MAX_CHILDREN`: `pm.max_children`, the number of PHP processes, default `50`
- `OPCACHE_MEMORY_CONSUMPTION`: `opcache.memory_consumption` in megabytes, default `128`
- `OPCACHE_INTERNED_STRINGS_BUFFER`: `opcache.interned_strings_buffer` in megabytes, default `32`; Nextcloud warns below `16`

A `-d` option of php-fpm and a `php_value` in a pool file still override them.

Mount or fill in the same PHP application directory to [mwaeckerlin/nginx] and [mwaeckerlin/php-fpm] at `/app` (e.g. a volume on `/app/wp-content` for WordPress). Both containers need the same mount so uploads/plugins/theme files stay consistent.

All features are listed in [FEATURES.md](FEATURES.md), all tests in [TESTS.md](TESTS.md), the architecture is described in [ARCHITECTURE.md](ARCHITECTURE.md); `npm run build:doc` renders its diagrams with PlantUML. `npm test` runs the docs contract (every feature has a test, no skipped tests), the compose contract (every published port lies on every address of the host unless `BIND_ADDRESS` names one), the image contract (headless image), the config contract (production-safe defaults), the module contract (php-fpm and the PHP CLI load every module of `tests/expected-modules.txt`) and the end to end suite under `tests/e2e/`, which starts this image together with [mwaeckerlin/nginx] and verifies the real pairing (PHP execution, front controller, HTTPS signalling, signature and session hardening) with pytest. The suite copies its test application into an image derived from this one and into one derived from [mwaeckerlin/nginx], the way an application image is built. nginx is a sibling project and consumed as a prebuilt image — a locally built `mwaeckerlin/nginx` takes precedence over the hub version.

See `docker-compose.yml` for a simple example:

- run `npm run build` to build the example
- run `npm start` (foreground) or `npm run start:daemon` (background) to start the example
- browse to [http://localhost:8080/] to view the example
- stop with key `ctrl+c` (or `npm stop` for daemon mode)

By default you see PHP-Info, so you can verify your setup in this simple example. The example builds an image derived from this one and one derived from [mwaeckerlin/nginx], each with `index.php` copied into `/app`; the nginx container finds the PHP-FPM container through `PHP_FPM_HOST: example-php-fpm`, its service name.


## MySQL

A [mysql] instance or any other database can be linked as, e.g. `mysql`, respectively, so as a convention, the hostname of the [mysql] server shall be `mysql`. But since you will have to configure MySQL in your PHP application, it can be anything else, as long as it is correctly configured. So details depend on the usage.

Be aware, that [mysql] connection depends on the optional `mysqli` module in `PHP_MODULES`.


## Examples

The following Services are based on this image:
 - [mwaeckerlin/wordpress]
 - [mwaeckerln/mailservice]


## Usage in Own Projects

This is how e.g. the project [mwaeckerlin/wordpress] has been implemented:

An NGINX server Dockerfile is created plus a PHP-FPM Dockerfile, then they are connected and attached to a database in a docker-compose.yaml file. More details on the specific usage see directly in [mwaeckerlin/wordpress], this documentation here is about *development* of *own* services based on these source images.

[mwaeckerlin/very-base] is a heavy weight build image based on Alpine and containing some helpful setups and variable definitions. Never bring it to production. I use it to prepare the software in image layers in the first build steps. Then in the final step, the produced output is copied to the final target in as few steps as possible to avoid unneeded layers and get smaller images.


### Wordpress NGINX Server

This is how I built [mwaeckerlin/wordpress-nginx], see there for all details.

First, starting from [mwaeckerlin/very-base] as build environment, copy the latest `wordpress` sources and extract them to `app` (in my images, software is always in `app`).

I remove all PHP files for security. All PHP files must be **present** in NGINX, but they don't need to be available, so I just set them to empty files. This way, NGINX knows that the files exist, even though it has no access to the content. This is additional security.

The user may upload files to `/app/wp-content`, so the definition `${ALLOW_USER}` allows the final user in the container to write the files in `wp-content`. `${ALLOW_USER}` is defined in [mwaeckerlin/scratch], see there for all available definitions. All my projects inherit the non privileged `${RUN_USER}` and some helpful definitions from there.

That's all! Inherit from [mwaeckerlin/nginx] and copy the build targets. All necessary settings, such as `CMD`, `ENV`, `USER`, `WORKDIR` are already defined in that base image.

```Dockerfile
FROM mwaeckerlin/very-base AS wordpress
WORKDIR /app
ADD https://wordpress.org/latest.tar.gz /tmp/wordpress.tar.gz
RUN tar xzf /tmp/wordpress.tar.gz --strip-components=1
RUN find . -name '*.php' -exec sh -c "rm {} && touch {}" \; # Remove all PHP files for security
RUN ${ALLOW_USER} wp-content

FROM mwaeckerlin/nginx
ENV PHP_FPM_HOST="wordpress-php-fpm"
COPY --from=wordpress /app /app
```

`PHP_FPM_HOST` names the PHP-FPM service of the compose file below; the base image [mwaeckerlin/nginx] defaults to `php-fpm`.


### Wordpress PHP-FPM Server

This is how I built [mwaeckerlin/wordpress-php-fpm], see there for all details.

Then, again starting from [mwaeckerlin/very-base] as build environment, I do the exact same steps as above, because the file layout must be exactly the same. All files not needed by PHP are served from NGINX (that's why I can zero the PHP files there, but not here), where all PHP files and their dependencies come from this image. That's how work is split between NGINX and PHP-FPM.

Here on the PHP backend, the run-user may not only write to `wp-content`, where external files are uploaded through the web browser, but configuration is written here. That's why I added `wp-secrets` as path to store salts and passwords that are internally created automatically, unless the user optionally specifies them in environment variables.

To achieve all this and to adapt runtime environment settings from `docker-compose.yaml` into the container, I created a [`wp-config.php`](https://github.com/mwaeckerlin/wordpress-php-fpm/blob/master/wp-config.php) file that reads the environment and uses the given variables or useful defaults at container start and handles the secrets file `wp-secrets/wp-secrets.php`. Therefore I don't need any entrypoint shell script. Since we don't have a shell, we cannot use shell scrips at all. This is an important security feature, since shell scripts in Docker containers are a high risk. An intruder in the container could use them to gain more access.

The secrets file is created at the very first run of the container. It then creates random default values for session and cookie secrets, as well as random salt for secrets. Therefore you should then store `wp-secrets` as well as `wp-content` in persistent volumes.

Also here, in the final step, I introduce all environment variables, copy the build targets from `/app` and that's it. Everything else, all the security, comes for free thanks to my well designed base images.

```Dockerfile
FROM mwaeckerlin/very-base AS wordpress
WORKDIR /app
ADD https://wordpress.org/latest.tar.gz /tmp/wordpress.tar.gz
RUN tar xzf /tmp/wordpress.tar.gz --strip-components=1
RUN mkdir wp-secrets
RUN ${ALLOW_USER} wp-content wp-secrets
COPY wp-config.php wp-config.php

FROM mwaeckerlin/php-fpm
ENV WORDPRESS_DB_HOST="mysql"
ENV WORDPRESS_DB_PORT="3306"
ENV WORDPRESS_DB_NAME="wordpress"
ENV WORDPRESS_DB_USER="wordpress"
ENV WORDPRESS_DB_CHARSET="utf8mb4"
ENV WORDPRESS_DB_COLLATE=""
ENV WORDPRESS_TABLE_PREFIX="wp_"
ENV WORDPRESS_HOME=""
ENV WORDPRESS_SITEURL=""
ENV WORDPRESS_DEBUG="false"
COPY --from=wordpress /app /app
```

The image sets no database password and no key or salt: a value in the image is the same in every installation. Without `WORDPRESS_DB_PASSWORD` the database connection fails at once, and `wp-config.php` generates the keys and salts the operator does not set.

### Composing Wordpress

Finally everything is glued together in a `docker-compose.yaml` file. You'll find a better, more secure example at [mwaeckerlin/wordpress]. Just here for the basics, without segregated networks:

The two Dockerfiles explained above correspond to [mwaeckerlin/wordpress-nginx] and [mwaeckerlin/wordpress-php-fpm] here.

Entrypoint to the outside world is [mwaeckerlin/wordpress-nginx], here mapped to port `8123`. That's the image built from the Dockerfile specified above. It must have a persistent volume to `wp-content`, and the same volume must be shared with [mwaeckerlin/wordpress-php-fpm], because they must see the same files, as explained above.

The PHP processes are driven by [mwaeckerlin/wordpress-php-fpm] which needs access to the same `wp-content` volume as well as to a persistent `wp-secrets` volume. Minimum definition is a secret SQL database password and the `WORDPRESS_DB_HOST` (if it's not `mysql`).

As database you may connect e.g. [mysql] or [mariadb]. Others could work too, but may require changes in the `wp-config.php` (not tested). The database needs to be configured, here with password plus default values for the database and user name. The database also needs a persistent volume.

Since the user must upload (therefore write) files at runtime to `wp-content` and `wp-secrets` must be written at first start, those volumes need to get write access. This is done by mounting them below `/app` in [mwaeckerlin/allow-write-access].

```yaml
services:
  wordpress-nginx:
    image: mwaeckerlin/wordpress-nginx
    ports:
      - "${BIND_ADDRESS:+${BIND_ADDRESS:-}:}8123:8080"
    volumes:
      - wp-content:/app/wp-content

  wordpress-php-fpm:
    image: mwaeckerlin/wordpress-php-fpm
    environment:
      WORDPRESS_DB_PASSWORD: ThisIsMandaToryToBeSet
      WORDPRESS_DB_HOST: wordpress-db
    volumes:
      - wp-content:/app/wp-content
      - wp-secrets:/app/wp-secrets

  wordpress-db:
    image: mariadb
    environment:
      MYSQL_DATABASE: wordpress
      MYSQL_USER: wordpress
      MYSQL_PASSWORD: ThisIsMandaToryToBeSet
      MYSQL_RANDOM_ROOT_PASSWORD: yes
    volumes:
      - db-data:/var/lib/mysql
    networks:
      - db-network

  wp-access-fix:
    image: mwaeckerlin/allow-write-access
    volumes:
      - wp-content:/app/wp-content
      - wp-secrets:/app/wp-secrets

volumes:
  wp-content:
  wp-secrets:
  db-data:
```


[mwaeckerlin]: https://marc.wäckerlin.ch/privat/kontakt "contact author Marc Wäckerlin"
[mysql]: https://hub.docker.com/_/mysql "get the mysql image from docker hub"
[mariadb]: https://hub.docker.com/_/mariadb "get the mariadb image from docker hub"
[mwaeckerlin/php-fpm]: https://hub.docker.com/r/mwaeckerlin/php-fpm "get the image from docker hub"
[mwaeckerlin/nginx]: https://github.com/mwaeckerlin/nginx "see the sources and documentation in my github project"
[mwaeckerlin/very-base]: https://github.com/mwaeckerlin/very-base "see the sources and documentation in my github project"
[mwaeckerlin/scratch]: https://github.com/mwaeckerlin/scratch "nearly empty scratch image, just with some users, groups and definitions that are always needed"
[mwaeckerlin/roundcube]: https://github.com/mwaeckerlin/roundcube "see the sources and documentation in my github project"
[fpm]: https://php-fpm.org/ "FastCGI Process Manager"
[php:fpm-alpine]: https://hub.docker.com/_/php "the official PHP image, built by docker-library from php.net"
[install-php-extensions]: https://github.com/mlocati/docker-php-extension-installer "installs PHP modules with the libraries they need"
[mwaeckerlin/wordpress]: https://github.com/mwaeckerlin/wordpress "Secure Minimalistc Wordpress"
[mwaeckerlin/wordpress-nginx]: https://github.com/mwaeckerlin/wordpress-nginx "Secure Minimalistc Wordpress NGINX Server"
[mwaeckerlin/wordpress-fpm-php]: https://github.com/mwaeckerlin/wordpress-fpm-php "Secure Minimalistc Wordpress FPM-PHP Server"
[mwaeckerlin/allow-write-access]: https://github.com/mwaeckerlin/allow-write-access "Fix Write Access in a Docker Volume"
[mwaeckerln/mailservice]: https://github.com/mwaeckerlin/mailservice "Postfix Admin in my Mailservice Package"
