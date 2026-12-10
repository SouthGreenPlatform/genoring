#!/usr/bin/env perl

# This hook is a PERL script that is called on the local server running the
# GenoRing system when GenoRing needs to know if the module has updates
# available. It is run from GenoRing base directory while GenoRing is running,
# before it is stopped for updates.
# The result must be reported in the file which path is given by the
# GENORING_REPORT_FILE environment variable, using lines "<type>: <message>":
# - "available: <update description>" for each available update (optional);
# - "status: available" if updates are available or "status: unchanged" if
#   there is nothing to update.
# If all the "update-check" hooks of a module report "unchanged", the module is
# not updated. A non-zero exit code means the check failed (the module will be
# updated anyway).

use strict;
use warnings;
use lib "$ENV{'GENORING_DIR'}/perllib";
use Genoring;

++$|; #no buffering

my $updates_available = 0;
# Check for updates here...

if ($ENV{'GENORING_REPORT_FILE'}
  && open(my $report_fh, '>>', $ENV{'GENORING_REPORT_FILE'})
) {
  print {$report_fh} 'status: ' . ($updates_available ? 'available' : 'unchanged') . "\n";
  close($report_fh);
}

# Returns 1 when called by "require".
1;
