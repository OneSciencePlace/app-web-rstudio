# The shared session files (web/) and the build tools (osp/) come from the kit
# image, app-kit, rather than a copy kept in this repo: a change to them
# reaches this image by bumping this line.
FROM ghcr.io/onescienceplace/app-kit:1.6.1@sha256:0cfdcc938d6aec35e7ac3fef1ce8a5ab2476ed5f7ca6c51b0e0bc4d6765d8772 AS kit

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd

ENV DEBIAN_FRONTEND=noninteractive

# nginx-light and gettext-base (envsubst) are the gate's and the relay's; bash
# is the entrypoint's shell (web/supervise.sh needs `wait -n`); procps has the
# pkill that osp/osp-rstudio stops R sessions with; curl is how the entrypoint
# asks RStudio whether it is up. libnss-wrapper gives RStudio a user name under
# `docker run --user` with a uid that /etc/passwd does not have. locales and
# tzdata: R sorts, prints and handles dates by them.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates bash curl procps \
        nginx-light gettext-base \
        libnss-wrapper locales tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && localedef -i en_US -f UTF-8 en_US.UTF-8

# --- R and RStudio Server ------------------------------------------------------
#
# Both are Posit's .debs, at exact versions, checked against their sha256: R in
# /opt/R/<version>, linked from /usr/local/bin, and the RStudio Server that
# Posit lists for this Ubuntu. This image's version is R's (README.md,
# "Versions").
#
# RStudio's service files are removed: entrypoint.sh starts rserver, as the
# session's user, on a Unix socket.
ARG R_VERSION=4.6.2
ARG R_SHA256=a32545ed879b04c86474b9de0dc33202933cd51dc19a9520b0dbff7c478118d9
ARG RSTUDIO_VERSION=2026.11.1-204
ARG RSTUDIO_SHA256=9119d8a833dc3ffb12c27f66d9f42e35159fdf57da18c640608c82dfa3e8c1d2
ADD --checksum=sha256:${R_SHA256} \
    https://cdn.posit.co/r/ubuntu-2604/pkgs/r-${R_VERSION}_1_amd64.deb /tmp/r.deb
ADD --checksum=sha256:${RSTUDIO_SHA256} \
    https://download2.rstudio.org/server/jammy/amd64/rstudio-server-${RSTUDIO_VERSION}-amd64.deb /tmp/rstudio-server.deb
RUN apt-get update && apt-get install -y --no-install-recommends /tmp/r.deb \
    && ln -s "/opt/R/${R_VERSION}/bin/R" "/opt/R/${R_VERSION}/bin/Rscript" /usr/local/bin/ \
    && apt-get install -y --no-install-recommends /tmp/rstudio-server.deb \
    && rm -rf /var/lib/apt/lists/* /tmp/r.deb /tmp/rstudio-server.deb \
    && rm -rf /etc/systemd /etc/init.d/rstudio-server /lib/systemd/system/rstudio-server.service \
    && mkdir -p "$(R RHOME)/site-library"

# --- packages --------------------------------------------------------------------
#
# The build tools, and this image's own step for them (osp/install.d), which
# installs r-packages.txt. This image installs its own lists with them, as
# every image built on it does: apt.txt (compilers, the libraries R packages
# need, TeX Live) and r-packages.txt.
#
# R_CRAN_DATE: the day whose CRAN the R packages come from (Posit Package
# Manager's snapshot of it), here and, unless the app says otherwise, for
# install.packages() in a session.
COPY --from=kit /app/web/ /app/web/
COPY --from=kit /app/osp/ /app/osp/
COPY osp/hook-dirs osp/cran-repo osp/install-packages.R /app/osp/
COPY osp/install.d/ /app/osp/install.d/
ARG R_CRAN_DATE=2026-12-15
COPY apt.txt r-packages.txt /tmp/osp/
RUN chmod 0755 /app/osp/cran-repo \
    && OSP_CRAN_REPO="$R_CRAN_DATE" /app/osp/install.sh /tmp/osp \
    && rm -rf /tmp/osp

# --- the session -------------------------------------------------------------------

# A .sif is read-only and Apptainer runs as the invoking user, so every path
# RStudio, R and their packages write to has to be somewhere writable. These
# are the image's fallbacks, in /tmp; the entrypoint moves them per session.
ENV HOME=/tmp \
    XDG_CACHE_HOME=/tmp/.cache \
    LANG=en_US.UTF-8 \
    TZ=Etc/UTC

# The nginx gate listens on OSP_APP_PORT, with RStudio behind it on a Unix
# socket. OSP_APP_TOKEN_NAME is deliberately NOT an ENV here. Its value is a
# parameter name, not a secret, but BuildKit's SecretsUsedInArgOrEnv check
# matches on the word TOKEN and warns. web/session-env.sh already defaults it
# to `token`. The gate binds $OSP_APP_BIND, 127.0.0.1 by default; a local
# `docker run -p` needs -e OSP_APP_BIND=0.0.0.0.
ENV OSP_APP_PORT=8787
EXPOSE 8787

# /etc/passwd group-writable so the entrypoint can add an entry for the
# runtime uid when run as `--user "$(id -u):0"`. Read-only under Apptainer,
# which supplies the entry itself.
RUN chmod g=u /etc/passwd /etc/group

# This image's parts of /app/osp (osp/app-web-rstudio.md): what its hooks may
# rely on, the course hook and osp-course-update (a command, for a course's Git
# repositories), its checks, the relay's configuration, and the two scripts
# that run RStudio and its R sessions. Rprofile.site: where
# install.packages() downloads from, and the project to open. logging.conf:
# where RStudio's logs go. rstudio-prefs.json: preferences for everyone, which a
# user's own replace (RStudio's Terminal without WebSockets, so it uses
# RStudio's own HTTP connection).
COPY osp/ /app/osp/
COPY entrypoint.sh /app/entrypoint.sh
# Explicit modes. COPY preserves the build context's permissions, so a checkout
# made under a restrictive umask yields 0600/0700 files that the runtime user --
# `docker run --user`, or any user at all under Apptainer -- cannot even read.
# Git only tracks the exec bit, so this is not something the repo can guarantee.
RUN cat /app/osp/Rprofile.site >> "$(R RHOME)/etc/Rprofile.site" \
    && mkdir -p /etc/rstudio && cp /app/osp/logging.conf /app/osp/rstudio-prefs.json /etc/rstudio/ \
    && chmod -R a+rX /app /etc/rstudio "$(R RHOME)/etc" "$(R RHOME)/site-library" \
    && chmod 0755 /app/entrypoint.sh /app/osp/cran-repo /app/osp/osp-rstudio /app/osp/osp-rsession \
        /app/osp/osp-course-update \
    && ln -s /app/osp/osp-course-update /usr/local/bin/osp-course-update

# Mount points. /data: writable by whoever runs the container, so a run
# without a bind mount still works for a non-root user. /course: where an app
# definition binds a course's material, read-only.
RUN mkdir -p /data /course && chmod 1777 /data && chmod 0755 /course

# Last: this image's checks (R, RStudio's options, the R packages load) and
# the kit's, the hooks parse, the record of this image's own files
# (/app/osp/manifest.sha256), and setuid and setgid bits stripped. Warnings
# only, never a failed build.
RUN /app/osp/finish-build.sh --record-base

WORKDIR /data

ENTRYPOINT ["/app/entrypoint.sh"]
