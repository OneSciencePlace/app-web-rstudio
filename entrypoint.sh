#!/bin/bash
# app-web-rstudio - RStudio Server behind the gate, like every interactive app:
#
#   $OSP_APP_BIND:$OSP_APP_PORT     nginx gate
#   $OSP_APP_SOCK_DIR/app.sock      the relay (nginx): RStudio's redirects, readiness
#   $OSP_APP_SOCK_DIR/rstudio.sock  RStudio Server (rserver), which starts R
#
# RStudio's own sign-in is off. Several processes, so the entrypoint stays and
# supervises them (web/supervise.sh): bash, not sh.
#
# Settings (environment variables; on OSP, the app form's Parameters ->
# Environment variables box; README.md, "Settings"):
#   OSP_RSTUDIO_PROJECT       a project to open at the start: an .Rproj file, or
#                             a folder (its .Rproj file; with none, RStudio
#                             starts in the folder). Relative to the working
#                             directory.
#   OSP_RSTUDIO_IDLE_MINUTES  minutes without activity after which RStudio saves
#                             R's workspace and the session ends. 0 (default):
#                             never.
#   OSP_CRAN_REPO             where install.packages() downloads from: a date, for
#                             CRAN as it was that day; `latest`; or an address.
#   OSP_COURSE_DIR, OSP_SEED_COURSE, OSP_SEED_LINK_MB
#                             a course's material (osp/session.d/40-course.sh).
#   R_LIBS_USER, RSTUDIO_DATA_HOME
#                             where a user's own R packages, and RStudio's record
#                             of the session, go; chosen below when not set.
set -eu
umask 077

# Bulk scratch directory. The scheduler usually hands us a TMPDIR pointing at a
# host path like /scratch/$USER/job.12345 -- and Apptainer does not necessarily
# bind it. Inside the container that path may not exist and the root
# filesystem is read-only, so `mkdir -p "$TMPDIR"` would die with "Read-only
# file system". Try the candidates in order and use the first one we can
# actually write to. Under the OSP run profile the app definition sets
# TMPDIR=<job directory>/tmp, which is bound and writable.
#
# Only bulk data goes here. Sockets and session state go in
# $OSP_APP_SOCK_DIR (created by session-env.sh under /tmp).
_pick_tmpdir() {
    for _d in "${TMPDIR:-}" /tmp "${HOME:-}"; do
        [ -n "$_d" ] || continue
        mkdir -p "$_d" 2>/dev/null || continue
        [ -w "$_d" ] || continue
        printf '%s' "$_d"
        return 0
    done
    return 1
}
_tmpdir_was="${TMPDIR:-}"
TMPDIR="$(_pick_tmpdir)" || {
    echo "[app] no writable scratch directory (tried TMPDIR, /tmp, HOME)" >&2
    exit 1
}
export TMPDIR
if [ -n "$_tmpdir_was" ] && [ "$_tmpdir_was" != "$TMPDIR" ]; then
    echo "[app] TMPDIR=$_tmpdir_was is not writable in this container; using $TMPDIR" >&2
fi

. /app/web/session-env.sh       # OSP_APP_PORT, OSP_APP_BIND, OSP_APP_TOKEN*, OSP_APP_SOCK_DIR; HOME, XDG_CACHE_HOME
. /app/web/supervise.sh         # installs the cleanup trap before anything starts

# What the gate's /healthz asks for: the relay's answer that RStudio is up.
export OSP_APP_HEALTH_PATH="${OSP_APP_HEALTH_PATH:-osp-ready}"

APP_SOCK="$OSP_APP_SOCK_DIR/app.sock"
RSTUDIO_SOCK="$OSP_APP_SOCK_DIR/rstudio.sock"
OSP_WORK_DIR="$PWD"
export OSP_WORK_DIR

# --- the user's name -----------------------------------------------------------
#
# RStudio looks the session's user up by name. Apptainer always supplies the
# passwd entry, and session-env.sh adds one under `docker run --user <uid>:0`.
# Under `--user <uid>:<gid>` there is none, and nss_wrapper stands in: RStudio
# and R read a copy of /etc/passwd with the entry added.
if ! USER=$(id -un 2>/dev/null); then
    USER="${OSP_APP_USER:-ospuser}"
    _nss="$OSP_APP_SOCK_DIR/nss"
    mkdir -p "$_nss"
    { cat /etc/passwd; printf '%s:x:%s:%s::%s:/bin/bash\n' "$USER" "$(id -u)" "$(id -g)" "$HOME"; } > "$_nss/passwd"
    { cat /etc/group; getent group "$(id -g)" >/dev/null || printf '%s:x:%s:\n' "$USER" "$(id -g)"; } > "$_nss/group"
    export NSS_WRAPPER_PASSWD="$_nss/passwd" NSS_WRAPPER_GROUP="$_nss/group" LD_PRELOAD=libnss_wrapper.so
    echo "[app] uid $(id -u) is $USER in this session"
fi
LOGNAME="$USER"
export USER LOGNAME

# --- where R and RStudio write ---------------------------------------------------
#
# Two kinds of home. One that lasts between sessions (a folder per student,
# say): a user's R packages and RStudio's record of the session go where R and
# RStudio always put them, under it. Otherwise the home is small and lasts one
# session, and both go under $TMPDIR, the job directory under the run profile.
# R's temporary files always go under $TMPDIR. A value the job set is kept.
_home_lasts() {
    [ -d "$HOME" ] && [ -w "$HOME" ] || return 1
    case "$HOME/" in /tmp/*|/var/tmp/*|"$OSP_APP_SOCK_DIR"/*) return 1 ;; esac
    case "$(stat -f -c %T "$HOME" 2>/dev/null)" in ''|tmpfs|ramfs) return 1 ;; esac
}
if _home_lasts; then
    echo "[app] the home ($HOME) lasts between sessions: RStudio's settings and a user's R packages are kept there"
else
    case "$TMPDIR" in
        /tmp|/tmp/) ;;          # nothing roomier than the home: the defaults
        *)  : "${R_LIBS_USER:=$TMPDIR/osp-R-library}"
            : "${RSTUDIO_DATA_HOME:=$TMPDIR/${OSP_APP_SOCK_DIR##*/}/rstudio}"
            export R_LIBS_USER RSTUDIO_DATA_HOME ;;
    esac
    echo "[app] the home ($HOME) lasts for this session only"
fi
[ -z "${RSTUDIO_DATA_HOME:-}" ] || mkdir -p "$RSTUDIO_DATA_HOME"
# RStudio's preferences: it watches this folder from its start.
mkdir -p "${RSTUDIO_CONFIG_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/rstudio}" \
    || echo "[app] no folder for RStudio's preferences (above); changes to them will not be saved" >&2

# Where install.packages() downloads from (osp/cran-repo).
if ! OSP_CRAN_REPO=$(/app/osp/cran-repo); then
    OSP_CRAN_REPO=$(/app/osp/cran-repo '')
    echo "[app] OSP_CRAN_REPO is not usable (above); using $OSP_CRAN_REPO" >&2
fi
export OSP_CRAN_REPO

# Session hooks: /app/osp/session.d/*.sh, sourced in name order, before RStudio
# starts. Whatever a hook exports reaches R, its packages and RStudio's
# Terminal. What a hook may rely on: /app/osp/app-web-rstudio.md.
for _hook in /app/osp/session.d/*.sh; do
    [ -f "$_hook" ] || continue
    # shellcheck source=/dev/null
    . "$_hook"
done
cd "$OSP_WORK_DIR"

# The user's R library, made when missing, so install.packages() uses it
# without asking.
_rlib=$(Rscript --no-init-file -e 'cat(path.expand(strsplit(Sys.getenv("R_LIBS_USER"), ":")[[1]][1]))' 2>/dev/null) || _rlib=
if [ -n "$_rlib" ] && mkdir -p "$_rlib" 2>/dev/null; then
    echo "[r] R packages a user installs go in $_rlib, from $OSP_CRAN_REPO"
else
    echo "[r] the user's R library ($_rlib) cannot be made; install.packages() will ask where to install" >&2
fi

# --- RStudio -----------------------------------------------------------------------

RS_DIR="$OSP_APP_SOCK_DIR/rstudio"
mkdir -p "$RS_DIR/data" "$RS_DIR/db"

# The project to open, after the hooks: a course's material is in place.
_start_dir="$OSP_WORK_DIR"
if [ -n "${OSP_RSTUDIO_PROJECT:-}" ]; then
    case "$OSP_RSTUDIO_PROJECT" in
        /*) _p="$OSP_RSTUDIO_PROJECT" ;;
        \~/*) _p="$HOME/${OSP_RSTUDIO_PROJECT#\~/}" ;;
        *)  _p="$OSP_WORK_DIR/$OSP_RSTUDIO_PROJECT" ;;
    esac
    _p="${_p%/}"
    if [ -d "$_p" ]; then
        _start_dir="$_p"
        _rproj=("$_p"/*.Rproj)
        if [ "${#_rproj[@]}" -gt 1 ]; then
            echo "[app] $_p has ${#_rproj[@]} .Rproj files; name one in OSP_RSTUDIO_PROJECT to open it" >&2
        elif [ -f "${_rproj[0]}" ]; then
            printf '%s\n' "${_rproj[0]}" > "$RS_DIR/open-project"
        fi
    elif [ -f "$_p" ] && [ "${_p%.Rproj}" != "$_p" ]; then
        _start_dir="${_p%/*}"
        printf '%s\n' "$_p" > "$RS_DIR/open-project"
    else
        echo "[app] OSP_RSTUDIO_PROJECT: $_p is not a folder or an .Rproj file; RStudio starts in $OSP_WORK_DIR" >&2
    fi
    if [ -f "$RS_DIR/open-project" ]; then
        export OSP_RSTUDIO_OPEN="$RS_DIR/open-project"
        echo "[app] RStudio opens the project $(cat "$RS_DIR/open-project")"
    fi
fi

: "${OSP_RSTUDIO_IDLE_MINUTES:=0}"
case "$OSP_RSTUDIO_IDLE_MINUTES" in
    *[!0-9]*)
        echo "[app] OSP_RSTUDIO_IDLE_MINUTES must be a whole number of minutes, got '$OSP_RSTUDIO_IDLE_MINUTES'; using 0 (never)" >&2
        OSP_RSTUDIO_IDLE_MINUTES=0 ;;
esac

# The R sessions' settings. The two block-suspend=0: a database connection, or
# another object that cannot be saved, does not hold off the idle timeout.
# allow-terminal-websockets=0: RStudio's Terminal talks to the browser over
# RStudio's own HTTP connection.
{
    printf 'session-default-working-dir=%s\n' "$_start_dir"
    printf 'session-default-new-project-dir=%s\n' "$OSP_WORK_DIR"
    printf 'session-timeout-minutes=%s\n' "$OSP_RSTUDIO_IDLE_MINUTES"
    printf 'session-timeout-suspend=1\n'
    printf 'session-connections-block-suspend=0\n'
    printf 'session-external-pointers-block-suspend=0\n'
    printf 'allow-terminal-websockets=0\n'
    printf 'r-cran-repos=%s\n' "$OSP_CRAN_REPO"
} > "$RS_DIR/rsession.conf"
printf 'provider=sqlite\ndirectory=%s\n' "$RS_DIR/db" > "$RS_DIR/database.conf"
od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$RS_DIR/secure-cookie-key"

# rserver starts R sessions with an environment of its own making;
# osp/osp-rsession adds this session's to it.
env -u OSP_APP_TOKEN -0 > "$RS_DIR/rsession-env"

# rserver as the session's user, with no sign-in page (auth-none), for whatever
# uid the session runs as (RStudio otherwise refuses uids below 1000), and
# without its idle sign-out (auth-timeout-minutes).
# Everything it writes for itself goes in the session directory: its data
# directory (the R sessions' sockets are there), pid file, database and the key
# for its cookies, new for each session; its own temporary files too.
# osp/osp-rstudio runs it and stops it with its R sessions. Critical: rserver
# has no log-out of its own; End session in the page's box ends the session, and
# so does quitting R (the power button, q(), the idle timeout), through
# osp/osp-rsession.
osp_spawn critical rstudio osp-rstudio -- env -u OSP_APP_TOKEN TMPDIR="$OSP_APP_SOCK_DIR" \
    /app/osp/osp-rstudio \
    --server-user="$USER" \
    --server-daemonize=0 \
    --server-set-umask=0 \
    --server-pid-file="$RS_DIR/rserver.pid" \
    --server-data-dir="$RS_DIR/data" \
    --database-config-file="$RS_DIR/database.conf" \
    --secure-cookie-key-file="$RS_DIR/secure-cookie-key" \
    --auth-none=1 \
    --auth-minimum-user-id=0 \
    --auth-timeout-minutes=0 \
    --www-socket="$RSTUDIO_SOCK" \
    --rsession-config-file="$RS_DIR/rsession.conf" \
    --rsession-path=/app/osp/osp-rsession \
    --rsession-which-r="$(command -v R)"
_rstudio=$OSP_PID

# The relay, on the socket the gate forwards to.
RELAY_DIR="$OSP_APP_SOCK_DIR/relay"
mkdir -p "$RELAY_DIR"
OSP_APP_SOCK_DIR="$OSP_APP_SOCK_DIR" RELAY_DIR="$RELAY_DIR" \
    envsubst '${OSP_APP_SOCK_DIR} ${RELAY_DIR}' \
    < /app/osp/relay.conf.template > "$RELAY_DIR/nginx.conf"
osp_spawn critical relay nginx -- env -u OSP_APP_TOKEN nginx -e stderr -c "$RELAY_DIR/nginx.conf"

# Do not start the gate until RStudio answers, or the first request gets a
# 502. Up to 60 s: a first start on a cold node can be slow.
_i=0
until curl -fs -m 5 -o /dev/null --unix-socket "$APP_SOCK" http://localhost/osp-ready; do
    osp_alive "$_rstudio" || { echo "[app] RStudio exited during startup" >&2; exit 1; }
    _i=$((_i + 1))
    [ "$_i" -lt 300 ] || { echo "[app] RStudio did not start answering" >&2; exit 1; }
    sleep 0.2
done
echo "[app] RStudio on unix:$RSTUDIO_SOCK, in $_start_dir"

# The gate. token-gate.sh execs nginx, so the registered pid is nginx's.
osp_spawn critical gate nginx -- /app/web/token-gate.sh

osp_supervise
