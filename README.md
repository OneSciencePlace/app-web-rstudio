# app-web-rstudio

RStudio in a browser tab: R, the RStudio editor and console, plots, a file
browser and a terminal, running wherever the container runs. For research and
for courses.

- **R 4.6.2** and **RStudio Server 2026.11.1**.
- **Packages:** the tidyverse, data.table, R Markdown, knitr, Shiny and
  remotes, all from CRAN as it was on one day.
- **Reports** as HTML, Word and PDF (TeX Live is included).
- **Compilers**, git and the usual libraries, for packages that have to be
  built.

It is also **the base for RStudio apps of your own**: an image with your
packages is a list of names and four lines of `Dockerfile` (below).

This repository builds the image `ghcr.io/onescienceplace/app-web-rstudio` and
its Apptainer copy, `ghcr.io/onescienceplace/app-web-rstudio-sif`.

## Try it

You need Docker. In a terminal, from the folder with your R files:

```bash
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:8787:8787 -e OSP_APP_BIND=0.0.0.0 \
  -v "$PWD:/data" \
  ghcr.io/onescienceplace/app-web-rstudio:latest
```

Among the first lines it prints is one like this:

```
[session] entry path: /?token=3f9c...
```

Open `http://localhost:8787` followed by that path, for example
`http://localhost:8787/?token=3f9c...`. Use `localhost`, not your computer's
address. RStudio opens on the folder you started from, with no sign-in page.

The token in that link is a password for this one session. The container made
it up because you did not give it one; anyone with the link can use the
session, so don't share it.

To stop, choose **End session** in the box at the bottom right of the page, or
press Ctrl+C in the terminal.

The image is built for Intel and AMD processors.

## Using RStudio here

- **Your files are in the folder you started from** (on OSP, the job
  directory). RStudio starts there. Save your work there: the home directory
  starts empty each time, unless the app is set up with a home that lasts.
- **Closing the tab does not end the session.** Open the link again and
  RStudio is as you left it, with R still running.
- **To end the session,** quit R: RStudio's power button (top right), which
  offers to save your files and workspace first, or `q()` in the Console. Or
  choose **End session** in the box at the bottom right, which also shows the
  time left. Save before **End session**: objects that are only in R's memory
  may be lost. **Restart R**, **Terminate R** and switching projects do not
  end the session.
- **Packages of your own:** `install.packages("<name>")`. They go in a library
  of yours, which lasts as long as your home when that lasts, and otherwise as
  long as the job directory. This needs internet access from the machine the
  session runs on, which many clusters do not give. Packages everyone needs
  belong in an image (below).
- **Package versions** in a session are those of the day the image was built
  from, so a script gives the same result next month. `OSP_CRAN_REPO`
  (Settings) changes that.
- **Reports:** **Knit** makes HTML, Word or PDF from an R Markdown file.
  Quarto comes with RStudio.
- **Shiny apps** open from **Run App** as usual, while your session runs.
- **Idle sessions keep running.** RStudio's own idle timeout is off; the
  session lasts until you end it or its time is up.

## A course's material

A course puts its material (labs, data, instructions) in a folder on the
system, and its app definition binds that folder read-only at `/course`:
`--bind <folder>:/course:ro` (Apptainer) or `-v <folder>:/course:ro` (Docker).
At the start of a session it is brought into the working directory.

**Plain folders and files** are copied:

- folders are made as real folders, so R can write into them;
- files up to `OSP_SEED_LINK_MB` (10 MB) are copied; larger ones are links to
  the read-only original;
- nothing that exists is overwritten, so with a home that lasts students keep
  their edits and results, and a file they deleted comes back;
- names starting with a dot are left out.

**A Git repository** works too: a bare copy of it, mounted as `/course/<name>`
(`git clone --bare <address> <name>` makes one). Its branch becomes the folder
`<name>` in the working directory, and each new session merges in what has been
added to the repository since:

- students' own files and changes stay; where a student and the course changed
  the same lines, the student's stay;
- a file a student deleted or renamed comes back, as the course has it now;
- when the course adds a file with the name of one of the student's own, the
  student's is renamed, with the date and time in its name.

During a session, `osp-course-update` in RStudio's Terminal brings in what is
new. These are the rules of
[nbgitpuller](https://nbgitpuller.readthedocs.io), which does this for
JupyterLab.

With `OSP_RSTUDIO_PROJECT` set to a folder of that material, RStudio opens on
it. The start-up log says what was done (`[course] from /course into ...`).

## On OSP

On OSP you start the app from the portal, which runs the container on a
cluster or cloud machine and gives you a private `https://` link. You don't
run any commands, and the link works only for your session. Everything above
applies the same way.

To set the app up in a portal yourself, follow
[docs/osp-app-setup.md](docs/osp-app-setup.md). How OSP runs the image (the
run options, the token, a home that lasts) is in
[docs/osp-portal.md](docs/osp-portal.md).

## Build your own RStudio image on this one

An image with your own R packages is a repository with an `r-packages.txt`
(and, if a package needs one, an `apt.txt`) and this `Dockerfile`:

```dockerfile
# The base: pin it by tag and the Docker image's digest (not the .sif's).
FROM ghcr.io/onescienceplace/app-web-rstudio:<version>@sha256:<digest>

COPY . /tmp/osp/
RUN /app/osp/install.sh /tmp/osp
RUN /app/osp/finish-build.sh
```

`r-packages.txt` has one package name per line:

```
lme4
survival
bioc/DESeq2        # a Bioconductor package
```

Each step in detail, and what else such an image can do:
[docs/build-your-own.md](docs/build-your-own.md).

## Settings

Set these with `-e NAME=value` (Docker) or `--env NAME=value` (Apptainer). On
OSP, put them in the app form's **Parameters** -> **Environment variables**
box, as `NAME=value` ([docs/osp-app-setup.md](docs/osp-app-setup.md)).

| Variable | Default | What it does |
|---|---|---|
| `OSP_RSTUDIO_PROJECT` | not set | what RStudio opens at the start: an `.Rproj` file, or a folder (its `.Rproj` file; with none, RStudio starts in the folder). Relative to the working directory |
| `OSP_CRAN_REPO` | the day the image was built from | where `install.packages()` downloads from: a date (`2026-12-15`) for CRAN as it was that day, `latest`, or a repository's address |
| `OSP_RSTUDIO_IDLE_MINUTES` | `0` (never) | minutes without activity after which RStudio saves R's workspace and the session ends |
| `OSP_COURSE_DIR` | `/course` | where a course's material is mounted (read-only) |
| `OSP_SEED_COURSE` | `1` | bring the course's material into the working directory at the start; `0` leaves it only in `OSP_COURSE_DIR` |
| `OSP_SEED_LINK_MB` | `10` | course files larger than this (MB) are linked to the read-only original instead of copied |
| `OSP_APP_PORT` | `8787` | the port RStudio is served on |

The full list is in [docs/how-it-works.md](docs/how-it-works.md#variables).

## Versions

The image's version is R's, `4.6.2`, with `-osp<n>` for OSP's changes, a new
RStudio among them (`4.6.2-osp1`).

## More documentation

| Document | For |
|---|---|
| [docs/build-your-own.md](docs/build-your-own.md) | making your own app from this one: your packages, files and commands |
| [docs/local-testing.md](docs/local-testing.md) | building the image and running it on your own computer, with Docker or Apptainer |
| [docs/osp-app-setup.md](docs/osp-app-setup.md) | setting the app up in an OSP portal, step by step |
| [docs/osp-portal.md](docs/osp-portal.md) | how OSP runs the image: the run options, the token, a home that lasts, versions |
| [docs/how-it-works.md](docs/how-it-works.md) | how it works: what runs, and where files go |
| [osp/app-web-rstudio.md](osp/app-web-rstudio.md) | what an image built on this one can add, and what its hooks may rely on |
| [OVERVIEW.md](OVERVIEW.md) | the short description shown to users |
| [app-kit](https://github.com/OneSciencePlace/app-kit) | the shared session files and build tools (`web/README.md`, `osp/README.md`) |
| [app-template](https://github.com/OneSciencePlace/app-template) | the skeleton of a new OSP app |

## Files

| File | What it is |
|---|---|
| `Dockerfile` | the image: Ubuntu, R, RStudio Server, the packages below, and the shared files from `app-kit` |
| `r-packages.txt` | the R packages |
| `apt.txt` | the system packages: compilers, libraries, TeX Live |
| `entrypoint.sh` | starts RStudio, the relay and the gate, and watches them |
| `osp/` | this image's build step and checks, the course hook and `osp-course-update`, and RStudio's and R's settings |
| `.github/workflows/build-and-push.yml` | builds the image and its `.sif` on every commit to `main` and every release; the same file in every `app-*` repository |
| `docs/` | the documentation above |
