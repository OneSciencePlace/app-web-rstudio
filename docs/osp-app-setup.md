# Setting up RStudio in an OSP portal

We'll be building an app that opens RStudio in your browser: R, the editor,
plots, a file browser and a terminal, running on the cluster. The same steps
set up any RStudio app built on this one. This tutorial sets up a plain
session; a course adds its own material and a home that lasts (the end of
step 1).

This is an interactive app: it runs as a job, and while the job runs you
connect to it from the portal with a private link that works only for you.

*Creation steps, streamlined for a tutorial walk-through. The values below are
for the tutorial on Expanse; for another system, use its own system and
scheduler profile. What each value does is in [osp-portal.md](osp-portal.md).*

## 0. Put the image on the system

Log in to the system (Expanse) and pull the image into a folder under your
home directory:

```bash
mkdir -p $HOME/singularity/rstudio
cd $HOME/singularity/rstudio
singularity pull oras://ghcr.io/onescienceplace/app-web-rstudio-sif:latest
```

This makes `app-web-rstudio-sif_latest.sif` in that folder.

## 1. Create the app

Navigate to the left-hand menu -> **Create** -> **App**.

You will be taken to the "Create App" form, where you can fill in the
following values.

| Form name | Value |
|---|---|
| App Name | `<username> RStudio` |
| App ID | `<username>.apps.tutorial.rstudio.web.expanse` |
| App version | `0.1.0` |
| Summary | RStudio |
| App type | Web |
| Container runtime | Singularity |
| Singularity runtime options | Singularity run |
| Scheduler profile | Add existing -> start typing "expanse" -> select and add "Expanse scheduler profile for ospdev" |
| Container image name | `$HOME/singularity/rstudio/app-web-rstudio-sif_latest.sif` |
| Available system | Expanse ospdev |
| Default system | Expanse ospdev |
| Input type | Form |
| **Parameters** | |
| -> Environment variables | `TMPDIR=${PWD}/tmp` |
| -> Container launch arguments | `--contain --pid --ipc --cleanenv --no-mount bind-paths,cwd --pwd ${PWD} --bind ${PWD}:${PWD}` |
| **Runtime resources** | |
| -> Memory | 8000 MBs |

The container launch arguments are OSP's interactive run profile: the session
starts in its job directory, with an empty home and `/tmp`. Copy them exactly.

Environment variables never go in the container launch arguments as `--env`:
each one goes in the **Environment variables** box under **Parameters**, as
`NAME=value`. `TMPDIR` puts large temporary files in the job
directory.

You don't set a port or a token: the portal and the proxy make both for each
job, as `OSP_APP_PORT` and the session token, when it is launched. Step 2 tells
the portal what name the app expects the token under.

**Memory** is what R has for your data: R keeps the tables it works on in
memory, so allow several times the size of your largest file.

**Optional settings.** Add them in the same **Parameters** -> **Environment
variables** box, as `NAME=value` (for example `OSP_RSTUDIO_PROJECT=lab1`):

| Variable | Default | What it does |
|---|---|---|
| `OSP_RSTUDIO_PROJECT` | not set | what RStudio opens at the start: an `.Rproj` file or a folder, relative to the job directory |
| `OSP_CRAN_REPO` | the day the image was built from | where `install.packages()` downloads from: a date such as `2026-12-15`, `latest`, or an address |
| `OSP_RSTUDIO_IDLE_MINUTES` | `0` (never) | minutes without activity after which R's workspace is saved and the session ends |

**For a course.** The course's app (one per course and term, with an ID such
as `<inst>-<course>-<term>`) changes the launch arguments above:

- a home that lasts, in place of `--pwd ${PWD} --bind ${PWD}:${PWD}`:
  `--home <the user's home folder>:/home/ospuser --pwd /home/ospuser`, with
  `TMPDIR` and `XDG_CACHE_HOME` in the home
  ([osp-portal.md](osp-portal.md#a-persistent-home));
- the course's material, read-only: `--bind <course folder>:/course:ro`, or
  `--bind <bare Git repository>:/course/<name>:ro`. It is brought into the home
  at the start, and students' own changes stay
  (`OSP_SEED_COURSE`, `OSP_SEED_LINK_MB`: the
  [README](../README.md#a-courses-material));
- `OSP_RSTUDIO_PROJECT` set to a folder of that material, if RStudio should
  open on it.

When all the above look OK, click **Save** at the bottom. You should get a
banner notification that the app was created and that you can now configure
the form.

## 2. Configure the app form

The app reads its session token from the environment variable `OSP_APP_TOKEN`.
Without this step the token never reaches it, and no **Connect** button
appears.

a) View the app you just saved, and click the **Configure app form** button.

b) At the top, move the selected tab name from **View** -> **Build**.

c) Edit the **Session token binding** element: set **Environment variable
name** to `OSP_APP_TOKEN`.

d) When finished, select **Save**.

## 3. Test run

At the top, move the selection from **Build** back to **View**.

Enter an Allocation ID, and choose a run time long enough for your session.

Then click **Submit**!

## 4. Connect

After submitting, the status page shows the job's progress. Possible statuses
include Staging, Processing inputs, Queued, Running, Finished, Failed.

Once the job is Running and the app has started, a **Connect** button
appears. Click it. RStudio opens in a new browser tab, on the job directory.

- **Closing the tab does not end the session.** Click **Connect** again to get back.
- **To end it,** save your work and click RStudio's power button (top right), or
  choose **End session** in the box at the bottom right. The job then shows Finished, and the files you saved are in its
  output. The box also shows the time left.
- **The session also ends** when the job's run time is up, or when you click
  **Terminate Job**.

## If something is wrong

- **No Connect button while the job is Running:** check step 2: the session
  token binding must name `OSP_APP_TOKEN`, exactly. Then submit a new job.
- **Connect opens a page that says only "403 Forbidden":** the app did not
  receive the session token, so it made up its own and refuses the link.
  Check step 2 the same way.
- **The job fails at once:** open **Output** and read the job's messages. A
  line starting `[session]`, `[supervise]` or `[app]` says what stopped it.
