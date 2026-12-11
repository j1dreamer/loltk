FROM php:8.3-fpm-alpine

RUN docker-php-ext-install pdo_mysql pdo_sqlite \
    && mkdir -p /var/lib/ttyx-auth \
    && chown -R www-data:www-data /var/lib/ttyx-auth

WORKDIR /var/www/html
COPY index.php /var/www/html/index.php

EXPOSE 9000
