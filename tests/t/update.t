#!/usr/bin/env perl

=pod

=head1 NAME

update.t - Tests GenoRing unattended update system.

=head1 DESCRIPTION

Verifies that:
- hook report files are parsed;
- the instance lock prevents concurrent operations and allows nested calls;
- updates are skipped when "update-check" hooks report no update, and modules
  reporting updates that can not be applied ("unresolvable") are skipped and
  notified without stopping GenoRing;
- update statuses are computed from hook reports ("updated", "partial");
- a failed update is reported as "failed" when the backup has been restored and
  as "critical" when it could not be restored, which blocks further updates;
- notifications are sent through the configured command.

GenoRing operations (stop, backup, hooks, restore, etc.) are mocked: no Docker
container is used.

=cut

use strict;
use warnings;

use Cwd qw(getcwd);
use File::Path qw(make_path);
use File::Spec;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../../perllib";
use Genoring;
use Test::More tests => 41;

sub write_file {
  my ($path, $content) = @_;
  my (undef, $directory) = File::Spec->splitpath($path);
  make_path($directory) if $directory && !-d $directory;
  open(my $file, '>', $path) or die "Cannot create '$path': $!";
  print {$file} $content or die "Cannot write '$path': $!";
  close($file) or die "Cannot close '$path': $!";
}

sub read_file {
  my ($path) = @_;
  open(my $file, '<', $path) or return '';
  local $/;
  my $content = <$file>;
  close($file);
  return $content;
}

local $g_exec_prefix = '';
my $output = '';
open(my $null_fh, '>', \$output) or die "Cannot redirect output: $!";

my $original_dir = getcwd();
my $work_dir = tempdir(CLEANUP => 1);
chdir($work_dir) or die "Cannot enter '$work_dir': $!";

# Hook report parsing.
{
  my @entries = ParseHookReport("status: updated\nupdated:  drupal/core (11.1.0 => 11.1.2) \nnot a report line\nWARNING: Something\n");
  is_deeply(
    \@entries,
    [
      {'type' => 'status', 'message' => 'updated'},
      {'type' => 'updated', 'message' => 'drupal/core (11.1.0 => 11.1.2)'},
      {'type' => 'warning', 'message' => 'Something'},
    ],
    'Hook report lines are parsed'
  );
}

# Instance lock.
{
  local %ENV = %ENV;
  delete($ENV{'GENORING_LOCK'});
  ok(AcquireInstanceLock('update genoring'), 'Instance lock acquired');
  ok(-e $Genoring::LOCK_FILE, 'Lock file created');
  like(read_file($Genoring::LOCK_FILE), qr/Command: update genoring/, 'Lock holder recorded');

  my $lib = "$FindBin::Bin/../../perllib";
  my $check = File::Spec->catfile($work_dir, "lock_check.pl");
  write_file($check, "use lib q{$lib}; use Genoring; my (\$ok, \$holder) = AcquireInstanceLock(q{other}); print \$ok ? q{locked} : qq{busy:\$holder};\n");
  my $child_output = qx(GENORING_LOCK= $^X "$check" 2>/dev/null);
  like($child_output, qr/^busy:.*Command: update genoring/s, 'Concurrent process can not acquire the lock');
  $child_output = qx($^X "$check" 2>/dev/null);
  is($child_output, 'locked', 'Nested GenoRing process is allowed');

  ReleaseInstanceLock();
  $child_output = qx(GENORING_LOCK= $^X "$check" 2>/dev/null);
  is($child_output, 'locked', 'Lock can be acquired once released');
}

# Test modules.
my $modules_dir = tempdir(CLEANUP => 1);
local $Genoring::MODULES_DIR = $modules_dir;
write_file(File::Spec->catfile($modules_dir, 'cms', 'hooks', 'update_cms.sh'), "#!/bin/sh\n");
write_file(File::Spec->catfile($modules_dir, 'cms', 'hooks', 'update-check_cms.sh'), "#!/bin/sh\n");
write_file(File::Spec->catfile($modules_dir, 'tool', 'hooks', 'update.pl'), "1;\n");
write_file(File::Spec->catfile($modules_dir, 'nohook', 'hooks', 'enable.pl'), "1;\n");

# Common mocks.
my $notification_file = File::Spec->catfile($work_dir, 'notification.txt');
my %mock = (
  'check_report' => '',
  'update_reports' => {},
  'operation_failed' => '',
  'restore_failed' => '',
);
my @calls;
no warnings 'redefine';
local *Genoring::GetModules = sub { return ['cms', 'nohook', 'tool']; };
local *Genoring::GetServices = sub { return {'cms' => 'cms'}; };
local *Genoring::GetRunningMode = sub { return 'running'; };
local *Genoring::GetProjectName = sub { return 'testproj'; };
local *Genoring::GetConfig = sub {
  return {
    'notifications' => {
      'events' => 'all',
      'command' => "cat > '$notification_file'",
    },
  };
};
local *Genoring::ApplyLocalHooks = sub { push(@calls, "local:$_[0]"); return {}; };
local *Genoring::ApplyContainerHooks = sub {
  my ($hook) = @_;
  push(@calls, "container:$hook");
  if ('update-check' eq $hook) {
    Genoring::_CollectHookReport('cms', $hook, 'cms', $mock{'check_report'});
  }
  return {};
};
local *Genoring::PrepareOperations = sub { push(@calls, 'prepare'); return {'current_mode' => 'running', 'operation_mode' => 'backend'}; };
local *Genoring::PerformLocalOperations = sub { push(@calls, 'local_operations'); };
local *Genoring::PerformContainerOperations = sub {
  my ($context) = @_;
  push(@calls, 'container_operations:' . join(',', @{$context->{'module'}}));
  foreach my $module (keys(%{$mock{'update_reports'}})) {
    Genoring::_CollectHookReport($module, 'update', $module, $mock{'update_reports'}->{$module});
  }
  $context->{'failed'} = $mock{'operation_failed'} if $mock{'operation_failed'};
};
local *Genoring::VerifyOperations = sub { push(@calls, 'verify'); };
local *Genoring::CleanupOperations = sub {
  my ($context) = @_;
  push(@calls, 'cleanup');
  if ($context->{'failed'}) {
    if ($mock{'restore_failed'}) {
      $context->{'restore_failed'} = $mock{'restore_failed'};
      $context->{'preserved_backup'} = 'operation_failed_test';
    }
    else {
      $context->{'restored'} = 1;
    }
  }
};
local *Genoring::EndOperations = sub { push(@calls, 'end'); };
local *Genoring::WaitModulesReady = sub { push(@calls, 'wait'); };
use warnings 'redefine';
local *STDOUT = $null_fh;
local $SIG{__WARN__} = sub {};

# Nothing to update.
{
  @calls = ();
  $mock{'check_report'} = "status: unchanged\n";
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'unchanged', 'Nothing to update when checks report no update');
  ok(!(grep { 'prepare' eq $_ } @calls), 'GenoRing is not stopped when nothing needs to be updated');
  ok($report->{'file'} && -e $report->{'file'}, 'Update report written');
  like(read_file($notification_file), qr/Status:\s+UNCHANGED/, 'Notification command received the report');
}

# Modules without update-check hooks are always updated.
{
  @calls = ();
  $mock{'check_report'} = "status: unchanged\n";
  $mock{'update_reports'} = {};
  local $Genoring::g_flags = {};
  my $report = Update();
  is($report->{'status'}, 'updated', 'Module without check hook is updated');
  ok((grep { 'container_operations:tool' eq $_ } @calls), 'Only modules needing updates are updated');
  ok(!exists($report->{'modules'}->{'nohook'}), 'Modules without update hooks are ignored');
}

# Available updates.
{
  @calls = ();
  $mock{'check_report'} = "available: drupal/core (11.1.0 => 11.1.2)\nstatus: available\n";
  $mock{'update_reports'} = {'cms' => "updated: drupal/core (11.1.0 => 11.1.2)\nstatus: updated\n"};
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'updated', 'Available updates are applied');
  is_deeply($report->{'modules'}->{'cms'}->{'updated'}, ['drupal/core (11.1.0 => 11.1.2)'], 'Applied updates are reported');
  ok((grep { 'verify' eq $_ } @calls), 'Services are verified after the update');
  like(read_file($report->{'file'}), qr/Updated:\n\s+- drupal\/core/, 'Report file lists applied updates');
}

# Partial update.
{
  $mock{'update_reports'} = {'cms' => "warning: Extensions update failed.\nupdated: drupal/core (11.1.0 => 11.1.2)\nstatus: partial\n"};
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'partial', 'Partial updates are reported');
}

# Partially applicable updates are performed.
{
  @calls = ();
  $mock{'check_report'} = "warning: Only Drupal core can be updated.\navailable: drupal/core (11.1.0 => 11.1.2)\nstatus: partial\n";
  $mock{'update_reports'} = {'cms' => "updated: drupal/core (11.1.0 => 11.1.2)\nstatus: partial\n"};
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  ok((grep { 'container_operations:cms' eq $_ } @calls), 'Partially applicable updates are performed');
  is($report->{'status'}, 'partial', 'Partially applicable updates are reported as partial');
}

# Updates that can not be applied.
{
  @calls = ();
  $mock{'check_report'} = "error: Problem 1\nstatus: unresolvable\n";
  $mock{'update_reports'} = {'cms' => "status: updated\n"};
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'failed', 'Updates that can not be applied are reported as failed');
  is($report->{'modules'}->{'cms'}->{'status'}, 'skipped', 'Module with updates that can not be applied is skipped');
  ok(!(grep { 'prepare' eq $_ } @calls), 'GenoRing is not stopped nor backed up for updates that can not be applied');
  ok(!(grep { m/^container_operations/ } @calls), 'Updates that can not be applied are not run');
  like(read_file($report->{'file'}), qr/\[check\] Problem 1/, 'Report file lists the reasons why updates can not be applied');
  like(read_file($notification_file), qr/Status:\s+FAILED/, 'Admin is notified of updates that can not be applied');
  ok(!-e File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE), 'Updates are not blocked by updates that can not be applied');

  # Other modules are still updated.
  @calls = ();
  $mock{'update_reports'} = {'tool' => "status: updated\n"};
  $report = Update('cms', 'tool');
  ok((grep { 'container_operations:tool' eq $_ } @calls), 'Other modules are updated');
  is($report->{'modules'}->{'cms'}->{'status'}, 'skipped', 'Module with updates that can not be applied is still skipped');
  is($report->{'status'}, 'partial', 'Updates are partial when a module is skipped');
}

# Forced update.
{
  @calls = ();
  $mock{'check_report'} = "status: unchanged\n";
  $mock{'update_reports'} = {'cms' => "status: updated\n"};
  local $Genoring::g_flags = {'f' => 1};
  my $report = Update('cms');
  ok(!(grep { 'container:update-check' eq $_ } @calls), 'Checks are skipped when forced');
  is($report->{'status'}, 'updated', 'Forced update is applied');
}

# Failed update with successful restoration.
{
  $mock{'check_report'} = "status: available\n";
  $mock{'operation_failed'} = 'Hook failed';
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'failed', 'Failed update restored from backup');
  ok(!-e File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE), 'Updates are not blocked after a restored failure');
}

# Failed update with failed restoration.
{
  $mock{'restore_failed'} = 'Restore failed';
  local $Genoring::g_flags = {};
  my $report = Update('cms');
  is($report->{'status'}, 'critical', 'Failed restoration is critical');
  is($report->{'backup'}, 'operation_failed_test', 'Preserved backup is reported');
  ok(-e File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE), 'Updates are blocked after a critical failure');
  @calls = ();
  $report = Update('cms');
  is($report->{'status'}, 'blocked', 'Next updates are blocked');
  ok(!@calls, 'Nothing is done while updates are blocked');
}

# Invalid module.
{
  unlink(File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE));
  local $Genoring::g_flags = {};
  my $report = Update('unknown');
  is($report->{'status'}, 'failed', 'Updating a disabled module fails');
}

chdir($original_dir);
