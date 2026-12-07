# Setting global arguments
ARG BUNDLE_WITHOUT=development:test
ARG BUNDLE_DEPLOYMENT=true

FROM ruby:4.0.10-slim AS build-env

# include global args
ARG BUNDLE_WITHOUT
ARG BUNDLE_DEPLOYMENT
ARG TARGETARCH

LABEL org.opencontainers.image.authors='pglombardo@hey.com'

# Debian/glibc, not ruby:4.0.10-alpine (musl): that exact tag's Ruby build crashes loading the
# `date` default gem -- "Error relocating date_core.so: __isoc23_strtoul: symbol not found".
# That symbol is a glibc-only C23 strtoul variant that does not exist in musl at all (confirmed
# via nm/strings against the image's own libc), and it reproduces identically even after forcing
# `date` to compile from source (bundle config force_ruby_platform) -- the mismatch is baked into
# that Ruby build itself, not fixable from the Gemfile/bundler side. See
# docs/homelab-test-runbook.md's "Por que Debian, não Alpine" section for the full diagnosis.
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    build-essential \
    libpq-dev \
    default-libmysqlclient-dev \
    libsqlite3-dev \
    libxml2-dev \
    libxslt1-dev \
    zlib1g-dev \
    tzdata \
    libyaml-dev \
    pkg-config \
    libssl-dev \
    libffi-dev \
    curl \
    xz-utils \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# Debian trixie's own nodejs package is still Node 20; package.json requires >=22. Install the
# official tarball directly rather than pull in nodesource/apt-key machinery for one version bump.
RUN curl -fsSL https://nodejs.org/dist/v22.22.0/node-v22.22.0-linux-x64.tar.xz -o /tmp/node.tar.xz \
    && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 \
    && rm /tmp/node.tar.xz \
    && corepack enable \
    && corepack prepare yarn@1.22.22 --activate

ENV APP_ROOT=/opt/PasswordPusher
ENV RACK_ENV=production RAILS_ENV=production

WORKDIR ${APP_ROOT}

# Copy dependency files first for better layer caching
COPY Gemfile Gemfile.lock ./

# Install Ruby dependencies into a persistent BuildKit cache mount so a
# Gemfile.lock bump only fetches/compiles the gems that changed, then copy the
# result into vendor/bundle (the cache mount itself is never part of the image).
# The cache is keyed per-arch (and "-glibc", so an old alpine/musl-built cache from before this
# base-image switch is never reused -- native extensions from one libc are not valid on the
# other) so native extensions are never shared across incompatible platforms. TARGETARCH is
# declared in this stage above. CI persists the mount between runs via buildkit-cache-dance.
# build.sqlite3 "--enable-system-libraries": sqlite3 otherwise vendors and compiles its own copy
# of SQLite from source -- expensive (and prone to swap-thrashing on RAM-constrained hosts) when
# libsqlite3-dev is already installed above.
# jobs 1: bundler's default (one job per core) compiles multiple native-extension gems
# concurrently; on a small CI runner or homelab host that's enough parallel `cc1`/`gcc` processes
# to OOM-kill the build (observed: exit 137 on a 2GB host). Serializing costs build time, not
# correctness, so it's the safer default regardless of host size.
RUN --mount=type=cache,id=bundle-${TARGETARCH}-glibc,target=/cache/bundle,sharing=locked \
    bundle config set without "${BUNDLE_WITHOUT}" \
    && bundle config set build.sqlite3 "--enable-system-libraries" \
    && bundle config set jobs 1 \
    && bundle config set deployment "${BUNDLE_DEPLOYMENT}" \
    && BUNDLE_PATH=/cache/bundle bundle install \
    && BUNDLE_PATH=/cache/bundle bundle clean --force \
    && mkdir -p vendor \
    && cp -a /cache/bundle vendor/bundle \
    && rm -rf vendor/bundle/ruby/*/cache \
    && rm -rf vendor/bundle/ruby/*/bundler/gems/*/.git \
    && find vendor/bundle/ruby/*/gems/ -name "*.c" -delete \
    && find vendor/bundle/ruby/*/gems/ -name "*.o" -delete

# Copy Node.js dependency files
COPY package.json yarn.lock ./

# Install Node.js dependencies - this layer will be cached unless package.json changes
RUN yarn install --frozen-lockfile

# Copy source code - this should be done as late as possible
COPY ./ ${APP_ROOT}/

# Full multi-theme CSS (build_themes.js) runs during assets:precompile.
# See config/application.rb for the CSS build policy.

# SECRET_KEY_BASE must be set at runtime via environment variable
# Do NOT hardcode secrets in Docker images for security reasons.
# Users should generate their own secret_key_base:
#    bundle exec rails secret
# Then set it when running the container:
#    docker run -e SECRET_KEY_BASE=<your-secret> ...

# Precompile bootsnap cache. Native arm64 builds do not hit the QEMU-only
# bootsnap bug (Shopify/bootsnap#495), so run this on every architecture.
# TARGETARCH is a BuildKit builtin; it must be declared in this stage to be set.
RUN echo "Precompiling bootsnap for ${TARGETARCH:-unknown}" && \
    SECRET_KEY_BASE_DUMMY=1 bundle exec bootsnap precompile --gemfile && \
    SECRET_KEY_BASE_DUMMY=1 bundle exec bootsnap precompile app/ lib/

# Precompile Rails assets - this layer will be rebuilt when assets change
RUN SECRET_KEY_BASE_DUMMY=1 bundle exec rails assets:precompile

RUN rm -rf tmp/cache tmp/pids tmp/sockets app/assets/images/features

################## Build done ##################

FROM ruby:4.0.10-slim AS app

# include global args
ARG BUNDLE_WITHOUT
ARG BUNDLE_DEPLOYMENT

LABEL maintainer='pglombardo@hey.com'

# Install runtime packages in single layer for better caching
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    curl \
    ca-certificates \
    libpq5 \
    default-mysql-client \
    tzdata \
    xz-utils \
    libjemalloc2 \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL https://nodejs.org/dist/v22.22.0/node-v22.22.0-linux-x64.tar.xz -o /tmp/node.tar.xz \
    && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 \
    && rm /tmp/node.tar.xz \
    && corepack enable \
    && corepack prepare yarn@1.22.22 --activate

# Create a user and group to run the application
ARG UID=1000
ARG GID=1000

# Set environment variables
# C.UTF-8, not en_US.UTF-8: Debian doesn't ship that locale pre-generated (would need the
# `locales` package + `locale-gen`, just to get the same UTF-8 encoding C.UTF-8 already gives
# for free) -- using en_US.UTF-8 here printed "cannot set locale" warnings on every boot.
ENV LC_CTYPE=C.UTF-8 LC_ALL=C.UTF-8
ENV APP_ROOT=/opt/PasswordPusher
ENV RACK_ENV=production RAILS_ENV=production
# LD_PRELOAD for libjemalloc is resolved at runtime in entrypoint.sh, not hardcoded here: its
# path is architecture-specific (e.g. /usr/lib/x86_64-linux-gnu/... vs .../aarch64-linux-gnu/...
# on Debian/glibc), and this image is built for more than one.
ENV SOLID_QUEUE_SUPERVISOR_MODE=async

WORKDIR ${APP_ROOT}

# Create user and set permissions in single layer
RUN groupadd -g "${GID}" pwpusher \
  && useradd -m -u "${UID}" -g pwpusher pwpusher

# SECRET_KEY_BASE must be set at runtime via environment variable
# The entrypoint script will validate or generate one if missing

# Copy application from build stage
COPY --from=build-env --chown=pwpusher:pwpusher ${APP_ROOT} ${APP_ROOT}

# Configure bundle for production
RUN bundle config set without "${BUNDLE_WITHOUT}" \
    && bundle config set deployment "${BUNDLE_DEPLOYMENT}"

# Make sure that the storage directory exists
RUN mkdir -p ${APP_ROOT}/storage/db && chown -R pwpusher:pwpusher ${APP_ROOT}/storage

# Copy and setup entrypoints in single layer
COPY containers/docker/entrypoint.sh /usr/local/bin/docker-entrypoint
COPY containers/docker/worker-entrypoint.sh /usr/local/bin/docker-worker-entrypoint
RUN chmod +x /usr/local/bin/docker-entrypoint /usr/local/bin/docker-worker-entrypoint

# Clean up unnecessary files
RUN rm -rf ${APP_ROOT}/.do \
      ${APP_ROOT}/.github \
      ${APP_ROOT}/app.json \
      ${APP_ROOT}/bin/move_up_stable_tag.sh \
      ${APP_ROOT}/containers \
      ${APP_ROOT}/test

RUN touch /opt/PasswordPusher/.env.production && chown pwpusher:pwpusher /opt/PasswordPusher/.env.production

USER pwpusher
EXPOSE 80 443 5100
ENTRYPOINT ["/usr/local/bin/docker-entrypoint"]

FROM app AS worker
ENV PWP_WORKER=true
USER pwpusher
ENTRYPOINT ["/usr/local/bin/docker-worker-entrypoint"]

FROM app AS public-gateway
ENV PWP_PUBLIC_GATEWAY=true
USER pwpusher
EXPOSE 80 443 5100
ENTRYPOINT ["/usr/local/bin/docker-entrypoint"]

# Last stage is the default target, so `docker build -f containers/docker/Dockerfile .`
# still produces the pwpush image.
FROM app AS pwpush
