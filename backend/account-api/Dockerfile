FROM php:8.3-fpm-alpine

RUN apk add --no-cache sqlite-libs \
    && apk add --no-cache --virtual .sqlite-build-deps sqlite-dev \
    && docker-php-ext-install pdo_mysql pdo_sqlite \
    && apk del .sqlite-build-deps \
    && mkdir -p /var/lib/ttyx-auth \
    && chown -R www-data:www-data /var/lib/ttyx-auth

WORKDIR /var/www/html
COPY index.php /var/www/html/index.php

EXPOSE 9000
