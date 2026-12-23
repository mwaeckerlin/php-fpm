ARG PHP_IMAGE=php:fpm-alpine

# published as mwaeckerlin/php-fpm:build: the PHP of the runtime with its modules,
# install-php-extensions, phpize and the headers, for images that compile a module of their own
FROM ${PHP_IMAGE} AS build
RUN apk upgrade --no-cache --purge --clean-protected
# the official image ships PEAR up to PHP 8.5 only; pecl and `require 'PEAR.php'` need it; only a
# build without pecl downloads the PEAR installer, from the source repository of the one pear.php.net
# serves; the installer ends with success without installing anything when it gets an empty file, so
# an answer without a phar is retried like an unreachable server, with waits that double up to 5 minutes
RUN if ! command -v pecl > /dev/null; then \
        url=https://raw.githubusercontent.com/pear/pearweb_phars/master/install-pear-nozlib.phar \
        installer=/tmp/install-pear-nozlib.phar wait=5 \
        && until curl -fsSL -o "${installer}" "${url}" \
                 && [ -s "${installer}" ] && grep -qF '__HALT_COMPILER();' "${installer}"; do \
            echo "no PEAR installer from ${url}, next try in ${wait}s"; \
            sleep "${wait}"; wait=$((wait * 2)); \
            if [ "${wait}" -gt 300 ]; then wait=300; fi; \
        done \
        && php -n -dshort_open_tag=0 -dopen_basedir= -derror_reporting=1803 -dmemory_limit=-1 "${installer}" \
            -d "$(php-config --prefix)/lib/php" -b "$(php-config --prefix)/bin" \
        && pecl version && rm -rf /tmp/pear "${installer}"; \
    fi
# PHP modules, override at build time to reduce / extend.
ARG PHP_MODULES="apcu bcmath bz2 exif gd gettext gmp imagick intl ldap mbstring mysqli pcntl pdo_mysql redis sysvsem zip"
ADD --chmod=0755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions \
    /usr/local/bin/install-php-extensions
# module[-version]=repository@branch[:configure-option]: a module whose PECL release does not compile
# with the PHP of the image (PHP 8.6) comes from that branch, through install-php-extensions, or, where
# pecl refuses the branch (a -dev version, a submodule the GitHub archive lacks), through
# docker-php-ext-install; without a version, install-php-extensions answers the configure questions of
# redis for the release pecl.php.net names as stable, while pecl installs the newest release, so
# redis-stable installs exactly the release the answers are for
ARG PHP_MODULE_SOURCES="apcu=krakjoe/apcu@master imagick=Imagick/imagick@master redis-stable=phpredis/phpredis@develop:--enable-redis"
# PHP's Makefile has a variable PHP_MODULES of its own; pecl.php.net times out under load;
# install-php-extensions skips a module that is already there
RUN modules="${PHP_MODULES}" sources="${PHP_MODULE_SOURCES}" && unset PHP_MODULES PHP_MODULE_SOURCES \
    && for attempt in 1 2 3 4 5 6 7 8 9 10; do \
        for entry in ${sources}; do \
            spec="${entry%%=*}" source="${entry#*=}" options="" \
            && name="${spec%%-*}" \
            && case "${source}" in *:*) options="${source#*:}" source="${source%%:*}" ;; esac \
            && case " ${modules} " in *" ${name} "*) \
                install-php-extensions "${spec}" \
                || install-php-extensions "${source}" \
                || { rm -rf "/tmp/${name}" && mkdir "/tmp/${name}" \
                     && curl -fsSL "https://codeload.github.com/${source%@*}/tar.gz/${source##*@}" | tar xz -C "/tmp/${name}" --strip-components=1 \
                     && docker-php-ext-configure "/tmp/${name}" ${options} \
                     && docker-php-ext-install "/tmp/${name}" && rm -rf "/tmp/${name}"; } \
                || { sleep 90; continue 2; } ;; esac; \
        done; \
        install-php-extensions ${modules} && exit 0; sleep 90; done; exit 1
RUN case " $PHP_MODULES " in *" imagick "*) apk add --no-cache imagemagick-svg librsvg ;; esac

FROM build AS files
RUN rm -f /usr/local/etc/php-fpm.d/*.conf /usr/local/etc/php-fpm.conf.default
COPY php-fpm.conf /usr/local/etc/php-fpm.conf
COPY www.conf /usr/local/etc/php-fpm.d/www.conf
# fatal_error_backtraces exists from PHP 8.5; an older php-fpm logs an error for a pool setting it does not know
RUN if php -r 'exit(ini_get("fatal_error_backtraces") === false ? 0 : 1);'; then sed -i '/fatal_error_backtraces/d' /usr/local/etc/php-fpm.d/www.conf; fi
COPY php.ini /usr/local/etc/php/php.ini
RUN ln -s /usr/local/sbin/php-fpm /usr/sbin/php-fpm && ln -s /usr/local/bin/php /usr/bin/php
RUN tar cph \
    /usr/local/sbin/php-fpm /usr/local/bin/php /usr/local/lib/php /usr/local/etc/php \
    /usr/local/etc/php-fpm.conf /usr/local/etc/php-fpm.d /tmp \
    /etc/ssl/certs /etc/ssl/cert.pem /etc/ssl/openssl.cnf /etc/ssl/ct_log_list.cnf /usr/share/icu \
    /usr/share/ImageMagick* /etc/ImageMagick* /usr/lib/ImageMagick* \
    /etc/fonts /usr/share/fontconfig \
    $(for f in /usr/local/sbin/php-fpm /usr/local/bin/php /usr/local/lib/php/extensions/*/*.so /usr/lib/ImageMagick*/modules*/coders/*.so; do \
    ldd $f | sed -n 's,.* => \([^ ]*\) .*,\1,p'; \
    done 2> /dev/null) 2> /dev/null \
    | tar xpC /root/
RUN tar cp /usr/sbin/php-fpm /usr/bin/php | tar xpC /root/

FROM mwaeckerlin/scratch
ENV CONTAINERNAME="php-fpm"
ENV MEMORY_LIMIT="512M" \
    UPLOAD_MAX_FILESIZE="10G" \
    POST_MAX_SIZE="100G" \
    MAX_FILE_UPLOADS="1000" \
    MAX_EXECUTION_TIME="30" \
    MAX_INPUT_TIME="60" \
    MAX_CHILDREN="50" \
    OPCACHE_MEMORY_CONSUMPTION="128" \
    OPCACHE_INTERNED_STRINGS_BUFFER="32"
WORKDIR /app
EXPOSE 9000
# no -R: the image runs as ${RUN_USER}; refusing to start as root is intended
ENTRYPOINT [ "/usr/sbin/php-fpm", "-F", "-O" ]
HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
    CMD ["/usr/bin/php", "/usr/local/bin/health.php"]
COPY --from=files /root /
COPY --chmod=644 fastcgi.php health.php /usr/local/bin/
