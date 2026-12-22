# Building your own RStudio image on app-web-rstudio

An image with your own R packages is a small repository with this image as its
base: you list packages, and the build tools install and check them.
Everything about the session comes from app-web-rstudio unchanged.

## The files

```
Dockerfile          (below)
.dockerignore       (copy this repository's)
r-packages.txt      R packages, one name per line
apt.txt             optional: system packages, only if an R package needs one
session.d/          optional: commands at the start of every session
.github/workflows/build-and-push.yml   (copy this repository's, unchanged)
```

```dockerfile
# The base: pin it by tag and the Docker image's digest (not the .sif's).
FROM ghcr.io/onescienceplace/app-web-rstudio:<version>@sha256:<digest>

COPY . /tmp/osp/
RUN /app/osp/install.sh /tmp/osp
# Your own build steps, if you need any, go here.
RUN /app/osp/finish-build.sh
```

What each file may hold, how to choose the day your packages come from, and
what a session hook may rely on:
[osp/app-web-rstudio.md](../osp/app-web-rstudio.md).

Name the repository `app-web-rstudio-<what it is for>`, lowercase, words joined
by hyphens.

## Adding packages

- **R packages go in `r-packages.txt`**, one name per line, without versions:
  they are CRAN's of one day. `bioc/<name>` is a Bioconductor package.
- **A package only on GitHub** is a build step of your own, between the two
  scripts, at an exact commit:

  ```dockerfile
  RUN Rscript -e 'remotes::install_github("<owner>/<package>@<commit>", upgrade = "never", lib = .Library.site[1])'
  ```

- **System packages go in `apt.txt`**, by their Ubuntu names, when an R package
  says it needs a library (`libgdal-dev`) or a program (`jags`). The common
  ones are in the base.
- **Install at build time what everyone needs.** On a cluster the image is
  read-only and the machine is often offline.

## Build steps of your own

Put them **between `install.sh` and `finish-build.sh`**, and keep
`finish-build.sh` the last line, run as root (no `USER` line before it).

- Files a user will edit (a project, a lab) are built into `/app/` and copied
  into the working directory when the session starts, by a session hook:
  `/app` is read-only on a cluster. The example in
  [osp/app-web-rstudio.md](../osp/app-web-rstudio.md#what-a-hook-may-rely-on-since-462-osp1)
  does this and opens the project.
- A course's material need not be in an image at all: bind it at `/course`
  (this repository's [README](../README.md#a-courses-material)). A change to a
  lab then needs no new image.
- Write nothing the session needs into `/home` or `/tmp` at build time: under
  Apptainer both are empty in every session.

## What the build tools check

`install.sh` stops the build when a package cannot be installed or loaded.
For everything else, the two scripts print `WARNING` lines and carry on: a
hook that is not valid bash, a system library an R package needs and the image
lacks. **Read them** in the build log.

## Test it, publish it

1. Build and run it on your own computer:
   [local-testing.md](local-testing.md) (replace `app-web-rstudio` with your
   image's name).
2. Put it on GitHub under `OneSciencePlace`: every push to `main` builds and
   publishes `ghcr.io/onescienceplace/<repository>` and its `.sif`.
3. Release it with a git tag, `v1.0.0` for the first.
4. Write your README and `OVERVIEW.md`: what the image is for and what it has.
5. Ask OSP staff to add it to the portal.

## Keeping up with app-web-rstudio

Your image does not change when app-web-rstudio does. To take a new release,
change the `FROM` line to its version and the Docker image's digest, rebuild
and release.
