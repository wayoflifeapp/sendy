#
# Docker with Sendy Email Campaign Marketing
#

FROM php:8.4-apache AS sendy

ARG SENDY_VER=7.1.8
ARG ARTIFACT_DIR=7.1.8

ENV SENDY_VERSION=${SENDY_VER}

RUN apt -qq update && apt -qq upgrade -y \
  # Install unzip cron
  && apt -qq install -y unzip cron  \
  # Install php extension gettext
  # Install php extension mysqli
  && docker-php-ext-install calendar gettext mysqli \
  # Remove unused packages
  && apt autoremove -y \
  # Drop apt lists to keep the image small
  && rm -rf /var/lib/apt/lists/*

# Copy artifacts
COPY ./artifacts/${ARTIFACT_DIR}/ /tmp

# Install Sendy
RUN unzip /tmp/sendy-${SENDY_VER}.zip -d /tmp \
  && cp -r /tmp/includes/* /tmp/sendy/includes \
  && mkdir -p /tmp/sendy/uploads/csvs \
  && rm -rf /var/www/html \
  && mv /tmp/sendy /var/www/html \
  && chown -R www-data:www-data /var/www \
  # Apache runs as www-data, which now owns uploads, so 777 is not needed
  && chmod -R 755 /var/www/html/uploads \
  && mv /usr/local/etc/php/php.ini-production /usr/local/etc/php/php.ini \
  && rm -rf /tmp/* \
  && echo "\nServerName \${SENDY_FQDN}" > /etc/apache2/conf-available/serverName.conf \
  # Ensure X-Powered-By is always removed regardless of php.ini or other settings.
  && printf "\n\n# Ensure X-Powered-By is always removed regardless of php.ini or other settings.\n\
  Header always unset \"X-Powered-By\"\n\
  Header unset \"X-Powered-By\"\n" >> /var/www/html/.htaccess \
  # E_STRICT is deprecated in PHP 8.4 (and has been a no-op since 8.0)
  && printf "[PHP]\nerror_reporting = E_ALL & ~E_NOTICE & ~E_DEPRECATED\n" > /usr/local/etc/php/conf.d/error_reporting.ini \
  # Hardening: PHP2Shell is reached through session upload progress, which Sendy does not use
  && printf "[PHP]\nexpose_php = Off\nsession.upload_progress.enabled = Off\n" > /usr/local/etc/php/conf.d/zz-security.ini \
  # Never execute PHP from the uploads directory
  && printf '<Directory /var/www/html/uploads>\n  php_admin_flag engine off\n  <FilesMatch "\\.(php|phar|phtml|pht)$">\n    Require all denied\n  </FilesMatch>\n</Directory>\n' > /etc/apache2/conf-available/sendy-uploads.conf

# Apache config
RUN a2enconf serverName sendy-uploads

# Apache modules
RUN a2enmod rewrite headers

# Copy hello-cron file to the cron.d directory
COPY cron /etc/cron.d/cron
# Give execution rights on the cron job
RUN chmod 0644 /etc/cron.d/cron \
  # Apply cron job
  && crontab /etc/cron.d/cron \
  # Create the log file to be able to run tail
  && touch /var/log/cron.log

COPY artifacts/docker-entrypoint.sh /usr/local/bin/
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["apache2-foreground"]

#######################
# XDEBUG Installation
#######################
FROM sendy AS debug
# Install xdebug extension
RUN pecl channel-update pecl.php.net \
  && pecl install xdebug \
  && docker-php-ext-enable xdebug \
  && rm -rf /tmp/pear
