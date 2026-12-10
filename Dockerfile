#syntax=docker/dockerfile:1

FROM mautic_upstream AS base

# Worker defaults (can be overridden via environment variables)
ENV DOCKER_MAUTIC_WORKER_MEMORY_LIMIT=128M \
    DOCKER_MAUTIC_WORKER_TIME_LIMIT=3600

# Fail the build if upstream ships without compiled GrapesJS builder assets
# Issue: https://github.com/mautic/docker-mautic/issues/479 (fixed upstream in 7.2.2)
RUN test -d /var/www/html/docroot/plugins/GrapesJsBuilderBundle/Assets/library/js/dist

# Fix base image PHP errors
RUN apt-get update && apt-get install -y libavif15 libxpm4 libwebp7 && rm -rf /var/lib/apt/lists/*

# Copy Apache conf
COPY files/000-default.conf /etc/apache2/sites-available/000-default.conf

# Copy custom web entrypoint with auto install
COPY files/entrypoint_mautic_web.sh /entrypoint_mautic_web.sh

# Copy custom supervisord configuration
COPY files/supervisord.conf /etc/supervisor/conf.d/supervisord.conf

WORKDIR /var/www/html

# Optional: authenticate Composer's GitHub API calls to raise the unauthenticated 60 req/hour
# rate limit to 5000/hour. Safe to leave unset -- Composer just falls back to anonymous requests.
# Pass at build time with, e.g.: GITHUB_TOKEN=ghp_xxx make bake
RUN --mount=type=secret,id=github_token \
    (test -s /run/secrets/github_token && composer config -g github-oauth.github.com "$(cat /run/secrets/github_token)") || true

# Install third-party plugins via Composer
RUN composer require --no-interaction --no-progress --no-scripts \
    firemultimedia/mautic-multi-captcha-bundle \
    druidfi/mautic-altcha-bundle \
    druidfi/mautic-bounce-webhook-bundle

# Do HOTFIX updates with Composer
# robrichards/xmlseclibs: every 3.x release has open advisories and 4.x is unsupported, but
# javer/lightsaml 1.9.0 (via mautic/core-lib -> javer/sp-bundle) still requires ^3.0, also in
# Mautic 7.3.0. Inline alias forces 5.x while satisfying ^3.0. Remove once upstream allows ^5.
# Note: 5.x only accepts SHA-2 signatures and AES-GCM/RSA-OAEP encrypted assertions by default,
# so SAML IdPs that sign with SHA-1 or encrypt with AES-CBC/RSA-1.5 will be rejected.
RUN composer require -W --no-interaction --no-progress --no-scripts \
    "robrichards/xmlseclibs:5.0.0 as 3.1.5"

#RUN composer update --no-interaction --no-progress --no-scripts \
#    "symfony/*" \
#    twig/twig

# Use this to check open security updates with "make bake" locally
RUN composer audit --abandoned=ignore

# NOTE: This must be last step
# Make sure var folder is empty
RUN rm -rf /var/www/html/var && \
    mkdir -p /var/www/html/var && \
    chown -R www-data:www-data /var/www/html/var /var/www/html/docroot/plugins

#
# Base Mautic image v7.2
#
FROM base AS mautic_base_72

# Copy plugins
COPY --chown=www-data:www-data files/7/plugins/DruidXPBundle /var/www/html/docroot/plugins/DruidXPBundle
RUN test -f /var/www/html/docroot/plugins/DruidXPBundle/DruidXPBundle.php

RUN composer audit --no-dev --abandoned=ignore

#
# DXP variant v7.2
#
FROM mautic_base_72 AS mautic_dxp_72

COPY --chown=www-data:www-data files/shared/dxp/favicon.ico /var/www/html/docroot/app/assets/images/favicon.ico
COPY --chown=www-data:www-data files/shared/dxp/logo* /var/www/html/docroot/app/bundles/CoreBundle/Assets/images/
