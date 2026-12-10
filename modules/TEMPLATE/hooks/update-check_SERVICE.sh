#!/bin/sh

# This hook is a shell script that is called inside the specified docker
# container service called 'SERVICE' (cf. hook file name), while GenoRing is
# running, to know if updates are available for the module.
# The result must be reported in the file which path is given by the
# GENORING_REPORT_FILE environment variable, using lines "<type>: <message>":
# - "available: <update description>" for each available update (optional);
# - "status: available" if updates are available or "status: unchanged" if
#   there is nothing to update.
# If all the "update-check" hooks of a module report "unchanged", the module is
# not updated. A non-zero exit code means the check failed (the module will be
# updated anyway).

# Automatically exit on error.
set -e

# Check for updates here...
updates_available=0

if [ -n "$GENORING_REPORT_FILE" ]; then
  if [ $updates_available -gt 0 ]; then
    printf 'status: available\n' >>"$GENORING_REPORT_FILE"
  else
    printf 'status: unchanged\n' >>"$GENORING_REPORT_FILE"
  fi
fi
