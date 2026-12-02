# the recipe of the README for a module of a derived image, with xsl, which
# links libraries that the runtime of mwaeckerlin/php-fpm does not carry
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
