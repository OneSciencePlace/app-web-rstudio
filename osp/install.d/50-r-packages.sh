#!/bin/bash
# app-web-rstudio's install step (run by /app/osp/install.sh with the image's
# folder): r-packages.txt, into R's site library. The packages come from the
# address OSP_CRAN_REPO stands for (/app/osp/cran-repo): by default, in an
# image built on this one, the same day's CRAN as the base's. A child chooses
# another with RUN OSP_CRAN_REPO=<date> /app/osp/install.sh /tmp/osp; the
# base's packages are then brought to that day too.
set -eu
src="$1/r-packages.txt"
repo=$(/app/osp/cran-repo)
before=$(cat /app/osp/r-repo 2>/dev/null || true)
[ -f "$src" ] || [ "$repo" != "$before" ] || exit 0
[ -f "$src" ] || src=/dev/null

echo "[install] R packages from $repo"
OSP_R_UPDATE=$([ -n "$before" ] && [ "$repo" != "$before" ] && echo 1 || echo 0) \
OSP_CRAN_REPO=$repo \
    Rscript --vanilla /app/osp/install-packages.R "$src"
printf '%s\n' "$repo" > /app/osp/r-repo
chmod 0644 /app/osp/r-repo
