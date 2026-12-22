# install-packages.R <list> - install the R packages named in <list>
# (r-packages.txt) into R's site library, at image build time. CRAN packages
# come from the address in OSP_CRAN_REPO; Bioconductor packages ("bioc/<name>")
# from the release that goes with this R, or R_BIOC_VERSION when the build sets
# it. A package the image already has is left as it is, unless OSP_R_UPDATE=1,
# which first brings every installed package to OSP_CRAN_REPO's versions.
# Fails the build if a package does not install or load.
args <- commandArgs(trailingOnly = TRUE)
lines <- trimws(sub("#.*", "", sub("\r$", "", readLines(args[1], warn = FALSE))))
lines <- lines[nzchar(lines)]
bad <- lines[!grepl("^(bioc/)?[A-Za-z][A-Za-z0-9.]*$", lines)]
if (length(bad))
    stop("r-packages.txt: one package name per line, without a version (versions are those of ",
         "OSP_CRAN_REPO's day); not a name: ", paste(sQuote(bad, FALSE), collapse = ", "), call. = FALSE)
bioc <- sub("^bioc/", "", lines[startsWith(lines, "bioc/")])
cran <- setdiff(lines, lines[startsWith(lines, "bioc/")])

lib <- if (length(.Library.site)) .Library.site[1] else .Library
repo <- Sys.getenv("OSP_CRAN_REPO")
options(
    repos = c(CRAN = repo),
    # Package Manager sends ready-built packages only to a client that says
    # which R and platform it is.
    HTTPUserAgent = sprintf("R/%s R (%s)", getRversion(),
                            paste(getRversion(), R.version$platform, R.version$arch, R.version$os)),
    Ncpus = max(1L, parallel::detectCores(), na.rm = TRUE),
    timeout = 600,
    warn = 1
)
if (grepl("^https://packagemanager[.]posit[.]co/cran/__linux__/", repo))
    options(BioC_mirror = sub("/cran/(__linux__/[^/]+)/.*$", "/bioconductor/\\1/latest", repo))

if (identical(Sys.getenv("OSP_R_UPDATE"), "1"))
    update.packages(lib.loc = lib, instlib = lib, ask = FALSE)

have <- function() rownames(installed.packages(lib.loc = unique(c(lib, .libPaths())), noCache = TRUE))
kept <- intersect(c(cran, bioc), have())
if (length(kept)) cat("[install] already in the image:", kept, "\n")
new <- setdiff(cran, have())
if (length(bioc) && !"BiocManager" %in% have()) new <- union(new, "BiocManager")
if (length(new)) install.packages(new, lib = lib)
new <- setdiff(bioc, have())
if (length(new)) {
    v <- Sys.getenv("R_BIOC_VERSION")
    if (!nzchar(v)) v <- as.character(BiocManager::version())
    cat("[install] Bioconductor", v, "\n")
    BiocManager::install(version = v, ask = FALSE, update = FALSE, lib = lib)
    BiocManager::install(new, ask = FALSE, update = FALSE, lib = lib)
}

missing <- character()
for (p in c(cran, bioc)) {
    ok <- suppressWarnings(suppressPackageStartupMessages(requireNamespace(p, quietly = TRUE)))
    if (!ok) missing <- c(missing, p)
}
if (length(missing)) stop("not installed: ", paste(missing, collapse = ", "), call. = FALSE)
ip <- installed.packages(noCache = TRUE)
for (p in c(cran, bioc)) cat(sprintf("[install] R package %s %s\n", p, ip[p, "Version"]))
