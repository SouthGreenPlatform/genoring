#!/bin/sh

# This hook is a shell script that is called inside the specified docker
# container service called 'SERVICE' (cf. hook file name). It should be adapted
# to the container it supposed to run on. The service could be either a service
# of this module as well as a service of another module.
# The 'update' container hook is called when a module needs to be updated, to
# perform the required updates. All the 'update' hooks of the module will be
# called on the corresponding services.
# On failure, the hook must exit with a non-zero code: GenoRing will then
# restore its pre-update backup.
# Feedback can be given in the file which path is given by the
# GENORING_REPORT_FILE environment variable, using lines "<type>: <message>":
# - "updated: <update description>" for each applied update;
# - "info: ...", "warning: ...", "error: ..." for messages to report;
# - "status: updated", "status: unchanged", "status: partial" (some updates
#   could not be applied but the module works) or "status: failed".
# Reports are included in the GenoRing update report and admin notifications.

# Automatically exit on error.
set -e

# Some update tasks to perform...

# Example of feedback.
# if [ -n "$GENORING_REPORT_FILE" ]; then
#   printf 'updated: %s\n' "mytool 1.2 => 1.3" >>"$GENORING_REPORT_FILE"
#   printf 'status: updated\n' >>"$GENORING_REPORT_FILE"
# fi
