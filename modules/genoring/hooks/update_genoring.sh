#!/bin/sh

# Updates Drupal core and extensions (falls back to Drupal core only on
# failure). Applied updates, warnings, errors and the update status are
# reported in the GenoRing report file (see GENORING_REPORT_FILE). Exits with a
# non-zero code if the update failed, so that GenoRing restores its backup.

# Automatically exit on error.
set -e

/opt/genoring/genoring update
