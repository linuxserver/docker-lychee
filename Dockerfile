# syntax=docker/dockerfile:1

FROM ghcr.io/sigstore/cosign/cosign:latest AS cosign-bin

FROM rust:1-alpine3.24 AS cpatool-build

RUN apk add --no-cache \
      curl \
      jq \
      make \
      perl && \
    C2PATOOL_VERSION=$(curl -sX GET "https://api.github.com/repos/contentauth/c2pa-rs/releases" \
    | jq -r 'first(.[] | select(.name | contains("c2patool"))).tag_name' | awk -F'v' '{print $2}') && \
    cargo install c2patool --version "${C2PATOOL_VERSION}" --locked --root /build && \
    mkdir -p /opt/c2patool && \
    cp /build/bin/c2patool /opt/c2patool/c2patool && \
    strip /opt/c2patool/c2patool && \
    /opt/c2patool/c2patool --version

FROM ghcr.io/linuxserver/baseimage-alpine-nginx:3.24

# set version label
ARG BUILD_DATE
ARG VERSION
ARG LYCHEE_VERSION
LABEL build_version="Linuxserver.io version:- ${VERSION} Build-date:- ${BUILD_DATE}"
LABEL maintainer="hackerman"

RUN --mount=type=bind,from=cosign-bin,source=/ko-app/cosign,target=/usr/local/bin/cosign \
    --mount=type=bind,source=/lychee.pub,target=/config/lychee.pub \
  echo "**** install runtime packages ****" && \
  apk add --no-cache --upgrade \
    exiftool \
    ffmpeg \
    gd \
    grep \
    imagemagick \
    jpegoptim \
    php85-bcmath \
    php85-dom \
    php85-exif \
    php85-gd \
    php85-intl \
    php85-ldap \
    php85-mysqli \
    php85-pdo_mysql \
    php85-pdo_pgsql \
    php85-pdo_sqlite \
    php85-pecl-imagick \
    php85-pecl-redis \
    php85-pgsql \
    php85-sodium \
    php85-sqlite3 \
    php85-tokenizer \
    postgresql16-client \
    unzip && \
  echo "**** configure php-fpm to pass env vars ****" && \
  sed -E -i 's/^;?clear_env ?=.*$/clear_env = no/g' /etc/php85/php-fpm.d/www.conf && \
  if ! grep -qxF 'clear_env = no' /etc/php85/php-fpm.d/www.conf; then echo 'clear_env = no' >> /etc/php85/php-fpm.d/www.conf; fi && \
  echo "**** install lychee ****" && \
  if [ -z "${LYCHEE_VERSION}" ]; then \
    LYCHEE_VERSION=$(curl -sX GET "https://api.github.com/repos/LycheeOrg/Lychee/releases/latest" \
    | jq -r '.tag_name'); \
  fi && \
  curl -o \
    /tmp/lychee.zip -L \
    "https://github.com/LycheeOrg/Lychee/releases/download/${LYCHEE_VERSION}/Lychee.zip" && \
  curl -o \
    /tmp/lychee.zip.sigstore.json -L \
    "https://github.com/LycheeOrg/Lychee/releases/download/${LYCHEE_VERSION}/Lychee.zip.sigstore.json" && \
  cosign verify-blob --key /config/lychee.pub --bundle /tmp/lychee.zip.sigstore.json /tmp/lychee.zip && \
  unzip -q /tmp/lychee.zip -d /app && \
  mv /app/Lychee /app/www && \
  echo "**** install composer dependencies ****" && \
  composer install \
    -d /app/www \
    --no-interaction \
    --no-dev \
    --prefer-dist && \
  echo "**** remove bloat ****" && \
  find . -wholename '*/[Tt]ests/*' -delete && \
  find . -wholename '*/[Tt]est/*' -delete && \
  rm -rf /app/www/storage/framework/cache/data/* && \
  rm -rf /app/www/storage/framework/sessions/* && \
  rm -rf /app/www/storage/framework/views/* && \
  rm -rf /app/www/storage/logs/* && \
  printf "Linuxserver.io version: ${VERSION}\nBuild-date: ${BUILD_DATE}" > /build_version && \
  echo "**** cleanup ****" && \
  rm -rf \
    /tmp/* \
    $HOME/.cache \
    $HOME/.composer \
    $HOME/.npm

COPY --from=cpatool-build /opt/c2patool/c2patool /usr/local/bin/c2patool

# copy local files
COPY root/ /

# ports and volumes
EXPOSE 80 443
VOLUME /config
