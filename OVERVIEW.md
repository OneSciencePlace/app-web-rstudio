# RStudio

## What it is

RStudio, the workbench for the R language, running on a remote machine and
opening in your browser: the editor, the console, plots, a file browser and a
terminal, as you know them from the desktop. The computation happens wherever
the session was started, which may be a machine far larger than the one in
front of you.

Your own files are simply there. RStudio opens in the folder the session was
started in, and what you save goes back to the same place.

## Use cases

- Statistics and data analysis in R, close to data that would be slow or
  impossible to move.
- Writing reports and papers that contain their own analysis, as web pages,
  Word documents or PDF.
- Trying out a Shiny app while you write it.
- Teaching: every student gets the same R and the same packages, with the
  course's material already in place, and nobody has to install anything.

## What's included

- R and RStudio, at fixed versions.
- The tidyverse, data.table, R Markdown and Shiny, and room for packages of
  your own where the machine can reach the internet.
- What reports need, PDF included.
- Compilers and git.
- A course's material, when the session is part of a course: copied into your
  own folder when the session starts.

## Where it can run

- **On your own computer**, through Docker.
- **On a research cluster**, through Apptainer/Singularity, as an interactive
  job on a compute node.
- **Through a science gateway**, which starts the session and hands you the
  link.

## Getting started

Start the session and open its link. RStudio appears, with no sign-in page.

Closing the tab leaves the session running: open the link again and RStudio is
as you left it. To end the session, save your work and click the power button
at the top right (or type `q()`), or choose **End session** in the box at the bottom right,
which also shows the time left.
