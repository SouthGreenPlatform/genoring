#!/bin/sh

# Checks if Drupal core or extensions updates are available. Available updates
# and the check status are reported in the GenoRing report file (see
# GENORING_REPORT_FILE).

# Automatically exit on error.
set -e

/opt/genoring/genoring check_updates
