# PHP-FPM

**Run PHP applications behind nginx with the PHP modules they need.**

`mwaeckerlin/php-fpm` provides PHP [FPM] for [mwaeckerlin/nginx], plus the PHP CLI with the same modules and configuration. It can connect to [mysql] or another database supported by the application and its installed PHP modules.

The production runtime runs as an unprivileged user and contains no shell or package manager. Use it as the final stage of a multi-stage build and copy the PHP application into `/app`. PHP comes from the official [php:fpm-alpine] image; the runtime base is [mwaeckerlin/scratch]. PHP versions, libraries and module choices determine the image size.

## Administration

### PHP versions

The `latest` tag uses `php:fpm-alpine`, the newest PHP release. The runtime provides `/usr/sbin/php-fpm` and `/usr/bin/php`.

For applications that do not run on the newest PHP yet, the same image is also published on the older PHP branches that still get security fixes: `mwaeckerlin/php-fpm:8.5` from `php:8.5-fpm-alpine`, `mwaeckerlin/php-fpm:8.4` from `php:8.4-fpm-alpine` and `mwaeckerlin/php-fpm:8.3` from `php:8.3-fpm-alpine`, each also with the day of the build and the version, e.g. `8.4-20261031` and `8.4-1.2.14`. They carry the same modules and configuration and are rebuilt in the same hourly check as `latest`. On PHP 8.3 and 8.4 the pool has no `fatal_error_backtraces`, which PHP introduced with 8.5.

Each runtime tag has a build tag from the same build: `build` for `latest`, `8.5-build` for `8.5`, `8.4-build` for `8.4` and `8.3-build` for `8.3`, also with the day of the build and the version, e.g. `build-20261201` and `8.4-build-1.2.16`. A build tag is the build stage of the runtime: the official PHP image with the modules of the runtime, `install-php-extensions`, `phpize` and the PHP headers. It contains a shell and a package manager and is meant for build stages only, never as a runtime.

To build on another PHP branch yourself, pass the official image: `docker compose build --build-arg PHP_IMAGE=php:8.4-fpm-alpine`.


### PHP modules

The build argument `PHP_MODULES` selects the additional PHP modules. Its default includes modules used by common PHP applications.

Pass a space-separated `PHP_MODULES` list through `--build-arg`, using the module names accepted by [install-php-extensions], for example `apcu gd imagick intl`. The build compiles them against the selected PHP version and includes their Alpine libraries. Modules compiled into the official image, including `ctype`, `curl`, `dom`, `openssl`, `session`, `sodium` and Zend OPcache, remain available. `mbstring` is in the default list, because the official image compiles it in up to PHP 8.5 only. A module may need additional data files beyond its linked libraries. Add those files to the build's archive selection, as the Dockerfile does for `/usr/share/ImageMagick*` and `/usr/share/icu`.

A module comes from its latest release on PECL. Where that release does not compile with the PHP of the image, the build takes the module from the default branch of its source repository, and once a release compiles, the build uses it again by itself. The build argument `PHP_MODULE_SOURCES` names these sources as `module=repository@branch`, with a configure option after a colon where the module needs one, and with a version after the module name where [install-php-extensions] needs one; by default `apcu=krakjoe/apcu@master imagick=Imagick/imagick@master redis-stable=phpredis/phpredis@develop:--enable-redis`. redis comes from the release PECL names as stable, because `install-php-extensions` answers the configure questions of redis for that release, also when pecl would install a newer one.

The official image ships PEAR and `pecl` up to PHP 8.5 only. Where they are missing, the build installs them with the PEAR installer from its source repository [pear/pearweb_phars], so `install-php-extensions` compiles PECL modules with `pecl` and `require 'PEAR.php'` works on every PHP branch.

To add a module in a derived image, compile it in the build tag of the runtime and copy the module, its configuration and the libraries it links into the runtime. The build tag carries exactly the PHP of the runtime, so the module loads; a module compiled for another PHP version does not. This adds `xsl` to `latest`; for `8.4`, write `mwaeckerlin/php-fpm:8.4-build` and `mwaeckerlin/php-fpm:8.4`:

```Dockerfile
FROM mwaeckerlin/php-fpm:build AS module
RUN install-php-extensions xsl
RUN mkdir /root/module
RUN tar cph \
        "$(php-config --extension-dir)/xsl.so" \
        /usr/local/etc/php/conf.d/docker-php-ext-xsl.ini \
        $(ldd "$(php-config --extension-dir)/xsl.so" | sed -n 's,.* => \([^ ]*\) .*,\1,p') \
    | tar xpC /root/module/

FROM mwaeckerlin/php-fpm
COPY --from=module /root/module/ /
```

A module that runs a program, such as `gnupg` with `gpg`, also needs that program and the libraries it links in the archive.

### Ports

PHP-FPM listens on port `9000` inside the container network. Keep this port internal; the attached [mwaeckerlin/nginx] container forwards requests to it.

The example `docker-compose.yml` and the examples below publish the nginx container on every address of the host, IPv4 and IPv6, as long as `BIND_ADDRESS` is unset or empty. `BIND_ADDRESS` limits it to one address of the host: `127.0.0.1` serves the local machine alone, an IPv6 address stands in brackets, such as `[::1]`. `0.0.0.0` publishes on every IPv4 address and on no IPv6 address.

### Health check

The image declares a `HEALTHCHECK` that runs `/usr/bin/php /usr/local/bin/health.php`: it sends a FastCGI request for the ping page `/ping` of php-fpm and is healthy when php-fpm answers `pong`. The FastCGI client is `/usr/local/bin/fastcgi.php`; an image built on this one may `require` it and call `fastcgiGet(<script file>, <script name>)` for a check of its own, and declares its own `HEALTHCHECK` to replace this one.

### Security trade-offs

- **Environment is visible to PHP** (`clear_env = no`): applications are configured through environment variables (e.g. database credentials read by `wp-config.php`), so every PHP script can read the full container environment. Consequence: anything that leaks PHP variables (`phpinfo()`, debug pages) leaks your secrets too — never ship such pages, and only pass the environment variables the application really needs into the container.
- **Errors are never displayed to clients**: `display_errors` is forced off at pool level (applications cannot re-enable it); errors go to the container log (`stderr`) with full `E_ALL` reporting instead. Verified by `tests/config-contract.sh`.
- **Large uploads allowed by default** (`upload_max_filesize = 10G`, `post_max_size = 100G`, `max_file_uploads = 1000`): chosen so cloud applications (Nextcloud & co.) work out of the box. If your application does not need huge uploads, lower them with `UPLOAD_MAX_FILESIZE`, `POST_MAX_SIZE` and `MAX_FILE_UPLOADS` to reduce the resource-exhaustion surface.
- **Session hardening on by default**: `session.use_strict_mode = 1`, `session.cookie_httponly = 1`, `session.cookie_samesite = "Lax"`. Applications may override these in their own configuration if they must.
- **Session upload progress off** (`session.upload_progress.enabled = Off`): the mitigation named with the leaked details of the remote code execution announced as CVE-2026-109618 and CVE-2026-109619. The pool locks it with `php_admin_flag`, so a `.user.ini` cannot switch it on again. An application loses the upload progress PHP writes into `$_SESSION`; uploads themselves work. The pool also locks `fatal_error_backtraces` off, which the advisory of CVE-2026-109619 names as the producer of the confirmed remote code execution on PHP 8.5. Both stay off with PHP 8.5.12 as well: upload-progress key injection is reported to work against that release too. Verified by `tests/config-contract.sh`.
- **`exec`, `shell_exec`, `system` and `passthru` disabled** (`disable_functions`): the image has no shell, so these four could never run a command. Reported as disabled, an application that checks `function_exists()` first takes its own way instead of failing, as Nextcloud does for `sendmail` and Talk for its web server check. `proc_open` stays available for programs started without a shell. Verified by `tests/config-contract.sh`.


### Runtime settings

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

### Local example

The example in `docker-compose.yml` starts nginx and PHP-FPM:

- run `npm run build` to build the example
- run `npm start` (foreground) or `npm run start:daemon` (background) to start the example
- browse to <http://localhost:8080/> to view the example
- stop with key `ctrl+c` (or `npm stop` for daemon mode)

The page displays PHP-Info to show the installed PHP version and modules. Use this diagnostic page only for the local example: it exposes the PHP environment. Both derived images contain `index.php` under `/app`; nginx connects through `PHP_FPM_HOST: example-php-fpm`, the service name in the example.


### MySQL

Configure the database hostname in the PHP application. `mysql` is the conventional service name in these examples; another name works when the application's settings match it.

A [mysql] connection through `mysqli` requires that module in `PHP_MODULES`.


## Development

### Tests

```bash
npm test
```

The suite checks the feature and test registers, compose port bindings, the runtime's absence of a shell, configuration defaults and the modules loaded by PHP-FPM and the PHP CLI. The expected modules are listed in `tests/expected-modules.txt`. For each PHP branch, `tests/e2e/module/Dockerfile` compiles a module in the build tag with the recipe above, and `tests/build-contract.sh` checks that PHP-FPM and the PHP CLI of the runtime load it.

The end-to-end tests under `tests/e2e/` run PHP-FPM with a prebuilt [mwaeckerlin/nginx] image. They verify PHP execution, front-controller routing, HTTPS signalling, signature settings and session hardening with pytest. Each service uses a derived image with the test application copied into `/app`; a local `mwaeckerlin/nginx` image takes precedence over Docker Hub.

[FEATURES.md](FEATURES.md) lists the supported behaviour, [TESTS.md](TESTS.md) maps it to tests and [ARCHITECTURE.md](ARCHITECTURE.md) explains the implementation. `npm run build:doc` renders the PlantUML diagrams.

### Applications

The following services use this image:
 - [mwaeckerlin/wordpress]
 - [mwaeckerlin/mailservice]


### Derived images

The [mwaeckerlin/wordpress] example uses separate nginx and PHP-FPM images, joined with a database through Compose. Its repository contains the application-specific configuration; the examples below explain how to build another application from the same base images.

[mwaeckerlin/very-base] provides the Alpine build environment, tools and build variables. Build and prepare application files there, then copy the required output into the production runtime. The build image stays out of production.

#### WordPress nginx

The [mwaeckerlin/wordpress-nginx] example prepares WordPress files in a build stage on [mwaeckerlin/very-base] and copies them into `/app`.

The nginx image retains empty PHP files so that nginx can check whether a requested script exists. PHP-FPM holds and executes the actual source; nginx serves the remaining static files.

`${ALLOW_USER}` grants the runtime user write access to `wp-content`, where WordPress stores uploads, plugins and themes. The build environment inherits this helper and `${RUN_USER}` from the image family; [mwaeckerlin/scratch] documents them.

The final stage inherits `CMD`, `ENV`, `USER` and `WORKDIR` from [mwaeckerlin/nginx].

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


#### WordPress PHP-FPM

The [mwaeckerlin/wordpress-php-fpm] example uses the same application layout in `/app`, retaining the PHP source and its dependencies. This keeps nginx's file checks and PHP-FPM's execution paths aligned.

The runtime user writes to `wp-content` and `wp-secrets`. The latter stores the keys and salts generated when the operator supplies no values through the environment.

[`wp-config.php`](https://github.com/mwaeckerlin/wordpress-php-fpm/blob/master/wp-config.php) reads the application settings from the environment and manages `wp-secrets/wp-secrets.php`. PHP performs this initialisation, so startup needs no shell script. The runtime contains no shell.

On the first run, the application generates missing session and cookie keys and salts. Persist both `wp-secrets` and `wp-content` so they survive container recreation.

The final stage sets application defaults and copies `/app`; PHP-FPM startup and the runtime user come from the base image.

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

#### WordPress Compose

Compose connects the nginx and PHP-FPM images with a database. The example below explains the basic pairing. [mwaeckerlin/wordpress] contains the deployment example with separate networks.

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
    networks:
      - default
      - db-network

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

networks:
  default:
  db-network:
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
[pear/pearweb_phars]: https://github.com/pear/pearweb_phars "the PEAR installers that pear.php.net serves"
[mwaeckerlin/wordpress]: https://github.com/mwaeckerlin/wordpress "WordPress deployment"
[mwaeckerlin/wordpress-nginx]: https://github.com/mwaeckerlin/wordpress-nginx "WordPress nginx image"
[mwaeckerlin/wordpress-php-fpm]: https://github.com/mwaeckerlin/wordpress-php-fpm "WordPress PHP-FPM image"
[mwaeckerlin/allow-write-access]: https://github.com/mwaeckerlin/allow-write-access "Fix Write Access in a Docker Volume"
[mwaeckerlin/mailservice]: https://github.com/mwaeckerlin/mailservice "Mailservice deployment"
