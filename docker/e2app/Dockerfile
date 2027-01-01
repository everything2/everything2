# What compiling needs: only the stages that build something start from here, so none of it is shipped
FROM ubuntu:26.04 AS build
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl xz-utils libarchive-tools build-essential cmake pkg-config cpanminus ruby ruby-dev libcrypt-dev libssl-dev zlib1g-dev libbrotli-dev libzstd-dev libexpat1-dev libmysqlclient-dev && rm -rf /var/lib/apt/lists/*
# Route tar extraction through bsdtar (libarchive), not GNU tar. Canonical rebuilt the
# ubuntu:26.04 base on 2026-07-16; its GNU tar 1.35 + glibc 2.41 now set modes with
# fchmodat2() -- Linux syscall #452, added in kernel 6.6 (Oct 2023) -- for which the old
# fchmodat has no AT_SYMLINK_NOFOLLOW fallback. CodeBuild's ARM build-host kernel is < 6.6,
# so fchmodat2 returns ENOSYS and every extraction dies ("Cannot mkdir/open: Function not
# implemented"), breaking `cpanm --installdeps` and the Node unpack below. This is a host-
# kernel gap, NOT a Docker-version issue -- it reproduced identically on CodeBuild AL2 3.0,
# AL2023 3.0, and AL2023 4.0. strace confirms bsdtar never calls fchmodat2 (it sets modes at
# mkdir time / via fchmod on an fd -- all universal syscalls), so it extracts fine on the old
# kernel. /usr/local/bin wins on PATH, so cpanm's `tar` and the bare `tar xv` below both
# resolve to bsdtar; cpanm detects bsdtar via `tar --version` and adjusts flags. (#4544)
RUN ln -sf /usr/bin/bsdtar /usr/local/bin/tar
# The entrypoint reads its secrets from S3
RUN gem install --no-document aws-sdk-s3
WORKDIR /var/everything

# What the site runs on: Apache, Perl with ImageMagick, Ruby for the entrypoint, the libraries that our Perl modules are
# linked to, and a few tools for looking around in a running container.
FROM ubuntu:26.04 AS deps
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates tzdata perl perlmagick libheif-plugin-libde265 libalgorithm-diff-perl apache2 libapache2-mod-qos ruby libmysqlclient24 libexpat1 libzstd1 libbrotli1 zlib1g curl vim dnsutils mysql-client procps psmisc && rm -rf /var/lib/apt/lists/*
ENV TZ=Etc/UTC
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

# Core Directories and Apache
RUN mkdir -p /var/libraries /etc/everything /var/mason /var/log/everything /etc/apache2/logs /var/everything
RUN rm -rf /etc/apache2/sites-enabled /etc/apache2/sites-available /etc/apache2/ports.conf /etc/apache2/conf.d /etc/apache2/conf-enabled /etc/apache2/conf-available
# PSGI: Apache is a pure reverse proxy -- no mod_perl, so no `perl` module and
# mpm_event (the base-image default) instead of mpm_prefork. prefork was only
# mandated by mod_perl's lack of thread-safety; event handles proxy connections
# with threads at far lower per-connection cost. (#4234, full PSGI commit)
RUN for i in deflate brotli rewrite authz_core proxy proxy_http mpm_event status qos remoteip headers; do ln -sf ../mods-available/$i.load /etc/apache2/mods-enabled/$i.load; done
RUN chown root:root /etc/everything
RUN chown www-data:www-data /var/mason /var/log/everything /etc/apache2/logs
RUN chmod 0755 /var/mason

WORKDIR /var/everything

# Perl dependencies (only changes when cpanfile or vendor/cache changes). Built apart, so that the image gets the
# libraries without their sources and what they were compiled in.
FROM build AS libraries
COPY ./vendor/cache/ /var/bootstrap/cache/
COPY ./cpanfile /var/bootstrap
# HTML::Parser is first: cpanm goes in any order, and what builds IO::Compress::Brotli asks for a module that isn't in
# vendor/cache unless it finds this one.
RUN cpanm -L /var/libraries --from "/var/bootstrap/cache" --notest HTML::Parser
RUN cpanm -L /var/libraries --from "/var/bootstrap/cache" --installdeps --notest --cpanfile=/var/bootstrap/cpanfile . && rm -rf /root/.cpanm

# Node and its packages, for the dev stage only: production's scripts are bundled on the CodeBuild host and served
# from S3, and nothing in the running site uses Node.
FROM build AS node
ARG ARCH=x64
# Single source of truth for the Node version is /.nvmrc; keep this default in sync with it. devbuild.sh passes it, and
# buildspec.yml installs the same one on the CodeBuild host. Node 24 is Active LTS (Krypton) and ships a current npm
# (11.x) in-box -- no floating `npm install -g npm@latest`, which broke the build when npm 12 dropped Node 20
# (#4488, was #4486).
ARG NODE_VERSION=24.18.0
RUN mkdir /opt/node && curl -L "https://nodejs.org/download/release/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-$ARCH.tar.xz" | xz -cd | tar xv --strip-components=1 -C /opt/node
ENV PATH=/opt/node/bin:$PATH
# Only changes when package.json/package-lock.json changes
COPY package.json package-lock.json ./
# puppeteer's postinstall downloads Chrome (~600 MB) into /root/.cache/puppeteer. Only the
# developer tools in tools/ use it, and they run on the host, so keep it out of the image (#4601).
ENV PUPPETEER_SKIP_DOWNLOAD=true
RUN npm install && rm -rf /root/.npm

# The application, without what only the build needs. In a small stage of its own, for the same reason as the next one.
FROM ubuntu:26.04 AS app
COPY ./ /var/everything
RUN rm -rf /var/everything/vendor

# Commit id for /etc/everything/last_commit, written in a tiny separate stage so the final
# stage needs no RUN after copying the application in (see below). Local builds overwrite it
# from git in the dev stage.
FROM ubuntu:26.04 AS commit
ARG CODEBUILD_RESOLVED_SOURCE_VERSION
RUN printf '%s\n' "${CODEBUILD_RESOLVED_SOURCE_VERSION:-unknown}" > /last_commit

# Stage 2: Final image with application code. This is what CodeBuild ships (--target final).
FROM deps AS final

# Everything below is COPY --link and nothing runs after it. --link layers don't depend on
# the filesystem underneath, so a fresh BuildKit builder working from the registry cache can
# push them without downloading and unpacking the cached deps layers (#4623).
# local/ is kept out by .dockerignore rather than deleted here for the same reason.
COPY --link --from=build /var/lib/gems /var/lib/gems
COPY --link --from=libraries /var/libraries /var/libraries
COPY --link ./etc/templates/* /var/bootstrap/etc/
COPY --link --chmod=755 docker/e2app/apache2_wrapper.rb /etc/everything/
# Only homenode image uploads use ImageMagick: this limits it to the formats we accept
COPY --link docker/e2app/imagemagick-policy.xml /etc/ImageMagick-7/policy.xml
COPY --link --from=app /var/everything /var/everything
COPY --link --from=commit /last_commit /etc/everything/last_commit

EXPOSE 80

CMD ["/etc/everything/apache2_wrapper.rb"]

# Stage 3: local development image -- the default target, so ./docker/devbuild.sh is
# unchanged. CodeBuild builds the production bundles on the host and serves them from S3,
# so only local builds run webpack here; a failure must fail the build (#4599).
FROM final AS dev
COPY --link --from=node /opt/node/ /usr/local/
COPY --link --from=node /var/everything/node_modules/ /var/everything/node_modules/
RUN npx webpack --config etc/webpack.config.js --mode=development
# devbuild.sh passes the commit
ARG GIT_COMMIT=unknown
RUN echo "$GIT_COMMIT" > /etc/everything/last_commit
