# Building and testing app-web-rstudio on your own computer

How to build the image from this repository and run it the way OSP does,
without GitHub or the registry. For what the pieces do, see [how-it-works.md](how-it-works.md);
for how OSP runs it, see [osp-portal.md](osp-portal.md).

You need Docker on an Intel or AMD (amd64) machine, and Apptainer for the
second half (Linux only).

## Build

```bash
bash -n entrypoint.sh                  # a syntax check, before anything else
docker build -t app-web-rstudio:dev .
```

The build pulls the kit image named on the first `FROM` line of the
`Dockerfile` (`ghcr.io/onescienceplace/app-kit`), which holds the shared
session files and build tools, and downloads R, RStudio Server and the R
packages, so it needs the internet. Its last step, `finish-build.sh`, prints `WARNING` lines for
anything amiss.

The image is for Intel and AMD (linux/amd64) machines.

## Run with Docker

```bash
export OSP_APP_TOKEN=$(openssl rand -hex 32)
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:8787:8787 -v "$PWD:/data" \
  -e OSP_APP_PORT=8787 -e OSP_APP_BIND=0.0.0.0 -e OSP_APP_TOKEN \
  app-web-rstudio:dev
```

Then open `http://localhost:8787/?token=` followed by the token.

- `-e OSP_APP_TOKEN` with no `=value` copies the token from your environment.
  Leave it out and the container makes its own token and
  prints the link.
- `-e OSP_APP_BIND=0.0.0.0` because Docker's `-p` cannot reach a container's
  loopback address. `-p 127.0.0.1:...` still publishes the port on your
  computer's loopback only.
- **Use `localhost`, not your computer's IP address.** The gate's cookie is
  marked `Secure`; browsers accept it over plain `http` only on `localhost`.

To try the settings, add them with `-e`, and a course's material with
`-v "/path/to/course:/course:ro"`, before the image's name. For a home that
lasts, give the container a folder as its home and working directory:

```bash
mkdir -p student-home
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:8787:8787 -v "$PWD/student-home:/home/ospuser" \
  -e HOME=/home/ospuser -w /home/ospuser \
  -e TMPDIR=/home/ospuser/.osp_tmp -e XDG_CACHE_HOME=/home/ospuser/.osp_tmp/cache \
  -e OSP_APP_BIND=0.0.0.0 -e OSP_APP_TOKEN \
  app-web-rstudio:dev
```

The start-up log says `[app] the home (/home/ospuser) lasts between sessions`.
Run it again with the same folder: installed packages and settings are still
there.

### Why `--user`

Without `--user`, Docker runs the container as root, and anything it writes
into the bind-mounted folder is owned by `root` on your disk and needs `sudo` to
delete. `--user "$(id -u):$(id -g)"` makes the container write as you, which is
also how Apptainer always runs it.

To reclaim files a run as root left behind:

```bash
sudo chown -R "$(id -u):$(id -g)" .
```

Your uid has no entry in the container's `/etc/passwd`. RStudio needs a name for
it, so in the session you are `ospuser` (`OSP_APP_USER` changes the name). In a
shell you open with `docker exec`, `whoami` still fails. Apptainer makes the
entry itself, so this never happens on OSP. For a name everywhere:

```bash
# 1. Let the entrypoint add one. /etc/passwd is group-writable in this image,
#    so running with group 0 is enough. You become `ospuser`
#    (OSP_APP_USER changes the name).
docker run --rm --user "$(id -u):0" ...

# 2. Or show the container your own identity, keeping your own gid, so that
#    whoami returns your username.
docker run --rm --user "$(id -u):$(id -g)" \
  -v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro ...
```

## Run with Apptainer, as OSP does

Test the `.sif`, not just the Docker image: problems with a read-only file
system and the small `/tmp` never show up under `docker run`.
`apptainer build` from a saved image needs neither root nor fakeroot.

```bash
docker save app-web-rstudio:dev -o app-web-rstudio.tar
apptainer build app-web-rstudio.sif docker-archive://app-web-rstudio.tar

export OSP_APP_TOKEN=$(openssl rand -hex 32)
export APPTAINERENV_OSP_APP_TOKEN="$OSP_APP_TOKEN"   # SingularityCE: SINGULARITYENV_OSP_APP_TOKEN
mkdir -p tmp
apptainer run \
  --contain --pid --ipc --cleanenv --no-mount bind-paths,cwd \
  --pwd "$PWD" --bind "$PWD:$PWD" \
  --env OSP_APP_PORT=8787 --env TMPDIR="$PWD/tmp" \
  app-web-rstudio.sif
```

The flags on the `apptainer run` line are OSP's interactive run profile
([osp-portal.md](osp-portal.md#the-run-profile)). `APPTAINERENV_<NAME>` reaches
the container as `<NAME>`, even with `--cleanenv`.

To try a published image instead of your own build:

```bash
apptainer pull app-web-rstudio.sif oras://ghcr.io/onescienceplace/app-web-rstudio-sif:latest
```

On a cluster node, forward the port to your computer first
(`ssh -L 8787:127.0.0.1:8787 <node>`), then open the link on `localhost`.

To try a persistent home, see [osp-portal.md](osp-portal.md#a-persistent-home).

## Check that it ended properly

| How the session ended | Exit status |
|---|---|
| RStudio's power button, `q()` in the Console, or the idle timeout | `0` |
| **End session** in the box at the bottom right | `0` |
| RStudio, the relay or the gate died or was killed | `1` |
| `docker stop`, `kill`, or a canceled job (SIGTERM) | `143` |
| Ctrl+C in the terminal that started it (SIGINT) | `130` |

Each time, nothing of the session should be left running, R included:

```bash
ps -u "$USER" -o pid,comm | grep -E 'rserver|rsession|nginx' || echo "nothing left"
```

The session's log names what ended it, in its last `[supervise]` line.
