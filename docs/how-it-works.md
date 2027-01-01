# How app-web-rstudio works

The design of the image, for people changing it or building an image on it.
The shared session files it uses (the gate, the session directory, the
supervisor) are described in
[app-kit's `web/README.md`](https://github.com/OneSciencePlace/app-kit/blob/main/web/README.md),
which is also in the image at `/app/web/README.md`.

## The shape

```
browser ──▶ $OSP_APP_BIND:$OSP_APP_PORT       the gate (nginx)
                       │
                       ▼
            $OSP_APP_SOCK_DIR/app.sock        the relay (nginx)
                       │
                       ▼
            $OSP_APP_SOCK_DIR/rstudio.sock    RStudio Server (rserver)
                       │
                       ▼
                    rsession                  R, started when the page opens
```

The gate listens on the session's TCP port; the rest are Unix sockets in the
session directory, `$OSP_APP_SOCK_DIR`.

**The relay** (`osp/relay.conf.template`) makes RStudio's redirects relative,
so they work on `http://localhost:8787` as on a session's `https://` address,
and puts a local address's port back into the `Host` header. It also answers
`/osp-ready`, which the gate's `/healthz` asks for: `200` once RStudio answers
its first page. And it notes when RStudio is asked to terminate R (below).

## The session's processes

`entrypoint.sh` stays and watches them through the kit's `web/supervise.sh`:

| Process | Role | If it exits |
|---|---|---|
| `osp-rstudio` | runs `rserver`, and stops it together with the R sessions it started | the session ends (`1`) |
| nginx (relay) | between the gate and RStudio | the session ends (`1`) |
| nginx (gate) | the session's address | the session ends (`1`) |

**End session**, in the box the kit adds to the page, ends the session with
status `0`; SIGTERM with `143`, SIGINT with `130`.

**Quitting R** ends it with `0` too: RStudio's power button (Session > Quit
Session), `q()` in the Console, or the idle timeout. R saves its workspace if it
is asked to and exits with `0`; `osp/osp-rsession`, which runs it, then asks the
supervisor to end the session. When R is to start again (Restart R; a project
opened, switched or closed) it exits with another status, and RStudio stays.
Terminate R exits with `0` as well, so the relay notes that request, and RStudio
stays then too. So it does after `q(status = 1)`.

## RStudio Server

`rserver` is Posit's `.deb`, checked against its sha256; its service files are
removed. `entrypoint.sh` runs it as the session's user with:

- `--auth-none=1` and `--server-user=$USER`: no sign-in page. RStudio looks the
  user up by name, so the uid needs a passwd entry: Apptainer always makes one,
  and `docker run --user <uid>:0` lets the kit add it. Under
  `--user <uid>:<gid>` there is none, and `nss_wrapper` gives RStudio and R a
  copy of `/etc/passwd` that has it;
- `--auth-minimum-user-id=0`: RStudio otherwise refuses uids below 1000;
  `--auth-timeout-minutes=0`: no idle sign-out;
- `--www-socket` on `rstudio.sock`; `--server-daemonize=0`, so the supervisor
  watches it; `--server-set-umask=0`, so files keep the session's `umask 077`;
- its data directory, pid file, SQLite database and cookie key (new each
  session) in `$OSP_APP_SOCK_DIR/rstudio`;
- `--rsession-config-file`, a file there with the R sessions' settings: the
  folder to start in, the idle timeout and the CRAN address;
- `--rsession-path=/app/osp/osp-rsession`. `rserver` starts R with an
  environment of its own making; this script adds the session's to it, hooks'
  settings included, and runs `rsession`.

RStudio Server's log goes to the session's log, and an R session's to a file, in
`log/` under RStudio's record of the session (`/etc/rstudio/logging.conf`).

`/etc/rstudio/rstudio-prefs.json` holds preferences for every user, which a
user's own replace: `terminal_websockets` is off, so RStudio's Terminal uses
RStudio's own HTTP connection. A user turns it on in Tools > Global Options >
Terminal; RStudio then opens a TCP port on the machine's loopback for it.

## R and its packages

R is Posit's `.deb`, in `/opt/R/4.6.2`, with `R` and `Rscript` linked from
`/usr/local/bin`. The image's packages are in its site library. They come from
Posit Package Manager's snapshot of one day (`R_CRAN_DATE` in the
`Dockerfile`), which has ready-built packages for this Ubuntu; the address is
kept in `/app/osp/r-repo`, and `install.packages()` in a session uses the same
one unless `OSP_CRAN_REPO` says otherwise. `Rprofile.site` sets that, for R in
RStudio, in the Terminal and in scripts.

The language is `en_US.UTF-8` and the time zone `Etc/UTC`; `LANG` and `TZ`
change them.

## Where files go

| What | Where |
|---|---|
| your files | the working directory: `/data` under Docker (with `-v "$PWD:/data"`), the job directory under Apptainer |
| sockets, RStudio Server's own files | `$OSP_APP_SOCK_DIR`, a fresh folder under `/tmp` |
| R's temporary files | `$TMPDIR` |
| caches | a folder of the session's under `$TMPDIR` (`XDG_CACHE_HOME`), removed at the end |
| packages you install (`R_LIBS_USER`) | a home that lasts: R's default, `~/R/...`. Otherwise `$TMPDIR/osp-R-library` |
| RStudio's record of the session: open files, history, an R session saved when idle (`RSTUDIO_DATA_HOME`) | a home that lasts: RStudio's default, `~/.local/share/rstudio`. Otherwise `$TMPDIR/<session>/rstudio` |
| RStudio's preferences | `~/.config/rstudio` |

**A home that lasts** is recognized, not configured: a writable home that is
not under `/tmp` or the session directory and not in memory, which is what
`--home <folder>` (or a Docker volume at the home) gives. The start-up log says
which it is. Under the run profile without one, the home is small and in
memory, so what can grow goes under `$TMPDIR`, the job directory.

A scheduler's `/scratch/$USER/job.N` is a host path Apptainer may not bind, so
the entrypoint tries `$TMPDIR`, `/tmp` and `$HOME` in turn and says on stderr
which it used.

## Opening a project

`OSP_RSTUDIO_PROJECT` is read after the session hooks, so it can name something
a course's material brings. The first R session opens the project; closing it,
or opening another, is respected from then on. With a home that lasts, RStudio
goes back to the project that was open last, and `OSP_RSTUDIO_PROJECT` then
does nothing.

## A course's material

`osp/session.d/40-course.sh` looks at what is in `OSP_COURSE_DIR`. Plain
folders and files are copied, never over what exists. For a bare Git repository
it runs `osp-course-update` (`/app/osp/osp-course-update`, linked from
`/usr/local/bin`):

- the first time, a clone of the branch the repository's `HEAD` names, with
  its latest commit only, into a folder of the repository's name;
- after that, a fetch and `git merge -Xours`. Before the merge, course files
  that were deleted are put back, files of the user's own that are in the way
  are renamed, and the user's changes are committed in the folder, as
  `osp-course-update`. With nothing new in the repository, nothing is committed.

It reads the repository from the mounted folder, not from the folder's
`origin`, so the session needs no network for it. A folder that nbgitpuller
made in JupyterLab is updated in the same way. A folder of that name that is
not a Git repository is left alone. What happened is in the session's log, in
lines starting `[course]`, and on the screen when the command is run in the
Terminal; a repository that cannot be brought in does not stop the session.

## The idle timeout

With `OSP_RSTUDIO_IDLE_MINUTES` above `0`, RStudio saves an idle R session's
objects to disk (with its record of the session, above) and stops R, and the
session ends with status `0`: on OSP, the job is Finished. An open browser tab
does not count as activity. R running code, or a background job, is not idle.
Objects that R cannot save (a database connection, a Python object) are lost, as
when R quits. With a home that lasts, RStudio brings the saved objects back in
the next session; otherwise they are in the job directory.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `OSP_APP_PORT` | `8787` | the one TCP port, the gate's |
| `OSP_APP_BIND` | `127.0.0.1` | the address the gate listens on; `0.0.0.0` only for a local `docker run -p`, or inside a Docker job's own network |
| `OSP_APP_TOKEN` | made up, and printed | the session's token, from the environment |
| `OSP_APP_TOKEN_NAME` | `token` | the URL parameter the token arrives in |
| `OSP_APP_HEALTH_PATH` | `osp-ready` | what the gate's `/healthz` asks the relay for |
| `OSP_RSTUDIO_PROJECT` | not set | the project or folder RStudio opens |
| `OSP_RSTUDIO_IDLE_MINUTES` | `0` | the idle timeout, which ends the session; `0`: none |
| `OSP_CRAN_REPO` | the address in `/app/osp/r-repo` | a date, `latest` or an address (`osp/cran-repo`) |
| `OSP_COURSE_DIR` | `/course` | where a course's material is mounted, read-only |
| `OSP_SEED_COURSE` | `1` | bring it into the working directory at the start ([below](#a-courses-material)); `0` to skip |
| `OSP_SEED_LINK_MB` | `10` | course files larger than this (MB) are linked, not copied |
| `R_LIBS_USER`, `RSTUDIO_DATA_HOME` | see "Where files go" | set by the job, they are kept |
| `OSP_RSTUDIO_STOP_SECONDS` | `2` | how long R sessions get to finish when the session ends |
| `OSP_APP_USER` | `ospuser` | the user name when the uid has none ([local-testing.md](local-testing.md#why---user)) |
| `TMPDIR`, `XDG_CACHE_HOME` | per session | large temporary files and caches; set them for a home that lasts |

`OSP_APP_SOCK_DIR` is set at start-up.
