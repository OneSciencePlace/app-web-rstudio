#!/bin/bash
# app-web-rstudio's checks (run by /app/osp/finish-build.sh): what its
# entrypoint needs from the image, and that the R packages in the site library
# find their system libraries. Prints what it finds; exits 1 when something is
# missing (finish-build.sh then counts a warning).
set -u
rc=0
miss() { printf '  missing: %s\n' "$*" >&2; rc=1; }
bin=/usr/lib/rstudio-server/bin

for p in R Rscript nginx envsubst curl git pkill pgrep; do
    command -v "$p" >/dev/null 2>&1 || miss "$p: no session will start"
done
for p in "$bin/rserver" "$bin/rsession"; do
    [ -x "$p" ] || miss "$p: no session will start"
done

# The rserver options that entrypoint.sh passes: rserver stops at one it does
# not know.
if [ -x "$bin/rserver" ]; then
    help=$("$bin/rserver" --help 2>&1)
    for o in $(sed -n 's/^ *--\([a-z-]*\)=.*\\$/\1/p; s/^ *--\([a-z-]*\)=[^\\]*$/\1/p' /app/entrypoint.sh); do
        printf '%s\n' "$help" | grep -q -- "--$o\b" \
            || miss "rserver's option --$o (entrypoint.sh passes it): RStudio will not start"
    done
fi

command -v pandoc >/dev/null 2>&1 || miss "pandoc: R Markdown documents will not render"

if command -v Rscript >/dev/null 2>&1; then
    lib=$(Rscript --vanilla -e 'cat(if (length(.Library.site)) .Library.site[1] else .Library)')
    libs=$(find "$lib" -name '*.so' -exec ldd {} + 2>/dev/null | grep 'not found' | grep -v 'libR\(blas\|lapack\)\?\.so' | sort -u)
    [ -z "$libs" ] || miss "system libraries that R packages need (add them to apt.txt): $(printf '%s' "$libs" | tr -s '\t\n ' ' ')"
    Rscript --vanilla -e 'q(status = !requireNamespace("rstudioapi", quietly = TRUE))' >/dev/null 2>&1 \
        || miss "the R package rstudioapi: OSP_RSTUDIO_PROJECT will not open"
fi
[ -s /app/osp/r-repo ] || miss "/app/osp/r-repo (written by install.sh): install.packages() has no address"

[ "$rc" = 0 ] && echo "[finish]      R, RStudio Server and its options, pandoc, the R packages' libraries"
exit "$rc"
