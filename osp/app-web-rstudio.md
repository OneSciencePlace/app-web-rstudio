# Building on app-web-rstudio

app-web-rstudio is the base image of OSP's RStudio apps. An image built on it
adds R packages with a list of names, and a few small files if it needs them;
the session itself stays the base's. This file is in the image, at
`/app/osp/app-web-rstudio.md`; how the build tools work is in
`/app/osp/README.md`.

```dockerfile
FROM ghcr.io/onescienceplace/app-web-rstudio:<version>@sha256:<digest>
COPY . /tmp/osp/
RUN /app/osp/install.sh /tmp/osp
# your own build steps, if any
RUN /app/osp/finish-build.sh          # always the last line
```

## Your folder

| File or folder | What it does |
|---|---|
| `r-packages.txt` | R packages, one name per line: a CRAN package, or `bioc/<name>` for a Bioconductor one. `#` starts a comment |
| `apt.txt` | Ubuntu 26.04 packages, by name, when an R package needs a system library or program |
| `session.d/` | hooks: small bash files run at the start of every session, before RStudio (below) |

**Versions** are not in the list: every package comes from CRAN as it was on
one day, the same day as the base's own. For another day, or another
repository:

```dockerfile
RUN OSP_CRAN_REPO=2027-01-15 /app/osp/install.sh /tmp/osp
```

The base's packages are then brought to that day too, and `install.packages()`
in a session uses it. Bioconductor packages come from the release that goes
with this R; `R_BIOC_VERSION=<release>` in the same line names another.

The build fails when a package cannot be installed or loaded, and says which.

## Hooks

A hook is a bash file, `NN-name.sh`, sourced by the entrypoint (bash, with
`set -eu` and `umask 077`) from the working directory. Use one to set an
environment variable a package needs, or to copy files into the working
directory. Whatever it exports reaches R, its packages and RStudio's Terminal.
How a hook is written is in `/app/osp/README.md`.

The base's own is `40-course.sh`, a course's material (`README.md`): it copies
plain folders, and runs `osp-course-update` for Git repositories (since
4.6.2-osp3).
**Yours: 50 to 79.** A hook with the same name as one of the base's replaces
it, with a warning at build.

### What a hook may rely on (since 4.6.2-osp1)

| | |
|---|---|
| functions | `osp_spawn`, `osp_start`, `osp_register`, `osp_alive` (the kit's supervisor, `/app/web/supervise.sh`), `osp_secret_file` (`/app/web/session-env.sh`) |
| variables | `OSP_WORK_DIR` (the working directory), `OSP_APP_SOCK_DIR` (the session directory), `HOME`, `TMPDIR`, `USER`, `OSP_CRAN_REPO`, and `R_LIBS_USER` and `RSTUDIO_DATA_HOME` when they are set |
| what it may set | `OSP_RSTUDIO_PROJECT` and `OSP_RSTUDIO_IDLE_MINUTES`, read after the hooks |

An example, a project that comes with the image:

```bash
# session.d/60-project.sh
if [ ! -e "$OSP_WORK_DIR/analysis" ]; then
    cp -r /app/analysis "$OSP_WORK_DIR/analysis"
fi
: "${OSP_RSTUDIO_PROJECT:=analysis}"
```

Nothing else of the entrypoint's is part of this list. A release's notes say
when it changes.
