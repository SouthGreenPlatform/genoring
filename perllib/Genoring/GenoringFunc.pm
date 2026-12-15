=pod

=head1 NAME

GenoRing - Contains GenoRing Perl Library

=head1 SYNOPSIS

use Genoring;

=head1 REQUIRES

Perl5

=head1 DESCRIPTION

This module contains GenoRing library functions.

=cut

require 5.010;
use strict;
use warnings;
use utf8;

# Note: we use CPAN YAML parser because it is a core PERL module. We could have
# used YAML::Tiny but it would have required either a user-side installation
# (while we want to minimize the requirements!) or it should have been
# distributed with the GenoRing package which is not possible due to
# incompatible license (MIT licensed projects -GenoRing- can not include GPL or
# artistic licensed projects while the opposit is possible, ie. GenoRing can
# be more easily integrated into other projects).
# For our uses here, the CPAN YAML parser should be enough.
use CPAN::Meta::YAML;
use Cwd qw( abs_path getcwd );
use Data::Dumper;
use Digest::SHA;
use Fcntl qw( :flock );
use File::Basename;
use File::Copy;
use File::Path qw( make_path remove_tree );
use File::Spec;
use File::Temp qw( tempfile );
use JSON::PP;
use Time::Piece;

# No buffering.
$| = 1;




# Script global variables
##########################

=pod

=head1 VARIABLES

B<$g_debug>: (boolean)

When set to true, it enables debug mode. This constant can be set at script
start by command line options.

B<$g_exec_prefix>: (string)

Prefix to add to executed shell commands. It can be usefull to manage the user
running commands or for test or debugging purposes.

B<$g_flags>: (hash ref)

Contains flags set on command line with their values if set or "1" otherwise.

B<$_g_config>: (hash ref)

Cache variable for global config. Should not be used directly.

B<$_g_modules>: (hash ref)

Cache variable for module lists. See GetModules(). Should not be used directly.

B<$_g_services>: (hash ref)

Cache variable for services lists. See GetServices(). Should not be used directly.

B<$_g_volumes>: (hash ref)

Cache variable for volumes lists. See GetVolumes(). Should not be used directly.

B<$_g_modules_info>: (hash ref)

Cache variable used to store modules' info. Should not be used directly.

B<$_g_git_available>: (boolean)

Tells if git has been detected or not. To be TRUE, there must be a .git
directory, and the git command should be available. If not defined, it means no
checks were done yet using IsGitAvailable. This global variable should not be
used, insted use IsGitAvailable().

B<$_g_hook_reports>: (array ref)

When defined, hook reports (see ApplyLocalHooks() and ApplyContainerHooks()) are
collected into that array. See StartHookReports() and StopHookReports(). Should
not be used directly.

B<$_g_lock_fh>: (file handle)

File handle of the instance lock file when the lock is held by the current
process. See AcquireInstanceLock(). Should not be used directly.

=cut

our $g_debug = $Genoring::DEBUG;
our $g_exec_prefix = '';
our $g_flags = {};
our $_g_config = undef;
our $_g_modules = {};
our $_g_services = {};
our $_g_volumes = {};
our $_g_modules_info = {};
our $_g_git_available = undef;
our $_g_hook_reports = undef;
our $_g_lock_fh = undef;




# Package subs
###############

=pod

=head1 FUNCTIONAL INTERFACE

=head2 Run

B<Description>: Runs a shell command and displays a message in case of error. If
$fatal_error is TRUE, calls die() and use warn() otherwise.

B<ArgsCount>: 1-4

=over 4

=item $command: (string) (R)

The command line to execute.

=item $error_message: (string) (U)

The error message to display in case of error. Do not prefix it with 'ERROR' or
'WARNING' as it will be automatically managed in this routine.

=item $fatal_error: (bool) (U)

If TRUE, the error is fatal and the script should die. Otherwise, just warn.

=item $interactive: (bool) (O)

If TRUE, the execution output will be displayed to current screen. If FALSE, the
execution output is returned as a string.

=back

B<Return>: (string)

Execution outputs if $interactive is FALSE. An empty string otherwise.

=cut

sub Run {
  my ($command, $error_message, $fatal_error, $interactive) = @_;

  # Get caller.
  my ($package, $filename, $line, $subroutine) = caller(1);
  $subroutine = $subroutine ? $subroutine . ': ' : '';
  $subroutine =~ s/^main:://;

  if (!$command) {
    # Die on logic errors.
    die "ERROR: ${subroutine} Run: No command to run!";
  }

  if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
    $command =~ s/$Genoring::DOCKER_COMPOSE_COMMAND\s+(.*)--profile\s+"\*"/$Genoring::DOCKER_COMPOSE_COMMAND $1/;
    $command =~ s/$Genoring::DOCKER_COMPOSE_COMMAND\s+ps\s+(.*)--format\s+"[^"]*"/$Genoring::DOCKER_COMPOSE_COMMAND ps $1/;
    if ($command eq "$Genoring::DOCKER_COMPOSE_COMMAND up -d -y") {
      $command = "$Genoring::DOCKER_COMPOSE_COMMAND up -d";
    }
    elsif ($command =~ m/^\s*$Genoring::DOCKER_COMMAND\s*/) {
      # For docker commands, adjust parameters:
      # - volume names must be prefixed by project name.
      my $project_prefix = GetProjectName() . '_';
      $command =~ s/\s-v\s+([a-zA-Z0-9_\-]+):/ -v $project_prefix$1:/g;
    }
  }

  # Rewrite environment variables for Windows.
  if (($Genoring::COMPATIBILITY =~ /\bdos\b/)
      || ('Win32' eq GetOs())
  ) {
    # @todo Manage parameters quoting: single quotes to double quotes.
    # Manage environment parameters: $... to %...%.
    $command =~ s/\$\{(\w+)\}/%$1%/g;
  }

  if ($g_debug) {
    print "COMMAND: $g_exec_prefix$command\n";
  }

  $error_message ||= 'Execution failed!';
  $error_message = ($fatal_error ? 'ERROR: ' : 'WARNING: ')
    . $subroutine
    . $error_message;
  my $output = '';
  if ($interactive) {
    system($g_exec_prefix . $command);
  }
  else {
    if ($g_debug && ($command !~ m/\||\b\d>[^&]/)) {
      # Only debug commands without pipes and without output redirections to
      # files.
      my $full_command = "$g_exec_prefix$command";
      # Trim.
      $full_command =~ s/^\s+|\s+$//g;
      # Remove redirections.
      $full_command =~ s/\b\d>.+$//g;
      open(my $pipe, '-|', $full_command)
        or die("Can't launch child: $!\n");
      while (defined(my $line = <$pipe>)) {
        $output .= $line;
        print $line;
      }
    }
    else {
      $output = qx($g_exec_prefix$command);
    }
  }

  if ($?) {
    if ($? == -1) {
      $error_message = "$error_message (error $?)\n$!";
    }
    elsif ($? & 127) {
      $error_message = "$error_message\n"
        . sprintf(
          "Child died with signal %d, %s coredump\n",
          ($? & 127), ($? & 128) ? 'with' : 'without'
        );
    }
    else {
      $error_message = "$error_message " . sprintf("(error %d)", $? >> 8);
    }

    if ($fatal_error) {
      die($error_message . "\nOutput:\n--------------------------------------------------------------------------------\n$output\n--------------------------------------------------------------------------------\n");
    }
    else {
      warn($error_message);
    }
  }

  return $output;
}


=pod

=head2 CheckGenoringUser

B<Description>: Check if the user running GenoRing is the same as the one used
to setup the current site instance. If they differ, it will ask a user
confirmation to continue or exit.

B<ArgsCount>: 0

=over 4

=item $: (string) (O)

=back

B<Return>: (nothing)

=cut

sub CheckGenoringUser {
  my $genoring_uid = '';
  if (-r 'env/genoring_genoring.env') {
    $genoring_uid = GetEnvVariable('env/genoring_genoring.env', 'GENORING_UID');
  }
  # Test if 'GENORING_UID' is set and different from current effective user.
  # Also make sure the Docker command is not already using sudo to change the
  # user running dockers.
  if (($genoring_uid =~ m/\w/)
      && ($genoring_uid ne $>)
      && ($g_exec_prefix !~ m/^sudo /)
      && !Confirm("You are trying manage current GenoRing instance with a different account than the one used to setup that instance. This may lead to generation of files and directories with incorrect owner and permissions.\nContinue anyway with current user?")
  ) {
    # @todo Check equivalents on Windows and Mac systems.
    # Check if root with sudo capabilities.
    if (('Unix' eq GetOs())
        && (0 == $>)
        && (system('sudo -V >/dev/null 2>&1') == 0)
        && Confirm("You are logged in as root. Do you want to automatically switch to the account used to setup GenoRing?")
    ) {
      $g_exec_prefix = "sudo --user=#$genoring_uid --preserve-env=PWD,COMPOSE_PROJECT_NAME,COMPOSE_PROFILES,GENORING_PORT,GENORING_DIR,GENORING_VOLUMES_DIR,GENORING_NO_EXPOSED_VOLUMES,GENORING_RUNNING ";
    }
    else {
      die "Execution aborted!\n";
    }
  }
}


=pod

=head2 InitGenoringUser

B<Description>: Initializes GenoRing default user and group.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub InitGenoringUser {
  # Check if volumes are exposed.
  my $config = GetConfig();
  if ($g_flags->{'no-exposed-volumes'} || $config->{'no_exposed_volumes'}) {
    # Clear user and group to use fallback identifiers as there is nothing to
    # share between host and containers.
    $ENV{'GENORING_UID'} = 0;
    $ENV{'GENORING_GID'} = 0;
    return;
  }
  # Use setting user and group if available.
  if (-r 'env/genoring_genoring.env') {
    $ENV{'GENORING_UID'} = GetEnvVariable('env/genoring_genoring.env', 'GENORING_UID');
    $ENV{'GENORING_GID'} = GetEnvVariable('env/genoring_genoring.env', 'GENORING_GID');
    if (!$ENV{'GENORING_UID'} && ($ENV{'GENORING_UID'} ne '0')) {
      $ENV{'GENORING_UID'} = $>;
    }
    if (!$ENV{'GENORING_GID'} && ($ENV{'GENORING_GID'} ne '0')) {
      $ENV{'GENORING_GID'} = $) + 0;
    }
  }
}


=pod

=head2 StartGenoring

B<Description>: Starts GenoRing platform in the given mode (default: 'online').

B<ArgsCount>: 0-1

=over 4

=item $mode: (string) (O)

Running mode (ie. online|backend|offline mode). Must be one of:
- online: starts normally (in dev, staging or prod mode, according to config).
- backend: starts but disables CMS (no frontend).
- offline: starts CMS but in "offline" mode (admin can login and access the web
  interface while regular users can only access a maintenance page).
Default: "online".

=back

B<Return>: (nothing)

=cut

sub StartGenoring {
  # Get running mode.
  my ($mode) = @_;
  if ($mode && ($mode !~ m/^(?:online|backend|offline)$/)) {
    die "ERROR: StartGenoring: Invalid starting mode: '$mode'! Valid mode should be one of 'online', 'backend', 'offline'.\n";
  }
  # Set COMPOSE_PROFILES according to the selected environment.
  if (!$mode || ($mode eq 'online')) {
    # Get site environment.
    $mode = 'online';
    $ENV{'COMPOSE_PROFILES'} = GetProfile();
  }
  elsif ($mode eq 'backend') {
    $ENV{'COMPOSE_PROFILES'} = 'backend';
  }
  elsif ($mode eq 'offline') {
    $ENV{'COMPOSE_PROFILES'} = 'offline';
  }
  if ($g_debug) {
    print "DEBUG: Using profile '" . $ENV{'COMPOSE_PROFILES'} . "'.\n";
  }
  # Check that genoring docker is not already running.
  my ($id, $state, $name, $image) = IsContainerRunning($ENV{'COMPOSE_PROJECT_NAME'});
  if ($state && ($state =~ m/running/)) {
    my $compose_profile = _GetRunningProfiles();
    if ($g_debug) {
      print "DEBUG: Currently running with profile '" . $compose_profile . "'.\n";
    }
    # Check if it is running in the same mode.
    if ($compose_profile !~ m/^$ENV{'COMPOSE_PROFILES'}$/) {
      # Stop GenoRing.
      StopGenoring();
      # We need to restart in the correct mode.
      $state = 0;
    }
  }
  if (!$state || ($state !~ m/running/)) {
    ApplyLocalHooks('start');
    # External networks may have been removed since the Docker Compose file
    # generation.
    EnsureNetworks();
    # Serve the site under its base path if needed.
    _UpdateBasePathConfig();
    # Serve managed instances with current proxy server.
    _SyncManagedInstancesProxy();
    # Not running, start it.
    Run(
      "$Genoring::DOCKER_COMPOSE_COMMAND up -d -y",
      "Failed to start GenoRing ($mode mode)!",
      1,
      $g_debug || $g_flags->{'verbose'}
    );
  }
  # Apply container hooks.
  eval {WaitModulesReady();};
  if ($@) {
    warn "$@\nWARNING: GenoRing does not seem to have been initialized in allowed time. Applying container hooks may failed...\n";
  }
  if (!$mode || ($mode eq 'online')) {
    # Provide reverse proxy addresses to the online hooks.
    $ENV{'GENORING_REVERSE_PROXY_ADDRESSES'} = GetReverseProxyAddresses();
    ApplyContainerHooks('online');
  }
  elsif ($mode eq 'backend') {
    ApplyContainerHooks('backend');
  }
  elsif ($mode eq 'offline') {
    ApplyContainerHooks('offline');
  }
}


=pod

=head2 StopGenoring

B<Description>: Stops GenoRing platform by calling docker compose down.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub StopGenoring {
  if (IsInstalled()) {
    Run(
      "$Genoring::DOCKER_COMPOSE_COMMAND --profile \"*\" down --remove-orphans",
      "Failed to stop GenoRing!",
      1,
      $g_debug || $g_flags->{'verbose'}
    );
  }
  ApplyLocalHooks('stop');
}


=pod

=head2 RunShell

B<Description>: Runs a shell in the given service.

B<ArgsCount>: 0-1

=over 4

=item $service: (string) (O)

The service name. Default: "genoring".

=back

B<Return>: (nothing)

=cut

sub RunShell {
  my ($service) = @_;
  if (!$service) {
    $service = 'genoring';
  }
  my $service_name = GetContainerName($service);
  my $message = "'$service' shell ended.";

  my $command = 'bash';
  if ($g_flags->{'cmd'} && ($g_flags->{'cmd'} =~ m/[a-zA-Z]/)) {
    $command = $g_flags->{'cmd'};
    $message = "Failed to run '$command' in '$service' container!";
  }

  # Check if only local shell with environment variable is required.
  if ($g_flags->{'local'}) {
    print "Open local shell with GenoRing environement.\n";
    if ('bash' eq $command) {
      $command = "GENORING_SHELL=1 $command";
    }
    system($command);
    return;
  }

  my ($id, $state, $name, $image) = IsContainerRunning($service_name);
  my $warning_handler = $SIG{__WARN__};
  if ($state && ($state =~ m/running/)) {
    # Disable warning message when the docker container closes.
    $SIG{__WARN__} = sub {};
    # Always run as root.
    Run(
      "$Genoring::DOCKER_COMMAND exec -u 0 -it $service_name $command",
      $message,
      0,
      1
    );
  }
  else {
    # Run non-running dockers.
    # Get environment files and volumes from docker compose file.
    # @todo Maybe use module source service yaml file?
    my $services = GetServices();
    if (!$services->{$service}) {
      die "ERROR: service '$service' not found!\n";
    }

    my $image = $service;
    my $module = $services->{$service};
    my $env_data = join(' --env-file ', GetEnvironmentFiles($module));
    if ($env_data) {
      $env_data = ' --env-file ' . $env_data;
    }
    $env_data .= ' -e COMPOSE_PROJECT_NAME=' . $ENV{'COMPOSE_PROJECT_NAME'} . ' -e GENORING_HOST=' . $ENV{'GENORING_HOST'} . ' -e GENORING_PORT=' . $ENV{'GENORING_PORT'} . ' ';
    # Get image and add volumes if docker compose file is available (volumes
    # created).
    my $volumes_parameter = '';
    if (-f $Genoring::DOCKER_COMPOSE_FILE) {
      my $compose_data = ReadYaml($Genoring::DOCKER_COMPOSE_FILE);
      if (exists($compose_data->[0]->{services}->{$service})) {
        # Get image name.
        if (exists($compose_data->[0]->{services}->{$service}->{image})) {
          $image = $compose_data->[0]->{services}->{$service}->{image};
        }
        # Extract volumes section (default to empty array if not present).
        my $volumes = $compose_data->[0]->{services}->{$service}->{volumes} || [];
        foreach my $volume (@$volumes) {
          # Case 1: Short format "source:target" or "named_volume:target".
          if (!ref($volume)) {
            # Split on first colon to handle paths with colons (e.g., Windows paths).
            my ($source, $target) = split(/:/, $volume, 2);
            if (defined $target) {
              if ($source !~ m~^/~) {
                $source = GetVolumeName($source);
              }
              $volumes_parameter .= " -v $source:$target";
            }
          }
          # Case 2: Long format (hash with source/target keys).
          elsif (ref($volume) eq 'HASH') {
            if (exists $volume->{source} && exists $volume->{target}) {
              my $source = $volume->{source};
              if ($source !~ m~^/~) {
                $source = GetVolumeName($source);
              }
              $volumes_parameter .= ' -v ' . $source . ':' . $volume->{target};
            }
          }
        }
      }
      if ($volumes_parameter) {
        $volumes_parameter .= ' ';
      }
    }
    # Disable warning message when the docker container closes.
    $SIG{__WARN__} = sub {};
    my $output = Run(
      "$Genoring::DOCKER_COMMAND run " . $env_data . $volumes_parameter . ($g_flags->{'platform'} ? '--platform ' . $g_flags->{'platform'} . ' ' : '') . "-u 0 -it --rm $image $command",
      $message,
      0,
      1
    );
  }
  # Put back warning messages.
  $SIG{__WARN__} = $warning_handler;
}


=pod

=head2 GetLogs

B<Description>: Displays GenoRing logs. If the "-f" flag is used, follows logs.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub GetLogs {
  my $extra = join(' ', @_);
  if (exists($g_flags->{'f'})) {
    Run(
      "$Genoring::DOCKER_COMPOSE_COMMAND --profile \"*\" logs -f $extra",
      "Failed to get GenoRing logs!",
      undef,
      1
    );
  }
  else {
    Run(
      "$Genoring::DOCKER_COMPOSE_COMMAND --profile \"*\" logs $extra",
      "Failed to get GenoRing logs!",
      undef,
      1
    );
  }
}


=pod

=head2 GetDiagosticLogs

B<Description>: Displays GenoRing diagnostic logs.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub GetDiagosticLogs {
  # Provides diagnostic log.
  print '' . ('-' x 80) . "\nGenoring command: $0 " . join(' ', @ARGV) . "\n";
  # @todo Add environment variables.
  print Run("$Genoring::DOCKER_COMMAND -v 2>&1");
  print Run("$Genoring::DOCKER_COMPOSE_COMMAND version 2>&1");
  print Run("$Genoring::DOCKER_COMMAND buildx version 2>&1");
  print "\n" . ('-' x 80) . "\n";
  print Run("$Genoring::DOCKER_COMMAND ps 2>&1");
  print "\n" . ('-' x 80) . "\n";
  print Run("$Genoring::DOCKER_COMMAND volume ls 2>&1");
  print "\n" . ('-' x 80) . "\nConfig file:\n------------\n";
  if (open(my $fh, '<', 'config.yml')) {
    print do { local $/; <$fh> };
    close($fh);
  }
  else {
    print "Could not open config.yml: $!";
  }
  print "\n" . ('-' x 80) . "\nDocker compose file:\n--------------------\n";
  if (open(my $fh, '<', 'docker-compose.yml')) {
    print do { local $/; <$fh> };
    close($fh);
  }
  else {
    print "Could not open docker-compose.yml: $!";
  }
  print "\n" . ('-' x 80) . "\nSetup logs:\n-----------\n";
  print Run(
    "$Genoring::DOCKER_COMMAND run -v " . GetVolumeName('genoring-drupal-volume') . ":/opt/drupal " . ($g_flags->{'platform'} ? '--platform ' . $g_flags->{'platform'} . ' ' : '') . "-u 0 --rm genoring /usr/bin/cat /opt/drupal/genoring_setup.log",
    "Failed to get diagnostic log!",
    0,
    0
  );
  print "\n" . ('-' x 80) . "\nDocker compose logs:\n--------------------\n\n";
  GetLogs();
  print "\n" . ('-' x 80) . "\n";
}


=pod

=head2 GetStatus

B<Description>: Displays GenorRing or a given module status.

B<ArgsCount>: 0-1

=over 4

=item $module: (string) (O)

An optional module name.

=back

B<Return>: (nothing)

=cut

sub GetStatus {
  my ($module) = @_;
  if ($module) {
    my $module_state = GetModuleRealState($module);
    if (!$module_state) {
      print "$module state is unknown (no state available for this module).\n";
      return;
    }
    elsif ($module_state !~ m/running/) {
      print "$module is not running.\n";
      return;
    }
    else {
      print "$module is running.\n";
    }
  }
  else {
    my $state = GetState();
    if ('offline' eq $state) {
      $state = 'running in offline mode';
    }
    elsif ('backend' eq $state) {
      $state = 'running in backend mode';
    }
    print "GenoRing is " . ($state || 'not running') . ".\n";
  }
}


=pod

=head2 GetState

B<Description>: Returns the given GenorRing container state or a global state
for all GenoRing containers (ie. 'running' only if all a running, otherwise the
first non-running state). When all GenoRing containers are running, the global
state is 'offline' or 'backend' if the main container runs with the
corresponding profile (see _GetRunningProfiles()).

B<ArgsCount>: 0-1

=over 4

=item $container: (string) (O)

Container name.

=back

B<Return>: (string)

  The GenoRing or container state.

=cut

sub GetState {
  my ($container) = @_;
  my $state = '';
  if ($container) {
    (undef, $state) = IsContainerRunning($container);
    $state //= '';
  }
  else {
    # Docker Compose warnings (ie. unset variables) are output on stderr and
    # must not be parsed as container states.
    my $states = Run("$Genoring::DOCKER_COMPOSE_COMMAND ps --all --format \"{{.Names}} {{.State}}\" 2>$Genoring::NULL");
    my @lines = grep { !m/^\s*(?:WARN\[|time=|level=)/ } split(/\n+/, $states);
    if (@lines && ($lines[0] =~ m/^\s*Name\s+Command\s+State\s+Ports/)) {
      # Compatibility with unformatted output, re-format.
      # Skip headers.
      shift(@lines);
      shift(@lines);
      my @new_status;
      foreach my $line (@lines) {
        if (my ($name, $command, $container_state, $ports) = ($line =~ /^(\S+)\s{3,}(.+?)\s{3,}(.+?)\s{3,}(.*?)\s*$/)) {
          $container_state = ($container_state =~ m/Up/ ? 'running' : $container_state);
          push(@new_status, "$name $container_state");
        }
      }
      @lines = @new_status;
    }
    elsif (@lines && ($lines[0] =~ m/^NAME\s+IMAGE\s+COMMAND\s+SERVICE\s+CREATED\s+STATUS\s+PORTS/)) {
      # If "--format" is not taken into acount.
      # Skip header.
      shift(@lines);
      my @new_status;
      foreach my $line (@lines) {
        if (my ($name, $image, $command, $service, $created, $container_state, $ports) = ($line =~ /^(\S+)\s{3,}(.+?)\s{3,}(.+?)\s{3,}(.+?)\s{3,}(.+?)\s{3,}(.+?)\s{3,}(.*?)\s*$/)) {
          $container_state = ($container_state =~ m/Up/ ? 'running' : $container_state);
          push(@new_status, "$name $container_state");
        }
      }
      @lines = @new_status;
    }
    # If we got states, assume it is running by default and adjust after by
    # parsing lines.
    $state = (@lines && $lines[0]) ? 'running' : '';
    # Process status lines.
    foreach my $line (@lines) {
      if ($line !~ m/\s(?:running)\b/) {
        # Only keep the first non-running status.
        ($state) = ($line =~ m/^\S+\s+(\S+)/);
        $state //= '';
        last;
      }
    }
  }

  # If GenoRing is running, check its running mode from the profiles used by
  # its main container (the current process COMPOSE_PROFILES environment
  # variable does not reflect the running instance).
  if (!$container && ('running' eq $state)) {
    my $profiles = _GetRunningProfiles();
    if ($profiles =~ m/\boffline\b/) {
      $state = 'offline';
    }
    elsif ($profiles =~ m/\bbackend\b/) {
      $state = 'backend';
    }
  }

  return $state;
}


=pod

=head2 GetRunningMode

B<Description>: Returns the running mode of the GenoRing instance, based on its
main container only. Unlike GetState(), other containers that are not running
(ie. a crashed or one-shot secondary container) do not hide the fact that
GenoRing is serving its site. This must be used to know in which mode GenoRing
must be put back after an operation.

B<ArgsCount>: 0

B<Return>: (string)

'running' (online), 'backend' or 'offline' when the main container is running,
an empty string otherwise.

=cut

sub GetRunningMode {
  my (undef, $state) = IsContainerRunning($ENV{'COMPOSE_PROJECT_NAME'});
  if (!$state || ($state !~ m/^running$/)) {
    return '';
  }
  my $profiles = _GetRunningProfiles();
  if ($profiles =~ m/\boffline\b/) {
    return 'offline';
  }
  elsif ($profiles =~ m/\bbackend\b/) {
    return 'backend';
  }
  return 'running';
}


=pod

=head2 _GetRunningProfiles

B<Description>: Returns the Docker Compose profiles used by the running GenoRing
main container (its COMPOSE_PROFILES environment variable). Replacement main
containers are expected to provide this variable too.

B<ArgsCount>: 0

B<Return>: (string)

The running profiles or an empty string if the main container is not running
or the profiles could not be read.

=cut

sub _GetRunningProfiles {
  my $profiles = Run(
    "$Genoring::DOCKER_COMMAND exec $ENV{'COMPOSE_PROJECT_NAME'} sh -c 'printf \"\$COMPOSE_PROFILES\"' 2>$Genoring::NULL",
    'Failed to get GenoRing running profiles.',
    0,
    0
  );
  return defined($profiles) ? $profiles : '';
}


=pod

=head2 IsInstalled

B<Description>: Tells if a GenoRoing instance is installed.

B<ArgsCount>: 0

B<Return>: (boolean)

A true value if installed, a false value otherwise.

=cut

sub IsInstalled {
  return -e $Genoring::DOCKER_COMPOSE_FILE;
}


=pod

=head2 IsContainerRunning

B<Description>: Tells if the given container name is currently running.

B<ArgsCount>: 1

=over 4

=item $container: (string) (R)

The container name.

=back

B<Return>: (list)

The container identifier, the state string, the container name and the image
name of the running container or an empty list otherwise.
The state string should be one of "created", "running", "restarting", "paused",
"dead" or "exited".

=cut

sub IsContainerRunning {
  my ($container) = @_;
  if (!$container) {
    warn "WARNING: IsContainerRunning: Missing container name!";
    return ();
  }
  my $ps_all = Run("$Genoring::DOCKER_COMMAND ps --all --filter name=^$container\\\$ --format \"{{.ID}} {{.State}} {{.Names}} {{.Image}}\" 2>$Genoring::NULL");
  my @ps = split(/\n+/, $ps_all);
  if (@ps) {
    return split(/\s+/, shift(@ps));
  }
  return ();
}


=pod

=head2 GetModuleRealState

B<Description>: Returns the given module real state (can be different from the
state returned by Docker). It calls the module state hook (hooks/state.pl).
If $progress is set, it will try $Genoring::STATE_MAX_TRIES seconds to check if the module
is not running and displays logs.
If the state is not available (ex. modules with no own services), an empty
string is returned and can not be considered as a running or a
non-running state: it is just not available and the module might be running or
not, depending on the existing services it relies on.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

Module name.

=item $progress: (boolean) (O)

If set, waits for the module to be running and displays its services logs
meanwhile.

=back

B<Return>: (string)

The module state. Should be one of "created", "running", "restarting", "paused",
"dead", "exited" or an empty string if not available.

=cut

sub GetModuleRealState {
  my ($module, $progress) = @_;

  if (!$module) {
    die "ERROR: GetModuleRealState: Missing module name!";
  }

  my $state = '';
  my $state_hook = File::Spec->catfile($Genoring::MODULES_DIR, $module, 'hooks', 'state.pl');
  if (-e $state_hook) {
    my $tries = $g_flags->{'health-timeout'};
    $state = Run("perl $state_hook 2>&1", "Failed to get $module module state!", 1);
    print "Checking if $module module is ready (see logs below for errors)...\n\n" if $progress;
    my $logs = '';
    # Does not work on Windows.
    my $terminal_width = qx(tput cols 2>&1);
    my $fixed_width = 0;
    if ($? || !$terminal_width || ($terminal_width !~ m/^\d+/)) {
      $terminal_width = 0;
      $fixed_width = 80;
    }
    else {
      # For line breaks.
      --$terminal_width;
    }
    while ((--$tries || (Confirm("The process appears to be longer than expected. Continue?") && ($tries = $g_flags->{'health-timeout'})))
      && ($state !~ m/running/i)
    ) {
      if ($progress) {
        # Count number of lines currently displayed.
        my @log_lines = split(/\n/, $logs);
        my $line_count = ($logs =~ tr/\n//);
        if ($terminal_width) {
          foreach my $log_line (@log_lines) {
            # Count long string lines split accross multiple terminal lines.
            if (1 < length($log_line)) {
              $line_count += int((length($log_line) - 1) / $terminal_width);
            }
          }
        }
        # Go back on terminal display to override.
        if ($line_count) {
          print "\r\033[$line_count"."F";
        }
        # Get current logs.
        $logs = '';
        foreach my $service (@{GetModuleServices($module)}) {
          my $service_name = GetContainerName($service);
          if (IsContainerRunning($service_name)) {
            $logs .= "==> $service:\n" . qx($g_exec_prefix $Genoring::DOCKER_COMMAND logs -n 4 $service_name 2>&1) . "\n";
          }
        }
        # Remove non-printable characters (ie. from "space" to "tild", and keep line breaks).
        $logs =~ s/[^ -~\n]+//g;
        if ($logs) {
          @log_lines = split(/\n/, $logs);
          my $new_line_count = ($logs =~ tr/\n//);
          $logs = '';
          if ($terminal_width) {
            foreach my $log_line (@log_lines) {
              # Cut too long lines.
              $log_line =  substr($log_line, 0, ($terminal_width - 1));
              $logs .= $log_line . (' ' x ($terminal_width - length($log_line) % ($terminal_width))) . "\n";
            }
          }
          elsif ($fixed_width) {
            foreach my $log_line (@log_lines) {
              if (length($log_line) >= $fixed_width) {
                # # Other approach: split long lines in multiple lines.
                # # Problem: very long lines could take a lot of split lines and
                # # are hidding previous log lines.
                # my @sub_lines = ($log_line =~ m/(.{0,$fixed_width})/gs);
                # $log_line =  join("\n", @sub_lines) . (' ' x ($fixed_width - length($log_line) % $fixed_width)) . "\n";
                # $new_line_count += scalar(@sub_lines) - 1;
                # Cut too long lines.
                $log_line =  substr($log_line, 0, $fixed_width) . "\n";
              }
              else {
                $log_line .=  (' ' x ($fixed_width - length($log_line) % $fixed_width)) . "\n"
              }
              $logs .= $log_line;
            }
          }
          # Clear previous log lines that where not overwritten.
          if ($new_line_count < $line_count) {
            my $line_width = ($terminal_width || $fixed_width);
            my $line_diff = $line_count - $new_line_count;
            print(((' ' x  $line_width) . "\n") x $line_diff);
          }
          print $logs;
        }
        else {
          print '.';
        }
      }
      sleep(1);
      $state = Run("perl $state_hook 2>&1", "Failed to get $module module state!", 1);
    }
  }
  else {
    # Check if module containers are running.
    # Get module services.
    foreach my $service (@{GetModuleServices($module)}) {
      # Check service is running.
      my $service_name = GetContainerName($service);
      my $service_state = GetState($service_name);
      if ($service_state !~ m/^(?:running|backend|offline)$/) {
        return $service_state;
      }
    }
  }
  return $state;
}


=pod

=head2 WaitModulesReady

B<Description>: Wait until all enabled modules are ready.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub WaitModulesReady {
  my $modules = [@_];
  if (!@$modules) {
    $modules = GetModules(1);
  }
  foreach my $module (@$modules) {
    my $state = GetModuleRealState($module, 1);
    if ($state && ($state !~ m/running/i)) {
      my $logs = '';
      foreach my $service (@{GetModuleServices($module)}) {
        my $service_name = GetContainerName($service);
        my $service_state = GetState($service_name);
        if ($service_state && ($service_state !~ m/running/)) {
          $logs .= "==> $service:\n" . qx($g_exec_prefix $Genoring::DOCKER_COMMAND logs -n 10 $service_name 2>&1) . "\n\n";
        }
      }
      die sprintf(
        "LOGS: %s\n\nERROR: WaitModulesReady: Failed to get $module module initialized in less than %d min (state $state)!\n", $logs, $g_flags->{'health-timeout'}/60
      );
    }
  }
}


=pod

=head2 Reinitialize

B<Description>: Remove all configs, and volume data. Remove GenoRing persitant
docker elements to allow a new reinstallation from scratch. Ask confirmation
before performing destructives tasks.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub Reinitialize {
  if (!exists($g_flags->{'f'})) {
    #  Warn and ask for confirmation.
    if (!Confirm("WARNING: This will stop all GenoRing containers, REMOVE their local data ('volumes' directory content) and reset GenoRing config! GenoRing backups ('$Genoring::SYSBACKUPS_DIR' directory) are kept. This operation can not be undone so make backups before as needed. Are you sure you want to continue?")) {
      print "Operation canceled!\n";
      exit(0);
    }
  }
  my $config = GetConfig();

  # Stop genoring.
  print "- Stop GenoRing...\n";
  eval {StopGenoring();};
  if ($@) {
    print "  ...Failed.\n$@\n";
  }
  else {
    print "  ...OK.\n";
  }

  # Cleanup containers.
  print "- Pruning stopped containers...\n";
  Run(
    "$Genoring::DOCKER_COMMAND container prune -f",
    "Failed to prune containers!",
    0,
    $g_debug || $g_flags->{'verbose'}
  );
  print "  ...Done.\n";

  # Remove docker images if needed.
  if (exists($g_flags->{'delete-containers'})) {
    print "- Removing all containers...\n";
    DeleteAllContainers();
    print "  ...Done.\n";
  }

  # Remove all GenoRing volumes.
  print "- Removing all GenoRing volumes...\n";
  my $modules = GetModules();
  foreach my $module (@$modules) {
    my $volumes = GetModuleVolumes($module);
    if (@$volumes) {
      Run(
        "$Genoring::DOCKER_COMMAND volume rm -f " . join(' ', map { GetVolumeName($_) } @$volumes),
        "Failed to remove GenoRing volumes for module '$module'!",
        0,
        $g_debug || $g_flags->{'verbose'}
      );
    }
    # Remove internal volumes if not exposed (ie. not cleaned by "volumes" local
    # directory cleaning).
    if ($g_flags->{'no-exposed-volumes'} || $config->{'no_exposed_volumes'}) {
      my $module_info = GetModuleInfo($module);
      my @module_volumes;
      foreach my $module_volume (keys(%{$module_info->{'volumes'}})) {
        if (!grep { $_ eq $module_volume } @$volumes) {
          push(@module_volumes, $module_volume);
        }
      }
      if (@module_volumes) {
        Run(
          "$Genoring::DOCKER_COMMAND volume rm -f " . join(' ', map { GetVolumeName($_) } @module_volumes),
          "Failed to remove GenoRing internal volumes for module '$module'!",
          0,
          $g_debug || $g_flags->{'verbose'}
        );
      }
    }
  }
  print "  ...OK.\n";

  # Uninstall all modules.
  print "- Uninstall all modules...\n";
  my $volumes_exists = -d $Genoring::VOLUMES_DIR;
  foreach my $module (@$modules) {
    ApplyLocalHooks('uninstall', $module);
  }
  # Remove "volumes" directory created by docker.
  if (!$volumes_exists && -d $Genoring::VOLUMES_DIR) {
    rmdir $Genoring::VOLUMES_DIR;
  }
  print "  ...OK.\n";

  # Clear config.
  print "- Clearing config...\n";
  unlink $Genoring::CONFIG_FILE;
  unlink $Genoring::DOCKER_COMPOSE_FILE;
  unlink $Genoring::DOCKER_COMPOSE_OVERRIDE_FILE;
  unlink $Genoring::EXTRA_HOSTS;
  RemoveDependencyFiles();
  print "  ...OK.\n";

  # Clear environment files.
  if (!$g_flags->{'preserve-env'}) {
    RemoveEnvFiles();
  }

  ClearInternalCache();

  print "Reinitialization done!\n";
}


=pod

=head2 SetupGenoring

B<Description>: Initializes GenoRing system with user inputs.

B<ArgsCount>: 0-1

=over 4

=item $module: (string) (O)

If set, only initializes the given module (environment, local "init" hooks and
container "enable" hooks). Otherwise, all enabled modules are initialized and
the core "genoring" module is enabled if no module is enabled yet.

=back

B<Return>: (nothing)

=cut

sub SetupGenoring {
  my ($module) = @_;

  # Make sure we have the core module enabled at least.
  if (!$module) {
    my $modules = GetModules(1);
    if (!@$modules) {
      SetModuleConf('genoring');
      $modules = GetModules(1);
    }
  }
  if (!exists($g_flags->{'quiet-build'})) {
    # Build missing containers with sources.
    BuildMissingContainers();
  }
  # Process environment variables and ask user for inputs for variables with
  # tags SET and OPT.
  print "- Setup environment...\n";
  SetupGenoringEnvironment(undef, $module);
  print "  ...Environment setup done.\n";

  # Update GenoRing default user.
  InitGenoringUser();

  # Generate docker-compose.yml...
  print "- Generating Docker Compose main file...\n";
  GenerateDockerComposeFile();
  print "  ...Docker Compose file generated.\n";

  # Apply global initialization hooks (modules/*/hooks/init.pl).
  print "- Initialiazing modules...\n";
  ApplyLocalHooks('init', $module);
  print "  ...Modules initialiazed on local system...\n";

  # Start dockers in backend mode.
  print "  - Starting GenoRing backend (in offline mode) for initialization...\n";
  StartGenoring('offline');
  print "    ...OK...\n";

  # Apply docker initialization hooks of each enabled module service for each
  # enabled module service (ie. modules/"svc1"/hooks/init_"svc2".sh).
  print "  - Applying container initialization hooks...\n";
  ApplyContainerHooks('enable', $module, 1);
  print "  ...Modules initialiazed.\n";
}


=pod

=head2 SetupGenoringEnvironment

B<Description>: Ask user to set GenoRing environment variables.

B<ArgsCount>: 0-2

=over 4

=item $reset: (boolean) (U)

Force environment file re-generation.

=item $setup_module: (string) (O)

A specific module name.

=back

B<Return>: (nothing)

=cut

sub SetupGenoringEnvironment {
  my ($reset, $setup_module) = @_;
  my $user_input;

  # Create environment directory.
  mkdir('env') unless (-d 'env');
  RestrictPermissions('env', $Genoring::PRIVATE_DIR_MODE);

  # @todo Only display if there are new environment files to setup.
  print <<"___SETUPGENORINGENVIRONMENT_INSTALL_TEXT___";
To continue, you may be asked to provide values for some setting variables for
each module.
___SETUPGENORINGENVIRONMENT_INSTALL_TEXT___

  # Get enabled modules or specified module.
  my $modules;
  if ($setup_module) {
    $modules = [$setup_module];
  }
  else {
    $modules = GetModules(1);
  }
  my %env_vars;
SETUPGENORINGENVIRONMENT_MODULES:
  foreach my $module (@$modules) {
    $env_vars{$module} = {};
    # List module env files.
    if (!-d "$Genoring::MODULES_DIR/$module/env") {
      next SETUPGENORINGENVIRONMENT_MODULES;
    }
    opendir(my $dh, "$Genoring::MODULES_DIR/$module/env")
      or die "ERROR: SetupGenoringEnvironment: Failed to access '$Genoring::MODULES_DIR/$module/env' directory!\n$!";
    my @env_files = (grep { $_ =~ m/^[^\.].*\.env$/ && -r "$Genoring::MODULES_DIR/$module/env/$_" } readdir($dh));
    closedir($dh);
SETUPGENORINGENVIRONMENT_ENV_FILES:
    foreach my $env_file (@env_files) {
      # Check if environment file already set.
      if (!$reset && (-s "env/${module}_$env_file")) {
        next SETUPGENORINGENVIRONMENT_ENV_FILES;
      }
      # Parse each env file to get parametrable elements.
      my $env_fh;
      if (open($env_fh, '<:utf8', "$Genoring::MODULES_DIR/$module/env/$env_file")) {
        my ($envvar_name, $envvar_desc, $envvar_default, $is_setting, $is_optional, $previous_content) = ('', '', '', 0, 0, '');
        $env_vars{$module}->{$env_file} = [];
        while (my $line = <$env_fh>) {
          if ($line =~ m/^\s*$/) {
            # Clear if empty line.
            ($envvar_name, $envvar_desc, $envvar_default, $is_setting, $is_optional) = ('', '', '', 0, 0);
          }
          elsif ($line =~ m/^#\s+\@default\s+(.*)/) {
            $envvar_default = $1;
          }
          elsif ($line =~ m/^#\s+\@tags\s+(.*)/) {
            my $tags = $1;
            if ($tags =~ m/SET/) {
              $is_setting = 1;
            }
            else {
              $is_setting = 0;
            }
            if ($tags =~ m/OPT/) {
              $is_optional = 1;
            }
            else {
              $is_optional = 0;
            }
          }
          elsif (!$envvar_name && ($line =~ m/^#\s+(\w.+)/)) {
            # Env var name.
            $envvar_name = $1;
          }
          elsif ($envvar_name && ($line =~ m/^#/)) {
            # Env var description.
            # Skip first empty line.
            if ($envvar_desc || ($line =~ m/\w/)) {
              $envvar_desc .= substr($line, 2) . "\n";
            }
          }
          elsif ($line =~ m/^\s*(\w+)\s*[=:]\s*(.*)$/) {
            if ($is_setting || $is_optional) {
              my ($name, $value) = ($1, $2);
              # Special case to manage GENORING_UID, GENORING_GID and GENORING_HOST.
              if (('genoring' eq $module) && ('genoring.env' eq $env_file) && ($value !~ m/\w/)) {
                if ('GENORING_UID' eq $name) {
                  $value = $ENV{'GENORING_UID'};
                }
                elsif ('GENORING_GID' eq $name) {
                  $value = $ENV{'GENORING_GID'};
                }
                elsif ('GENORING_HOST' eq $name) {
                  $value = $ENV{'GENORING_HOST'};
                }
              }
              push(
                @{$env_vars{$module}->{$env_file}},
                {
                  'var' => $name,
                  'name' => $envvar_name,
                  'description' => $envvar_desc,
                  'current' => $value,
                  'default' => $envvar_default,
                  'is_setting' => $is_setting,
                  'is_optional' => $is_optional,
                  'module' => $module,
                  'env_file' => $env_file,
                  'previous_content' => $previous_content,
                }
              );
              # Clear line to exclude it from previous content.
              $line = '';
              # Reset previous content.
              $previous_content = '';
            }
            # Reset for next env var.
            ($envvar_name, $envvar_desc, $envvar_default, $is_setting, $is_optional) = ('', '', '', 0, 0);
          }
          else {
            # Unsupported line.
            # warn "WARNING: Unsupported line in '$Genoring::MODULES_DIR/$module/env/$env_file':\n$line\n";
            ($envvar_name, $envvar_desc, $envvar_default, $is_setting, $is_optional) = ('', '', '', 0, 0);
          }
          $previous_content .= $line;
        }
        close($env_fh);

        my $next_envfile = 0;
        while (!$next_envfile) {
          # Now get user input to fill env file.
          if (@{$env_vars{$module}->{$env_file}}) {
            print "Settings for \"$env_file\"\n";
          }
          foreach my $envvar (@{$env_vars{$module}->{$env_file}}) {
            my $next_envvar = 0;
            my @options = ('s', 'h');
            print "* " . ($envvar->{'name'} || $envvar->{'var'}) . "\n";
            if (defined($envvar->{'default'})) {
              print "  Default value: " . $envvar->{'default'} . "\n";
              push(@options, 'd');
            }
            if (defined($envvar->{'current'})) {
              print "  Current value: " . $envvar->{'current'} . "\n";
              push(@options, 'k');
            }
            # Check if optional settings should be skipped.
            if (defined($g_flags->{'minimal'}) && ($envvar->{'is_optional'})) {
              if (!defined($envvar->{'current'})) {
                $envvar->{'current'} = $envvar->{'default'};
              }
              $next_envvar = 1;
            }
            elsif (defined($g_flags->{'default'})) {
              if (!defined($envvar->{'current'})) {
                $envvar->{'current'} = $envvar->{'default'};
              }
              $next_envvar = 1;
            }
            while (!$next_envvar) {
              print "  Hit 'S' to set a new value, 'K' to keep current value, 'D' to use default value\n  and 'H' to display help and this prompt again (" . join('/', @options) . "): ";
              $user_input = <STDIN>;
              if ($user_input =~ m/s/i)  {
                print "  Enter a new value:\n";
                $user_input = <STDIN>;
                chomp $user_input;
                $envvar->{'current'} = $user_input;
                $next_envvar = 1;
              }
              elsif (defined($envvar->{'current'}) && ($user_input =~ m/k/i))  {
                $next_envvar = 1;
              }
              elsif (defined($envvar->{'default'}) && ($user_input =~ m/d/i))  {
                $envvar->{'current'} = $envvar->{'default'};
                $next_envvar = 1;
              }
              elsif ($user_input =~ m/h/i)  {
                if ($envvar->{'description'}) {
                  print
                    "\nDESCRIPTION:\n============\n"
                    . ($envvar->{'name'} || $envvar->{'var'}) . "\n\n"
                    . $envvar->{'description'} . "\n";
                }
                else {
                  print "Sorry, no description available.\n";
                }
              }
            }
          }
          if (@{$env_vars{$module}->{$env_file}}) {
            print "\nNew settings ($env_file):\n";
            foreach my $envvar (@{$env_vars{$module}->{$env_file}}) {
               print "* " . ($envvar->{'name'} || $envvar->{'var'}) . ": " . $envvar->{'current'} . "\n";
            }
            # Note: "-yes" validates the settings entered but "-no" must not
            # reject them, the user is asked instead.
            if ($g_flags->{'default'} || Confirm('Validate these settings?', $g_flags->{'no'})) {
              # Save changes.
              if (open($env_fh, '>:utf8', "env/${module}_$env_file")) {
                foreach my $envvar (@{$env_vars{$module}->{$env_file}}) {
                   print {$env_fh} $envvar->{'previous_content'} . $envvar->{'var'} . "=" . $envvar->{'current'} . "\n";
                   # Special case for host name.
                   if (('genoring' eq $module) && ('genoring.env' eq $env_file) && ($envvar->{'var'} eq 'GENORING_HOST')) {
                     $ENV{'GENORING_HOST'} = $envvar->{'current'};
                   }
                }
                print {$env_fh} $previous_content;
                close($env_fh);
              }
              else {
                die "ERROR: failed to save environment file 'env/${module}_$env_file':\n$!\n";
              }
              $next_envfile = 1;
            }
          }
          else {
            # Nothing to change, copy file.
            if (open($env_fh, '>:utf8', "env/${module}_$env_file")) {
              print {$env_fh} $previous_content;
              close($env_fh);
            }
            else {
              die "ERROR: failed to save environment file 'env/${module}_$env_file':\n$!\n";
            }
            $next_envfile = 1;
          }
          RestrictPermissions("env/${module}_$env_file", $Genoring::PRIVATE_FILE_MODE);
        }
      }
      else {
        die "ERROR: failed to open environment file '$Genoring::MODULES_DIR/$module/env/$env_file':\n$!\n";
      }
    }
  }
}


=pod

=head2 _ReadServiceImage

B<Description>: Returns the Docker image declared by the service definition
file of the given module service (i.e. "services/<service>.yml" or
"services/alt/<service>.yml"). Dies if the service has no definition file.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module name owning the service.

=item $service: (string) (R)

The service name.

=back

B<Return>: (scalar)

The "image" entry of the service definition as loaded by ReadYaml (can be a
plain string, but also a structure depending on the service definition file).

=cut

sub _ReadServiceImage {
  my ($module, $service) = @_;
  my $service_path = File::Spec->catfile($Genoring::MODULES_DIR, $module, 'services', "$service.yml");
  if (!-f $service_path) {
    $service_path = File::Spec->catfile(
      $Genoring::MODULES_DIR, $module, 'services', 'alt', "$service.yml"
    );
  }
  if (!-f $service_path) {
    die "ERROR: Service '$service' from module '$module' has no service definition.\n";
  }
  my $yaml = ReadYaml($service_path);
  return $yaml->[0]->{'image'};
}


=pod

=head2 _GetServiceImage

B<Description>: Returns the literal Docker image name declared by the given
module service. Dies if the service has no image or if its image is not a
literal string (i.e. a structure or containing shell variables), as such
images can not support overrides.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module name owning the service.

=item $service: (string) (R)

The service name.

=back

B<Return>: (string)

The Docker image name.

=cut

sub _GetServiceImage {
  my ($module, $service) = @_;
  my $image = _ReadServiceImage($module, $service);
  if (!$image || ('HASH' eq ref($image)) || ('ARRAY' eq ref($image)) || ($image =~ /\$/)) {
    die "ERROR: Service '$service' from module '$module' must define a literal Docker image to support overrides.\n";
  }
  return $image;
}


=pod

=head2 _OverrideImagePrefix

B<Description>: Returns the Docker image name prefix to use for temporary
override stage images of the given service (i.e.
"genoring-override-<project>-<service>"),
with project and service names lowercased and normalized to only contain
alphanumerical characters, ".", "_" and "-".

B<ArgsCount>: 1

=over 4

=item $service: (string) (R)

The service name.

=back

B<Return>: (string)

The override image name prefix (without tag).

=cut

sub _OverrideImagePrefix {
  my ($service) = @_;
  my $project = GetProjectName();
  $project = lc($project);
  $project =~ s/[^a-z0-9_.-]+/-/g;
  $service = lc($service);
  $service =~ s/[^a-z0-9_.-]+/-/g;
  return "genoring-override-$project-$service";
}


=pod

=head2 _OverrideImageName

B<Description>: Returns the Docker image name to use for the final image of a
service override chain (i.e. "genoring-override-<service>:<key>"). The key is
a short hash computed from the service name, the module owning the service,
its base image and the ordered list of modules providing the overrides. This
way, an overridden image never replaces the original service image, and
instances sharing the same override set share the same image while instances
with a different override set use a different image.

B<ArgsCount>: 2

=over 4

=item $service: (string) (R)

The service name.

=item $plan: (hash ref) (R)

The service override plan as returned by _GetServiceOverridePlans().

=back

B<Return>: (string)

The override image name (with tag).

=cut

sub _OverrideImageName {
  my ($service, $plan) = @_;
  my $key = substr(
    Digest::SHA::sha1_hex(
      join(
        "\0",
        $service,
        $plan->{'owner'} || '',
        $plan->{'base_image'} || '',
        map { $_->{'module'} } @{$plan->{'overrides'}}
      )
    ),
    0,
    $Genoring::OVERRIDE_KEY_LENGTH
  );
  $service = lc($service);
  $service =~ s/[^a-z0-9_.-]+/-/g;
  return "genoring-override-$service:$key";
}


=pod

=head2 _IsServiceImage

B<Description>: Tells if the given Docker image name corresponds to the given
service image, either its original image (named after the service) or one of
its override images.

B<ArgsCount>: 2

=over 4

=item $service: (string) (R)

The service name.

=item $image: (string) (R)

The Docker image name.

=back

B<Return>: (boolean)

True if the image is the service image or one of its override images.

=cut

sub _IsServiceImage {
  my ($service, $image) = @_;
  my $normalized = lc($service);
  $normalized =~ s/[^a-z0-9_.-]+/-/g;
  return ($image eq $service)
    || ($image eq "$service:latest")
    || ($image =~ m/^genoring-override-\Q$normalized\E:[0-9a-f]+$/);
}


=pod

=head2 _GetFileDigest

B<Description>: Returns the SHA-1 hexadecimal digest of the given file content
or an empty string if the file can not be read.

B<ArgsCount>: 1

=over 4

=item $path: (string) (R)

The file path.

=back

B<Return>: (string)

The file digest.

=cut

sub _GetFileDigest {
  my ($path) = @_;
  return '' if !-r $path;
  my $digest = eval { Digest::SHA->new(1)->addfile($path, 'b')->hexdigest(); };
  return $digest || '';
}


=pod

=head2 _GetDockerImageLabels

B<Description>: Returns the labels of the given local Docker image.

B<ArgsCount>: 1

=over 4

=item $image: (string) (R)

The Docker image name.

=back

B<Return>: (hash ref)

The image labels (empty if the image is not available or has no labels).

=cut

sub _GetDockerImageLabels {
  my ($image) = @_;
  my $labels = eval {
    my $output = Run(
      "$Genoring::DOCKER_COMMAND image inspect --format "
        . _ShellQuote('{{json .Config.Labels}}') . ' '
        . _ShellQuote($image) . " 2>$Genoring::NULL"
    );
    $output =~ s/^\s+|\s+$//g;
    $output ? JSON::PP->new->allow_nonref->decode($output) : undef;
  };
  return ('HASH' eq ref($labels)) ? $labels : {};
}


=pod

=head2 _GetDockerImageId

B<Description>: Returns the Docker image identifier of the given image, or an
empty string if the image is not available locally.

B<ArgsCount>: 1

=over 4

=item $image: (string) (R)

The Docker image name.

=back

B<Return>: (string)

The Docker image identifier or an empty string.

=cut

sub _GetDockerImageId {
  my ($image) = @_;
  my $image_id = Run(
    "$Genoring::DOCKER_COMMAND images -q " . _ShellQuote($image) . ' 2>&1'
  );
  $image_id =~ s/^\s+|\s+$//g;
  return $image_id;
}


=pod

=head2 _GetServiceOverridePlans

B<Description>: Computes the service override plans for all services targeted
by overrides declared by enabled modules (from their module info "overrides"
section). For each overridden service, the plan contains the owner module,
the base image, the source directory, the list of override Dockerfiles (with
their content digest) and a signature used to detect changes. Dies on
invalid override declarations or missing Dockerfiles.

B<ArgsCount>: 1-2

=over 4

=item $services: (hash ref) (R)

A mapping of service names to their owner module, as returned by
GetServices().

=item $service_filter: (string) (O)

If supplied, only plans for this active service are generated.

=back

B<Return>: (hash ref)

A mapping of overridden service names to their override plan (with "owner",
"base_image", "source_dir", "has_source", "overrides" and "signature" keys).

=cut

sub _GetServiceOverridePlans {
  my ($services, $service_filter) = @_;
  my %plans;
  my $enabled_modules = GetModules(1);
  my @declarations;

  foreach my $module (@$enabled_modules) {
    my $module_info = GetModuleInfo($module);
    my $module_overrides = $module_info->{'overrides'} || {};
    if ('HASH' ne ref($module_overrides)) {
      die "ERROR: Invalid overrides section in module '$module': expected a mapping.\n";
    }

    foreach my $target (sort keys(%$module_overrides)) {
      my $override = $module_overrides->{$target};
      if ('HASH' ne ref($override)) {
        die "ERROR: Invalid override for service '$target' in module '$module': expected a mapping.\n";
      }
      if (exists($override->{'alternatives'})) {
        if ('ARRAY' ne ref($override->{'alternatives'})) {
          die "ERROR: Invalid alternatives list for override '$target' in module '$module'.\n";
        }
        my $module_config = GetModuleConf($module);
        my $selected = $module_config->{'alternative'} || $module;
        next if !grep { $_ eq $selected } @{$override->{'alternatives'}};
      }
      push(
        @declarations,
        {
          'module' => $module,
          'target' => $target,
          'version' => $module_info->{'version'} || '',
        }
      );
    }
  }

  return \%plans if !@declarations;

  foreach my $service (sort keys(%$services)) {
    next if defined($service_filter) && $service ne $service_filter;
    my $owner = $services->{$service};
    my @matching;
    my $base_image;
    foreach my $declaration (@declarations) {
      if (($declaration->{'target'} eq $service)
        || ($declaration->{'target'} eq "genoring-$service")
      ) {
        push(@matching, $declaration);
        next;
      }
      $base_image ||= _ReadServiceImage($owner, $service);
      if (defined($base_image) && ($declaration->{'target'} eq $base_image)) {
        push(@matching, $declaration);
      }
    }
    next if !@matching;
    $base_image = _GetServiceImage($owner, $service);

    my $source_dir = File::Spec->catdir($Genoring::MODULES_DIR, $owner, 'src', $service);
    my $plan = {
      'owner' => $owner,
      'base_image' => $base_image,
      'source_dir' => $source_dir,
      'has_source' => (-d $source_dir ? 1 : 0),
      'overrides' => [],
    };
    foreach my $declaration (@matching) {
      my $dockerfile = File::Spec->catfile(
        $Genoring::MODULES_DIR, $declaration->{'module'}, 'services', 'overrides',
        "$declaration->{'target'}.dockerfile"
      );
      if (!-r $dockerfile) {
        die "ERROR: Module '$declaration->{'module'}' declares an override for '$service' but '$dockerfile' is missing or unreadable.\n";
      }
      push(
        @{$plan->{'overrides'}},
        {
          %$declaration,
          'dockerfile' => $dockerfile,
          'digest' => _GetFileDigest($dockerfile),
        }
      );
    }

    my $owner_info = GetModuleInfo($owner);
    my @signature_parts = ($owner, $owner_info->{'version'} || '', $base_image);
    if ($plan->{'has_source'}) {
      my $dockerfile = File::Spec->catfile($source_dir, 'Dockerfile');
      $dockerfile = File::Spec->catfile($source_dir, 'Dockerfile.default')
        if !-f $dockerfile;
      push(@signature_parts, _GetFileDigest($dockerfile));
    }
    foreach my $override (@{$plan->{'overrides'}}) {
      push(
        @signature_parts,
        $override->{'module'},
        $override->{'version'},
        $override->{'target'},
        $override->{'digest'},
      );
    }
    $plan->{'signature'} = join('|', @signature_parts);
    $plans{$service} = $plan;
  }

  return \%plans;
}


=pod

=head2 ApplyServiceOverrides

B<Description>: Applies active service image overrides to a service after its
base image has been built (or when the public base image is used). Chains the
override Dockerfiles to generate the final Docker image and saves the result
in the global config ("service_overrides" section). Dies on build failures and
cleans up temporary stage images.

The final image is named "genoring-override-<service>:<key>" (see
_OverrideImageName()) so that it never replaces the original service image and
can be shared by all the instances using the same override set. The override
content signature and the base image identifier are stored as labels of the
final image: an existing image is reused (not rebuilt) when they still match,
even if it was built by another instance. An override image is always rebuilt
when the base image has just been compiled or when the "no-cache" flag is set.

B<ArgsCount>: 0-2

=over 4

=item $service_filter: (string) (U)

If set, only the overrides of the given service are applied. Otherwise, the
overrides of all the enabled services are applied.

=item $base_image_ready: (boolean) (O)

If true, the service base image has just been built: it is used as is to apply
the overrides and the override chain is always rebuilt.

=back

B<Return>: (nothing)

=cut

sub ApplyServiceOverrides {
  my ($service_filter, $base_image_ready) = @_;
  ClearInternalCache();
  my $services = GetServices();
  my $plans = _GetServiceOverridePlans($services, $service_filter);
  my $config = GetConfig();
  my $previous = $config->{'service_overrides'} || {};
  my %updated = %$previous;
  my $changed = 0;
  my $signature_label = "$Genoring::OVERRIDE_LABEL_PREFIX.signature";
  my $base_id_label = "$Genoring::OVERRIDE_LABEL_PREFIX.base-image-id";

  foreach my $service (keys(%updated)) {
    next if defined($service_filter) && $service ne $service_filter;
    if (!exists($plans->{$service})) {
      delete($updated{$service});
      $changed = 1;
    }
  }

  foreach my $service (sort keys(%$plans)) {
    my $plan = $plans->{$service};
    my $old = $previous->{$service} || {};
    my $modules = [map { $_->{'module'} } @{$plan->{'overrides'}}];
    my $prefix = _OverrideImagePrefix($service);
    my $image = _OverrideImageName($service, $plan);
    my $signature = Digest::SHA::sha1_hex($plan->{'signature'} || '');
    my $image_id = _GetDockerImageId($image);
    my $base_id = _GetDockerImageId($plan->{'base_image'});

    # Check if an up-to-date image is already available (possibly built by
    # another instance sharing the same override set).
    my $up_to_date = 0;
    if ($image_id && !$base_image_ready && !$g_flags->{'no-cache'}) {
      my $labels = _GetDockerImageLabels($image);
      $up_to_date = (($labels->{$signature_label} || '') eq $signature)
        && (!$base_id || (($labels->{$base_id_label} || '') eq $base_id));
    }

    if (!$up_to_date) {
      my @temporary_images;
      eval {
        my $previous_image = $plan->{'base_image'};
        if ($plan->{'has_source'} && !$base_image_ready && !$base_id) {
          # Base image not available, compile it under its original name (it
          # is not altered by overrides).
          Build($plan->{'owner'}, $service, $plan->{'base_image'});
          $base_id = _GetDockerImageId($plan->{'base_image'});
        }
        foreach my $index (0 .. $#{$plan->{'overrides'}}) {
          my $output_image = $image;
          my $labels;
          if ($index < $#{$plan->{'overrides'}}) {
            $output_image = "$prefix-stage-" . ($index + 1) . ':latest';
            push(@temporary_images, $output_image);
          }
          else {
            $labels = {
              $signature_label => $signature,
              $base_id_label => $base_id,
            };
          }
          _BuildServiceOverride(
            $plan->{'overrides'}->[$index]->{'dockerfile'},
            $plan->{'overrides'}->[$index]->{'module'},
            $plan->{'base_image'},
            $previous_image,
            $output_image,
            $labels
          );
          $previous_image = $output_image;
        }
      };
      my $failure = $@;
      foreach my $temporary_image (@temporary_images) {
        next if !_GetDockerImageId($temporary_image);
        Run(
          "$Genoring::DOCKER_COMMAND image rm -f " . _ShellQuote($temporary_image),
          "Failed to remove temporary override image '$temporary_image'.",
          0,
          $g_debug || $g_flags->{'verbose'}
        );
      }
      die $failure if $failure;

      $image_id = _GetDockerImageId($image);
      if (!$image_id) {
        die "ERROR: Override image '$image' for service '$service' was not found after building.\n";
      }
    }
    else {
      print "Using existing override image '$image' for service '$service'.\n";
    }

    next if ($old->{'image'} || '') eq $image
      && ($old->{'image_id'} || '') eq $image_id
      && ($old->{'signature'} || '') eq $plan->{'signature'}
      && 'ARRAY' eq ref($old->{'modules'})
      && join("\0", @{$old->{'modules'}}) eq join("\0", @$modules);

    $updated{$service} = {
      'image' => $image,
      'image_id' => $image_id,
      'base_image' => $plan->{'base_image'},
      'owner' => $plan->{'owner'},
      'modules' => $modules,
      'signature' => $plan->{'signature'},
      'source' => $plan->{'has_source'} ? 1 : 0,
    };
    $changed = 1;
  }

  if ($changed) {
    if (%updated) {
      $config->{'service_overrides'} = \%updated;
    }
    else {
      delete($config->{'service_overrides'});
    }
    SaveConfig();
    GenerateDockerComposeFile();
  }
}


=pod

=head2 ParseNetworkFlag

B<Description>: Parses a "-network" flag value.

B<ArgsCount>: 1

=over 4

=item $value: (string) (R)

The flag value. Either "NETWORK_NAME" to add services that are flagged
"network: auto" in their module definition to the given network, or
"NETWORK_NAME:[SERVICE_LIST]" where SERVICE_LIST is a comma-separated list of
services to add to the given network. An empty SERVICE_LIST (ie.
"NETWORK_NAME:") means the network must be removed from the instance config.

=back

B<Return>: (list)

The network name followed by either the string 'auto', an array ref of service
names or undef if the network must be removed.

=cut

sub ParseNetworkFlag {
  my ($value) = @_;

  if (!defined($value) || ($value !~ m/^([^:]*)(?::(.*))?$/s)) {
    die "ERROR: ParseNetworkFlag: Invalid network specification!\n";
  }
  my ($network, $service_list) = ($1, $2);
  if ($network !~ m/^[a-zA-Z0-9][a-zA-Z0-9_.\-]*$/) {
    die "ERROR: ParseNetworkFlag: Invalid network name '$network'! It must only contain alpha-numeric characters, dots, dashes and underscores and must start with an alpha-numeric character.\n";
  }
  if ($network =~ m/^(?:default|bridge|host|none)$/) {
    die "ERROR: ParseNetworkFlag: The network name '$network' is reserved and can not be used!\n";
  }

  if (!defined($service_list)) {
    return ($network, 'auto');
  }

  my %services;
  foreach my $service (split(/,/, $service_list)) {
    $service =~ s/^\s+|\s+$//g;
    next if ('' eq $service);
    if ($service !~ m/^[a-zA-Z0-9][\w.\-]*$/) {
      die "ERROR: ParseNetworkFlag: Invalid service name '$service' for network '$network'!\n";
    }
    $services{$service} = 1;
  }
  if (!%services) {
    return ($network, undef);
  }
  return ($network, [sort keys(%services)]);
}


=pod

=head2 SetNetworks

B<Description>: Updates the Docker networks of the instance config according to
the given "-network" flag values and saves the config if needed.

B<ArgsCount>: 0-n

=over 4

=item @values: (list of strings) (O)

The "-network" flag values. See ParseNetworkFlag() for the value syntax.

=back

B<Return>: (boolean)

A true value if the network config has been changed, a false value otherwise.

=cut

sub SetNetworks {
  my (@values) = @_;

  my $config = GetConfig();
  my $old_networks = $config->{'networks'} || {};
  my %networks = %$old_networks;
  my $known_services;
  foreach my $value (@values) {
    my ($network, $services) = ParseNetworkFlag($value);
    if (!defined($services)) {
      if (exists($networks{$network})) {
        delete($networks{$network});
        print "Network '$network' removed from instance config.\n";
      }
      else {
        warn "WARNING: Network '$network' is not set in instance config. Nothing to remove.\n";
      }
    }
    elsif (ref($services)) {
      if (!$known_services) {
        $known_services = {};
        foreach my $module (@{GetModules()}) {
          $known_services->{$_} = 1 foreach (@{GetModuleServices($module, 'all')});
        }
      }
      foreach my $service (@$services) {
        if (!$known_services->{$service}) {
          warn "WARNING: Network '$network': unknown service '$service'. It will be ignored as long as no enabled module provides it.\n";
        }
      }
      $networks{$network} = [@$services];
    }
    else {
      $networks{$network} = $services;
    }
  }

  # Check for changes.
  my $serialize = sub {
    my ($networks) = @_;
    return join(
      ';',
      map {
        "$_=" . (ref($networks->{$_}) ? join(',', @{$networks->{$_}}) : $networks->{$_})
      } sort keys(%$networks)
    );
  };
  if ($serialize->($old_networks) eq $serialize->(\%networks)) {
    return 0;
  }

  if (%networks) {
    $config->{'networks'} = \%networks;
  }
  else {
    delete($config->{'networks'});
  }
  SaveConfig();
  return 1;
}


=pod

=head2 GetServiceNetworkMode

B<Description>: Returns the network mode of a service as defined in its module
definition file ("network" parameter of the service). Alternative services
that are not explicitly defined in the module definition file inherit the
network mode of the service they substitute.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module name.

=item $service: (string) (R)

The service name.

=back

B<Return>: (string)

The network mode: 'default' (only use the instance default network) or 'auto'
(automatically added to the networks of the instance that do not specify a
service list).

=cut

sub GetServiceNetworkMode {
  my ($module, $service) = @_;

  if (!defined($module) || !defined($service)) {
    die "ERROR: GetServiceNetworkMode: Missing module or service name!";
  }

  my $module_info = GetModuleInfo($module) || {};
  my $services_info = $module_info->{'services'} || {};
  my $mode;
  if (exists($services_info->{$service})) {
    if ('HASH' eq ref($services_info->{$service})) {
      $mode = $services_info->{$service}->{'network'};
    }
  }
  else {
    # Alternative services inherit the mode of the service they substitute.
    ALTERNATIVE:
    foreach my $alternative (values(%{$module_info->{'alternatives'} || {}})) {
      next if (('HASH' ne ref($alternative))
        || ('HASH' ne ref($alternative->{'substitute'})));
      foreach my $original (keys(%{$alternative->{'substitute'}})) {
        if (($alternative->{'substitute'}->{$original} eq $service)
          && ('HASH' eq ref($services_info->{$original}))
        ) {
          $mode = $services_info->{$original}->{'network'};
          last ALTERNATIVE;
        }
      }
    }
  }

  if (!defined($mode) || ('' eq $mode)) {
    $mode = 'default';
  }
  elsif ($mode !~ m/^(?:default|auto)$/) {
    warn "WARNING: Unsupported network mode '$mode' for service '$service' of module '$module'. Using 'default' instead.\n";
    $mode = 'default';
  }
  return $mode;
}


=pod

=head2 GetServiceNetworks

B<Description>: Returns the additional Docker networks each service should
join according to the given network config.

B<ArgsCount>: 1-2

=over 4

=item $services: (hash ref) (R)

The available services. Keys are service names and values are the module names
they belong to.

=item $networks: (hash ref) (O)

The network config (see "networks" in config.yml). Keys are network names and
values are either 'auto' or an array of service names.

=back

B<Return>: (hash ref)

Keys are service names and values are sorted arrays of network names. Services
without additional networks are not included.

=cut

sub GetServiceNetworks {
  my ($services, $networks) = @_;

  my %service_networks;
  foreach my $network (sort keys(%{$networks || {}})) {
    my @members;
    if ('ARRAY' eq ref($networks->{$network})) {
      @members = grep { exists($services->{$_}) } @{$networks->{$network}};
    }
    else {
      @members = grep
        { 'auto' eq GetServiceNetworkMode($services->{$_}, $_) }
        sort keys(%$services);
    }
    if (!@members) {
      warn "WARNING: No enabled service to add to network '$network'.\n";
    }
    push(@{$service_networks{$_}}, $network) foreach (@members);
  }
  return \%service_networks;
}


=pod

=head2 _AddServiceNetworks

B<Description>: Adds the given networks to a Docker Compose service definition.
If the service definition does not specify networks, the "default" network is
kept as Docker Compose would not add it implicitly anymore.

B<ArgsCount>: 2

=over 4

=item $definition: (hash ref) (R)

The service definition to update.

=item $networks: (array ref) (R)

The network names to add.

=back

B<Return>: (nothing)

=cut

sub _AddServiceNetworks {
  my ($definition, $networks) = @_;

  my $current = $definition->{'networks'};
  if ('HASH' eq ref($current)) {
    foreach my $network (@$networks) {
      $current->{$network} ||= {};
    }
  }
  else {
    my @service_networks = ('ARRAY' eq ref($current)) ? @$current : ('default');
    my %seen = map { $_ => 1 } @service_networks;
    push(@service_networks, grep { !$seen{$_}++ } @$networks);
    $definition->{'networks'} = [@service_networks];
  }
}


=pod

=head2 EnsureNetworks

B<Description>: Creates the external Docker networks declared in the Docker
Compose file (or the given networks) if they do not exist yet.

B<ArgsCount>: 0-n

=over 4

=item @networks: (list of strings) (O)

The network names. If not provided, the external networks declared in the
Docker Compose file are used.

=back

B<Return>: (nothing)

=cut

sub EnsureNetworks {
  my (@networks) = @_;

  if (!@networks) {
    @networks = @{_GetComposeExternalNetworks()};
  }

  foreach my $network (@networks) {
    qx($g_exec_prefix$Genoring::DOCKER_COMMAND network inspect $network 2>$Genoring::NULL);
    if ($?) {
      print "Creating Docker network '$network'...\n";
      Run(
        "$Genoring::DOCKER_COMMAND network create $network",
        "Failed to create Docker network '$network'!",
        1,
        $g_debug || $g_flags->{'verbose'}
      );
    }
  }
}


=pod

=head2 _GetComposeExternalNetworks

B<Description>: Returns the external Docker networks declared in the Docker
Compose file.

B<ArgsCount>: 0

B<Return>: (array ref)

The sorted list of Docker network names.

=cut

sub _GetComposeExternalNetworks {
  my @networks;
  if (-f $Genoring::DOCKER_COMPOSE_FILE) {
    my $yaml = ReadYaml($Genoring::DOCKER_COMPOSE_FILE);
    my $compose_networks = $yaml->[0]->{'networks'} || {};
    foreach my $network (sort keys(%$compose_networks)) {
      next if (('HASH' ne ref($compose_networks->{$network}))
        || !$compose_networks->{$network}->{'external'});
      push(@networks, $compose_networks->{$network}->{'name'} || $network);
    }
  }
  return \@networks;
}


=pod

=head2 SetExposedPorts

B<Description>: Enables or disables the exposition of service ports on the host
(instance config "no_exposed_ports") and saves the config if needed. An instance
without exposed ports can only be reached through the proxy of another GenoRing
instance (see AttachInstance()).

B<ArgsCount>: 1

=over 4

=item $expose: (boolean) (R)

If true, service ports are exposed (default behavior), otherwise they are not.

=back

B<Return>: (boolean)

A true value if the config has been changed, a false value otherwise.

=cut

sub SetExposedPorts {
  my ($expose) = @_;

  my $config = GetConfig();
  my $no_exposed_ports = $expose ? '' : 1;
  if (($config->{'no_exposed_ports'} ? 1 : '') eq $no_exposed_ports) {
    return 0;
  }
  if ($no_exposed_ports) {
    $config->{'no_exposed_ports'} = 1;
    print "Service ports will not be exposed on the host anymore.\n";
  }
  else {
    delete($config->{'no_exposed_ports'});
    print "Service ports will be exposed on the host.\n";
  }
  SaveConfig();
  return 1;
}


=pod

=head2 GetReverseProxyAddresses

B<Description>: Returns the addresses of the reverse proxies Drupal must trust.
The "DRUPAL_REVERSE_PROXY_ADDRESSES" environment variable of the genoring module
is used if set. Otherwise, for instances without exposed ports, the subnets of
the additional (external) Docker networks of the instance are used.

B<ArgsCount>: 0

B<Return>: (string)

A comma-separated list of IP addresses or subnets (CIDR notation). An empty
string means Drupal is not behind a reverse proxy.

=cut

sub GetReverseProxyAddresses {
  my $addresses;
  if (-r 'env/genoring_genoring.env') {
    $addresses = GetEnvVariable('env/genoring_genoring.env', 'DRUPAL_REVERSE_PROXY_ADDRESSES');
  }
  if (defined($addresses)) {
    $addresses =~ s/^\s*["']?|["']?\s*$//g;
  }
  if (defined($addresses) && ('' ne $addresses)) {
    if ($addresses !~ m/^[0-9a-fA-F:.\/]+(?:\s*,\s*[0-9a-fA-F:.\/]+)*$/) {
      warn "WARNING: Invalid DRUPAL_REVERSE_PROXY_ADDRESSES value '$addresses'. Ignored.\n";
      return '';
    }
    $addresses =~ s/\s+//g;
    return $addresses;
  }

  my $config = GetConfig();
  if (!$config->{'no_exposed_ports'}) {
    return '';
  }
  my @subnets;
  foreach my $network (@{_GetComposeExternalNetworks()}) {
    my $output = qx($g_exec_prefix$Genoring::DOCKER_COMMAND network inspect --format "{{range .IPAM.Config}}{{.Subnet}} {{end}}" $network 2>$Genoring::NULL);
    if ($?) {
      warn "WARNING: Failed to get the subnet of Docker network '$network'.\n";
      next;
    }
    push(@subnets, grep { m/^[0-9a-fA-F:.\/]+$/ } split(/\s+/, $output));
  }
  return join(',', @subnets);
}


=pod

=head2 _NormalizeBasePath

B<Description>: Validates and normalizes a site base path.

B<ArgsCount>: 0-1

=over 4

=item $base_path: (string) (O)

The base path (ie. "/itc", "itc/" or "/a/b/"). Surrounding quotes are removed.

=back

B<Return>: (string)

The normalized base path, with a leading slash and without trailing slash (ie.
"/itc"), or an empty string for the root path. Dies if the path is invalid.

=cut

sub _NormalizeBasePath {
  my ($base_path) = @_;

  $base_path //= '';
  $base_path =~ s/^\s*["']?|["']?\s*$//g;
  $base_path =~ s~^/+|/+$~~g;
  if ('' eq $base_path) {
    return '';
  }
  if ($base_path !~ m~^[A-Za-z0-9][A-Za-z0-9._\-]*(?:/[A-Za-z0-9][A-Za-z0-9._\-]*)*$~) {
    die "ERROR: Invalid base path '$base_path'! It must only contain path segments made of alpha-numeric characters, dots, dashes and underscores and starting with an alpha-numeric character (ie. '/itc').\n";
  }
  return "/$base_path";
}


=pod

=head2 GetBasePath

B<Description>: Returns the site base path of an instance (GENORING_BASE_PATH
environment variable of the genoring module).

B<ArgsCount>: 0-1

=over 4

=item $instance_dir: (string) (O)

The instance directory. Default: current instance.

=back

B<Return>: (string)

The normalized base path (ie. "/itc") or an empty string. An invalid value is
reported and ignored.

=cut

sub GetBasePath {
  my ($instance_dir) = @_;

  my $env_file = File::Spec->catfile($instance_dir // '', 'env', 'genoring_genoring.env');
  if (!defined($instance_dir)) {
    $env_file = File::Spec->catfile('env', 'genoring_genoring.env');
  }
  if (!-r $env_file) {
    return '';
  }
  my $base_path = eval {
    _NormalizeBasePath(GetEnvVariable($env_file, 'GENORING_BASE_PATH'));
  };
  if ($@) {
    warn "WARNING: $env_file: $@";
    return '';
  }
  return $base_path;
}


=pod

=head2 SetBasePath

B<Description>: Sets the site base path of current instance (GENORING_BASE_PATH
environment variable of the genoring module).

B<ArgsCount>: 1

=over 4

=item $base_path: (string) (R)

The base path (ie. "/itc"). An empty value serves the site at the root of its
host.

=back

B<Return>: (boolean)

A true value if the base path has been changed, a false value otherwise. Dies if
the base path is invalid or if the instance environment is not set up yet.

=cut

sub SetBasePath {
  my ($base_path) = @_;

  $base_path = _NormalizeBasePath($base_path);
  my $env_file = File::Spec->catfile('env', 'genoring_genoring.env');
  if (!-r $env_file) {
    die "ERROR: SetBasePath: GenoRing environment is not set up yet!\n";
  }
  if (GetBasePath() eq $base_path) {
    return 0;
  }
  SetEnvVariable($env_file, 'GENORING_BASE_PATH', $base_path);
  if ($base_path) {
    print "The site will be served under '$base_path/'.\n";
  }
  else {
    print "The site will be served at the root of its host.\n";
  }
  return 1;
}


=pod

=head2 _WriteVolumeFile

B<Description>: Writes the given content to a file of the GenoRing "volumes"
directory (exposed or not).

B<ArgsCount>: 2

=over 4

=item $subpath: (string) (R)

The file sub-path relative to the GenoRing "volumes" directory.

=item $content: (string) (R)

The file content.

=back

B<Return>: (nothing)

=cut

sub _WriteVolumeFile {
  my ($subpath, $content) = @_;

  my ($tmp_fh, $tmp_file) = tempfile('genoring-XXXXXX', 'TMPDIR' => 1, 'UNLINK' => 1);
  binmode($tmp_fh, ':utf8');
  print {$tmp_fh} $content;
  close($tmp_fh);
  chmod(0644, $tmp_file);
  CopyFiles($tmp_file, $subpath, '', $Genoring::VOLUMES_DIR, 1);
  unlink($tmp_file);
}


=pod

=head2 GetProxyServer

B<Description>: Returns the HTTP server used by the proxy service of a GenoRing
instance: "httpd" (Apache HTTPd) when the "httpd" alternative of the "genoring"
module is enabled, "nginx" otherwise. It is also the name of the proxy
configuration sub-directory in the "volumes/proxy" directory and in the
"res" directories of the modules.

B<ArgsCount>: 0-1

=over 4

=item $instance_dir: (string) (O)

The instance directory. Default: current instance.

=back

B<Return>: (string)

"nginx" or "httpd".

=cut

sub GetProxyServer {
  my ($instance_dir) = @_;

  my $module_config;
  if (defined($instance_dir)) {
    my $config_file = File::Spec->catfile($instance_dir, $Genoring::CONFIG_FILE);
    my $yaml = (-r $config_file) ? eval { ReadYaml($config_file) } : undef;
    if ($yaml && ('HASH' eq ref($yaml->[0])) && ('HASH' eq ref($yaml->[0]->{'modules'}))) {
      $module_config = $yaml->[0]->{'modules'}->{'genoring'};
    }
  }
  else {
    $module_config = GetModuleConf('genoring');
  }
  if (('HASH' eq ref($module_config))
    && ('httpd' eq ($module_config->{'alternative'} // ''))
  ) {
    return 'httpd';
  }
  return 'nginx';
}


=pod

=head2 GetProxyService

B<Description>: Returns the name of the proxy service of a GenoRing instance:
"genoring-proxy" or its Apache HTTPd alternative "genoring-proxy-httpd" (see
GetProxyServer()).

B<ArgsCount>: 0-1

=over 4

=item $instance_dir: (string) (O)

The instance directory. Default: current instance.

=back

B<Return>: (string)

The proxy service name.

=cut

sub GetProxyService {
  my ($instance_dir) = @_;
  return ('httpd' eq GetProxyServer($instance_dir)) ? 'genoring-proxy-httpd' : 'genoring-proxy';
}


=pod

=head2 _UpdateBasePathConfig

B<Description>: Generates (or removes) the proxy configuration that serves
current instance under its base path (see GetBasePath()).

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub _UpdateBasePathConfig {
  my $base_path = GetBasePath();
  my $server = GetProxyServer();
  if (!$base_path) {
    # Remove the configurations of both proxy servers.
    RemoveVolumeFiles([
      'proxy/nginx/genoring/base-path.conf',
      'proxy/httpd/genoring/base-path.conf',
    ]);
    return;
  }
  _WriteVolumeFile(
    "proxy/$server/genoring/base-path.conf",
    _ReadTemplate(
      File::Spec->catfile($Genoring::MODULES_DIR, 'genoring', 'res', $server, 'base-path.template'),
      {'BASE_PATH' => $base_path}
    )
  );
  # Apache HTTPd main config does not need specific settings.
  return if ('nginx' ne $server);
  # Check the main proxy config supports base paths.
  my $main_config = File::Spec->catfile($Genoring::VOLUMES_DIR, 'proxy', 'nginx', 'genoring-fpm.conf');
  if (open(my $fh, '<:utf8', $main_config)) {
    my $content = do { local $/; <$fh> };
    close($fh);
    if ($content !~ m/\$genoring_base_path/) {
      warn "WARNING: '$main_config' does not support base paths: Drupal will not generate correct URLs under '$base_path/'. Update it from '$Genoring::MODULES_DIR/genoring/res/nginx/genoring-fpm.conf'.\n";
    }
  }
}


=pod

=head2 GetInstanceProxyConfig

B<Description>: Returns the configuration used by the proxy of current (master)
instance to serve a managed instance. The configuration is generated for the
HTTP server of current instance proxy (NGINX or Apache HTTPd, see
GetProxyServer()).

B<ArgsCount>: 2-5

=over 4

=item $project: (string) (R)

The managed instance project name (COMPOSE_PROJECT_NAME).

=item $host: (string) (R)

The managed instance public host name.

=item $ssl: (boolean) (U)

If true, HTTPS is also configured (requires the "ssl" module and a certificate
for the host). Not used for managed instances served under a base path as they
use current site virtual host (and its HTTPS settings).

=item $base_path: (string) (U)

The managed instance base path (ie. "/itc"). If set, the managed instance is
served under that path of current site virtual host, otherwise it is served
with its own virtual host.

=item $proxy: (string) (O)

The managed instance proxy container name (see _GetInstanceProxyContainer()).
Default: "<PROJECT>-proxy".

=back

B<Return>: (string)

The proxy configuration.

=cut

sub GetInstanceProxyConfig {
  my ($project, $host, $ssl, $base_path, $proxy) = @_;

  my $server = GetProxyServer();
  my %values = (
    'INSTANCE_PROJECT' => $project,
    'INSTANCE_HOST' => $host,
    'INSTANCE_PROXY' => $proxy || "$project-proxy",
    'INSTANCE_PORT' => 80,
    'INSTANCE_BASE_PATH' => $base_path // '',
  );
  if ($base_path) {
    return _ReadTemplate(
      File::Spec->catfile($Genoring::MODULES_DIR, 'genoring', 'res', $server, 'instance-path.template'),
      \%values
    );
  }

  # Proxy port (NGINX_PORT or HTTPD_PORT).
  my $port_variable = uc($server) . '_PORT';
  my $server_port;
  if (-r "env/genoring_$server.env") {
    $server_port = GetEnvVariable("env/genoring_$server.env", $port_variable);
  }
  $values{$port_variable} = ($server_port && ($server_port =~ m/^\d+$/)) ? $server_port : 80;
  $values{'INSTANCE_SSL'} = '';
  if ($ssl) {
    my $ssl_port;
    if (-r 'env/ssl_ssl.env') {
      $ssl_port = GetEnvVariable('env/ssl_ssl.env', 'SSL_PORT');
    }
    $values{'SSL_PORT'} = ($ssl_port && ($ssl_port =~ m/^\d+$/)) ? $ssl_port : 443;
    $values{'INSTANCE_SSL'} = _ReadTemplate(
      File::Spec->catfile($Genoring::MODULES_DIR, 'ssl', 'res', $server, 'instance-ssl.template'),
      \%values
    );
  }
  return _ReadTemplate(
    File::Spec->catfile($Genoring::MODULES_DIR, 'genoring', 'res', $server, 'instance.template'),
    \%values
  );
}


=pod

=head2 _ReadTemplate

B<Description>: Reads a template file and replaces the given "${NAME}"
placeholders. Other placeholders are left unchanged.

B<ArgsCount>: 2

=over 4

=item $template: (string) (R)

The template file path.

=item $values: (hash ref) (R)

The placeholder values keyed by placeholder names.

=back

B<Return>: (string)

The processed template content.

=cut

sub _ReadTemplate {
  my ($template, $values) = @_;

  open(my $fh, '<:utf8', $template)
    or die "ERROR: _ReadTemplate: Failed to read template '$template'!\n$!\n";
  my $content = do { local $/; <$fh> };
  close($fh);
  $content =~ s/\$\{(\w+)\}/exists($values->{$1}) ? $values->{$1} : "\${$1}"/ge;
  return $content;
}


=pod

=head2 _GetInstanceProxyConfigPath

B<Description>: Returns the volume sub-path of the proxy configuration file of a
managed instance. Managed instances with their own virtual host are configured
in the "includes" directory (HTTP/server level) while managed instances served
under a base path are configured in the "genoring" directory (included in
current site virtual host).

B<ArgsCount>: 1-3

=over 4

=item $project: (string) (R)

The managed instance project name.

=item $base_path: (string) (U)

The managed instance base path.

=item $server: (string) (O)

The proxy HTTP server ("nginx" or "httpd"). Default: current instance proxy
server (see GetProxyServer()).

=back

B<Return>: (string)

The sub-path relative to the GenoRing "volumes" directory.

=cut

sub _GetInstanceProxyConfigPath {
  my ($project, $base_path, $server) = @_;
  $server ||= GetProxyServer();
  if ($base_path) {
    return "proxy/$server/genoring/instance-$project.conf";
  }
  return "proxy/$server/includes/instance-$project.conf";
}


=pod

=head2 _GetInstanceProxyContainer

B<Description>: Returns the proxy container name of a managed instance. It
depends on the proxy service used by the managed instance (see
GetProxyService()).

B<ArgsCount>: 1-2

=over 4

=item $project: (string) (R)

The managed instance project name.

=item $instance_dir: (string) (O)

The managed instance directory. If not set, the default proxy service is
assumed.

=back

B<Return>: (string)

The managed instance proxy container name.

=cut

sub _GetInstanceProxyContainer {
  my ($project, $instance_dir) = @_;
  my $service = $instance_dir ? GetProxyService($instance_dir) : 'genoring-proxy';
  $service =~ s/^genoring/$project/;
  return $service;
}


=pod

=head2 _ReloadProxy

B<Description>: Checks the configuration of the running proxy (NGINX or Apache
HTTPd, see GetProxyServer()) and reloads it.

B<ArgsCount>: 1

=over 4

=item $container: (string) (R)

The proxy container name.

=back

B<Return>: (list)

A true value on success and the proxy server output.

=cut

sub _ReloadProxy {
  my ($container) = @_;

  my ($check_command, $reload_command) = ('httpd' eq GetProxyServer())
    ? ('httpd -t', 'httpd -k graceful')
    : ('nginx -t', 'nginx -s reload');
  my $output = qx($g_exec_prefix$Genoring::DOCKER_COMMAND exec $container $check_command 2>&1);
  if ($?) {
    return (0, $output);
  }
  $output = qx($g_exec_prefix$Genoring::DOCKER_COMMAND exec $container $reload_command 2>&1);
  return (!$?, $output);
}


=pod

=head2 _UpdateInstanceProxy

B<Description>: Generates the proxy configuration of a managed instance and
reloads the proxy if it is running. If the new configuration is invalid, it is
removed and the proxy keeps working without it.

B<ArgsCount>: 2-4

=over 4

=item $project: (string) (R)

The managed instance project name.

=item $host: (string) (R)

The managed instance public host name.

=item $base_path: (string) (U)

The managed instance base path.

=item $instance_dir: (string) (O)

The managed instance directory, used to get its proxy container name (see
_GetInstanceProxyContainer()).

=back

B<Return>: (nothing)

=cut

sub _UpdateInstanceProxy {
  my ($project, $host, $base_path, $instance_dir) = @_;

  my $proxy = GetContainerName(GetProxyService());
  my (undef, $state) = IsContainerRunning($proxy);
  my $running = ($state && ($state =~ m/running/));

  # Check if HTTPS can be configured (instances served under a base path use
  # current site HTTPS settings).
  my $ssl = 0;
  if (!$base_path && (grep { 'ssl' eq $_ } @{GetModules(1)})) {
    if ($running) {
      my $script = File::Spec->catfile($Genoring::MODULES_DIR, 'ssl', 'res', 'instance-certificate.sh');
      my $output = qx($g_exec_prefix$Genoring::DOCKER_COMMAND exec -i -u 0 -e INSTANCE_HOST=$host $proxy sh -s < "$script" 2>&1);
      if ($?) {
        warn "WARNING: Failed to get a certificate for '$host'. HTTPS will not be available for instance '$project'.\n$output\n";
      }
      else {
        $ssl = 1;
      }
    }
    else {
      warn "WARNING: GenoRing is not running: HTTPS could not be configured for instance '$project'. Run the 'attach' command again once GenoRing is running to enable it.\n";
    }
  }

  # Remove a previous configuration of the other kind (virtual host or path).
  RemoveVolumeFiles(_GetInstanceProxyConfigPath($project, $base_path ? '' : '/'));

  # Write configuration.
  my $config_path = _GetInstanceProxyConfigPath($project, $base_path);
  _WriteVolumeFile(
    $config_path,
    GetInstanceProxyConfig(
      $project,
      $host,
      $ssl,
      $base_path,
      _GetInstanceProxyContainer($project, $instance_dir)
    )
  );

  if ($running) {
    my ($ok, $output) = _ReloadProxy($proxy);
    if (!$ok) {
      # Remove invalid configuration to keep the proxy working.
      RemoveVolumeFiles($config_path);
      _ReloadProxy($proxy);
      die "ERROR: Invalid proxy configuration for instance '$project'. It has been removed.\n$output\n";
    }
  }
  else {
    print "NOTE: GenoRing is not running. The proxy configuration of instance '$project' will be used at next start.\n";
  }
}


=pod

=head2 _SyncManagedInstancesProxy

B<Description>: Generates the proxy configuration of the managed instances that
have been configured for another proxy HTTP server (ie. after switching current
instance proxy to its Apache HTTPd alternative). As current instance proxy is
not running, HTTPS is not configured on managed instances with their own
virtual host: the "attach" command must be run again once GenoRing is started.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub _SyncManagedInstancesProxy {
  my $config = GetConfig();
  my $instances = $config->{'managed_instances'} || {};
  my $server = GetProxyServer();
  my $changed = 0;
  foreach my $project (sort keys(%$instances)) {
    my $instance = $instances->{$project};
    # Managed instances attached before Apache HTTPd support use NGINX.
    next if ($server eq ($instance->{'proxy_server'} || 'nginx'));
    my $base_path = $instance->{'base_path'};
    _WriteVolumeFile(
      _GetInstanceProxyConfigPath($project, $base_path, $server),
      GetInstanceProxyConfig(
        $project,
        $instance->{'host'},
        0,
        $base_path,
        _GetInstanceProxyContainer($project, $instance->{'path'})
      )
    );
    if (!$base_path && (grep { 'ssl' eq $_ } @{GetModules(1)})) {
      print "NOTE: Run the 'attach' command again for instance '$project' once GenoRing is started to enable HTTPS on it.\n";
    }
    $instance->{'proxy_server'} = $server;
    $changed = 1;
  }
  if ($changed) {
    SaveConfig();
  }
}


=pod

=head2 _CheckInstanceDirectory

B<Description>: Checks the given directory is an initialized GenoRing instance
directory (ie. it contains a "volumes" sub-directory and a "config.yml" file)
and returns its absolute path and its config.

B<ArgsCount>: 1

=over 4

=item $path: (string) (R)

The instance directory path (absolute or relative to current directory).

=back

B<Return>: (list)

The absolute instance directory path and the instance config (hash ref). Dies
if the directory is not a valid instance directory.

=cut

sub _CheckInstanceDirectory {
  my ($path) = @_;

  if (!defined($path) || ('' eq $path)) {
    die "ERROR: Missing instance directory!\n";
  }
  my $abs_path = abs_path(File::Spec->rel2abs($path));
  if (!$abs_path || !-d $abs_path) {
    die "ERROR: Instance directory '$path' not found!\n";
  }
  if (!-d File::Spec->catdir($abs_path, 'volumes')
    || !-f File::Spec->catfile($abs_path, $Genoring::CONFIG_FILE)
  ) {
    die "ERROR: '$abs_path' is not an initialized GenoRing instance directory (missing 'volumes' directory or '$Genoring::CONFIG_FILE' file)! Start the instance at least once first.\n";
  }
  my $yaml = ReadYaml(File::Spec->catfile($abs_path, $Genoring::CONFIG_FILE));
  my $instance_config = ('HASH' eq ref($yaml->[0])) ? $yaml->[0] : {};
  return ($abs_path, $instance_config);
}


=pod

=head2 AttachInstance

B<Description>: Serves another GenoRing instance (managed instance) through the
proxy of current (master) instance. The managed instance project name, host
name (GENORING_HOST) and base path (GENORING_BASE_PATH) are read from its
directory:
- without base path, the managed instance is served with its own virtual host
  (its host must differ from current instance host);
- with a base path, the managed instance is served under that path of current
  instance virtual host (its host must be current instance host). WARNING: the
  managed instance then shares the web origin of current site, which may
  introduce security issues on current site.
The managed instance should not expose its ports ("-no-exposed-ports" flag)
and its proxy must share a Docker network with current instance proxy
("-network" flag). Calling it again on an already managed instance updates its
configuration.

B<ArgsCount>: 1

=over 4

=item $path: (string) (R)

The managed instance directory. It must be an initialized GenoRing instance
directory. It is also used to manage the instance from current instance (see
RunManagedInstances()).

=back

B<Return>: (nothing)

=cut

sub AttachInstance {
  my ($path) = @_;

  my ($instance_dir, $instance_config) = eval { _CheckInstanceDirectory($path) };
  if ($@) {
    (my $message = $@) =~ s/^ERROR: //;
    die "ERROR: AttachInstance: $message";
  }
  my $current_dir = abs_path(getcwd());
  if ($current_dir && ($instance_dir eq $current_dir)) {
    die "ERROR: AttachInstance: An instance can not manage itself!\n";
  }
  my $project = $instance_config->{'project'};
  if (!$project) {
    die "ERROR: AttachInstance: The instance in '$instance_dir' does not specify its project name in its config!\n";
  }
  if ($project !~ m/^[a-z0-9][a-z0-9_\-]*$/) {
    die "ERROR: AttachInstance: Invalid project name '$project' in the config of the instance in '$instance_dir'!\n";
  }
  if ($project eq $ENV{'COMPOSE_PROJECT_NAME'}) {
    die "ERROR: AttachInstance: The instance in '$instance_dir' has the same project name as current instance ('$project')!\n";
  }

  # Get managed instance host and base path.
  my $instance_env = File::Spec->catfile($instance_dir, 'env', 'genoring_genoring.env');
  if (!-r $instance_env) {
    die "ERROR: AttachInstance: Missing environment file '$instance_env'!\n";
  }
  my $host = GetEnvVariable($instance_env, 'GENORING_HOST') // '';
  $host =~ s/^\s*["']?|["']?\s*$//g;
  if (!$host
    || ($host !~ m/^[a-zA-Z0-9](?:[a-zA-Z0-9\-]*[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9\-]*[a-zA-Z0-9])?)*$/)
  ) {
    die "ERROR: AttachInstance: Invalid or missing GENORING_HOST in '$instance_env'!\n";
  }
  my $base_path = eval {
    _NormalizeBasePath(GetEnvVariable($instance_env, 'GENORING_BASE_PATH'));
  };
  if ($@) {
    (my $message = $@) =~ s/^ERROR: //;
    die "ERROR: AttachInstance: $instance_env: $message";
  }

  my $config = GetConfig();
  if ($config->{'no_exposed_ports'}) {
    die "ERROR: AttachInstance: Current instance does not expose its ports and can not serve other instances!\n";
  }
  my $current_host = lc($ENV{'GENORING_HOST'} || '');
  my $instances = $config->{'managed_instances'} || {};
  if ($base_path) {
    if (lc($host) ne $current_host) {
      die "ERROR: AttachInstance: Instance '$project' is served under the base path '$base_path' but its host '$host' is not current instance host '$current_host'! Set its GENORING_HOST to '$current_host' or remove its base path.\n";
    }
    if (GetBasePath()) {
      die "ERROR: AttachInstance: Current instance is itself served under a base path and can not serve other instances under a base path!\n";
    }
    # Check reserved paths of current site.
    my ($first_segment) = ($base_path =~ m~^/([^/]+)~);
    if (grep { lc($first_segment) eq $_ } @Genoring::RESERVED_BASE_PATHS) {
      die "ERROR: AttachInstance: The base path '$base_path' conflicts with a path used by current site ('/$first_segment')!\n";
    }
  }
  elsif (lc($host) eq $current_host) {
    die "ERROR: AttachInstance: The host '$host' of instance '$project' is already used by current instance! Use another host name or set a base path on instance '$project' (see '-path' flag).\n";
  }
  foreach my $other (keys(%$instances)) {
    next if ($other eq $project);
    my $other_path = $instances->{$other}->{'base_path'} || '';
    if (!$base_path && !$other_path
      && (lc($instances->{$other}->{'host'} || '') eq lc($host))
    ) {
      die "ERROR: AttachInstance: The host '$host' is already used by managed instance '$other'!\n";
    }
    if ($base_path && $other_path
      && (($base_path eq $other_path)
        || (0 == index("$base_path/", "$other_path/"))
        || (0 == index("$other_path/", "$base_path/")))
    ) {
      die "ERROR: AttachInstance: The base path '$base_path' overlaps the base path '$other_path' of managed instance '$other'!\n";
    }
    if (($instances->{$other}->{'path'} || '') eq $instance_dir) {
      die "ERROR: AttachInstance: The directory '$instance_dir' is already used by managed instance '$other'!\n";
    }
  }

  # Check the managed instance settings.
  if (!$instance_config->{'no_exposed_ports'}) {
    warn "WARNING: Instance '$project' exposes its ports. Start it with the '-no-exposed-ports' flag to avoid port conflicts.\n";
  }
  my %networks = map { $_ => 1 } keys(%{$config->{'networks'} || {}});
  my @shared = grep { $networks{$_} } keys(%{$instance_config->{'networks'} || {}});
  if (!@shared) {
    warn "WARNING: Instance '$project' does not share any Docker network with current instance. Use the same '-network' flag on both instances.\n";
  }
  my (undef, $instance_state) = IsContainerRunning(_GetInstanceProxyContainer($project, $instance_dir));
  if (!$instance_state || ($instance_state !~ m/running/)) {
    warn "WARNING: The proxy of instance '$project' is not running. It will be reachable once started.\n";
  }
  if ($base_path) {
    warn "SECURITY WARNING: Instance '$project' is served under '$base_path/' of current site and shares its web origin: an administrator, a module or a security issue of instance '$project' may affect current site and its users (see README.md).\n";
  }

  _UpdateInstanceProxy($project, $host, $base_path, $instance_dir);
  $config->{'managed_instances'} ||= {};
  $config->{'managed_instances'}->{$project} = {
    'host' => $host,
    'path' => $instance_dir,
    'proxy_server' => GetProxyServer(),
  };
  if ($base_path) {
    $config->{'managed_instances'}->{$project}->{'base_path'} = $base_path;
  }
  SaveConfig();
  print "Instance '$project' ($instance_dir) is served on '$host$base_path/'.\n";
}


=pod

=head2 DetachInstance

B<Description>: Stops serving a managed instance through the proxy of current
instance.

B<ArgsCount>: 1

=over 4

=item $project: (string) (R)

The managed instance project name.

=back

B<Return>: (nothing)

=cut

sub DetachInstance {
  my ($project) = @_;

  my $config = GetConfig();
  if (!$project || !exists($config->{'managed_instances'}->{$project})) {
    die "ERROR: DetachInstance: '" . ($project // '') . "' is not a managed instance!\n";
  }
  # Remove both kinds of configuration (virtual host and base path) of both
  # proxy servers.
  RemoveVolumeFiles([
    map {
      (_GetInstanceProxyConfigPath($project, '', $_), _GetInstanceProxyConfigPath($project, '/', $_))
    } ('nginx', 'httpd')
  ]);
  delete($config->{'managed_instances'}->{$project});
  if (!%{$config->{'managed_instances'}}) {
    delete($config->{'managed_instances'});
  }
  SaveConfig();

  my $proxy = GetContainerName(GetProxyService());
  my (undef, $state) = IsContainerRunning($proxy);
  if ($state && ($state =~ m/running/)) {
    my ($ok, $output) = _ReloadProxy($proxy);
    if (!$ok) {
      warn "WARNING: Failed to reload proxy configuration.\n$output\n";
    }
  }
  print "Instance '$project' is not served by current instance anymore.\n";
}


=pod

=head2 RefreshManagedInstances

B<Description>: Regenerates the proxy configuration of all managed instances
(ie. after enabling or disabling the "ssl" module).

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub RefreshManagedInstances {
  my $instances = GetConfig()->{'managed_instances'} || {};
  return if (!%$instances);
  my $server = GetProxyServer();
  foreach my $project (sort keys(%$instances)) {
    eval {
      _UpdateInstanceProxy(
        $project,
        $instances->{$project}->{'host'},
        $instances->{$project}->{'base_path'},
        $instances->{$project}->{'path'}
      );
      $instances->{$project}->{'proxy_server'} = $server;
    };
    if ($@) {
      warn $@;
    }
  }
  SaveConfig();
}


=pod

=head2 ListManagedInstances

B<Description>: Displays the instances managed by current instance.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub ListManagedInstances {
  my $instances = GetConfig()->{'managed_instances'} || {};
  if (!%$instances) {
    print "No managed instance.\n";
    return;
  }
  my $port = $ENV{'GENORING_PORT'} && ($ENV{'GENORING_PORT'} ne '80') ? ':' . $ENV{'GENORING_PORT'} : '';
  print "Managed instances:\n";
  foreach my $project (sort keys(%$instances)) {
    my (undef, $state) = IsContainerRunning(
      _GetInstanceProxyContainer($project, $instances->{$project}->{'path'})
    );
    printf(
      "  - %s: http://%s%s%s/ (%s) in %s\n",
      $project,
      $instances->{$project}->{'host'},
      $port,
      $instances->{$project}->{'base_path'} || '',
      $state || 'not running',
      $instances->{$project}->{'path'} || "unknown directory, run 'attach' again"
    );
  }
}


=pod

=head2 _RunInstanceCommand

B<Description>: Runs genoring.pl with the given arguments for another instance,
from its directory and with an environment cleared from current instance
specific variables.

B<ArgsCount>: 2-n

=over 4

=item $project: (string) (R)

The instance project name.

=item $path: (string) (R)

The instance directory.

=item @args: (list of strings) (O)

The genoring.pl arguments (command and flags).

=back

B<Return>: (boolean)

A true value if the command succeeded, a false value otherwise.

=cut

sub _RunInstanceCommand {
  my ($project, $path, @args) = @_;

  my $current_dir = getcwd();
  if (!chdir($path)) {
    warn "WARNING: Unable to enter instance '$project' directory '$path': $!\n";
    return 0;
  }
  my $status;
  {
    # Remove current instance specific environment variables.
    local %ENV = %ENV;
    delete(@ENV{qw(
      COMPOSE_FILE COMPOSE_PROFILES GENORING_HOST GENORING_PORT
      GENORING_VOLUMES_DIR GENORING_NO_EXPOSED_VOLUMES GENORING_UID GENORING_GID
      GENORING_REVERSE_PROXY_ADDRESSES GENORING_RUNNING
    )});
    $ENV{'PWD'} = $path;
    $ENV{'COMPOSE_PROJECT_NAME'} = $project;
    $status = system(
      $^X,
      File::Spec->catfile($Genoring::GENORING_DIR, 'genoring.pl'),
      @args
    );
  }
  chdir($current_dir);
  return (0 == $status);
}


=pod

=head2 RunManagedInstances

B<Description>: Runs a genoring.pl command on all the instances managed by
current instance. Instances are processed by project name order and a failure
on one instance does not prevent processing the others.

B<ArgsCount>: 1-n

=over 4

=item $command: (string) (R)

The genoring.pl command to run (ie. 'start', 'stop', 'status', 'online',
'offline' or 'backend').

=item @flags: (list of strings) (O)

Additional genoring.pl flags to pass (ie. '-yes').

=back

B<Return>: (integer)

The number of instances on which the command failed.

=cut

sub RunManagedInstances {
  my ($command, @flags) = @_;

  my $instances = GetConfig()->{'managed_instances'} || {};
  if (!%$instances) {
    print "No managed instance.\n";
    return 0;
  }
  my $failures = 0;
  foreach my $project (sort keys(%$instances)) {
    my $path = $instances->{$project}->{'path'};
    print "\n=== Managed instance '$project' ($command) ===\n";
    if (!$path) {
      warn "WARNING: Unknown directory for managed instance '$project'. Run the 'attach' command again with its directory. Skipped.\n";
      ++$failures;
      next;
    }
    if (!eval { _CheckInstanceDirectory($path); 1; }) {
      warn "WARNING: Managed instance '$project': $@Skipped.\n";
      ++$failures;
      next;
    }
    if (!_RunInstanceCommand($project, $path, $command, @flags)) {
      warn "WARNING: Command '$command' failed on managed instance '$project'.\n";
      ++$failures;
    }
  }
  return $failures;
}


=pod

=head2 GenerateDockerComposeFile

B<Description>: Generates Docker Compose file.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub GenerateDockerComposeFile {
  # Clear cache.
  ClearInternalCache();

  # Get enabled modules.
  my $modules = GetModules(1);
  my %services;
  my %volumes;
  my %volume_mapping;
  my $service_dependencies = {};
  my $volume_dependencies = {};
  my $service_overrides = {};
  my $service_merges = {};
  my $config = GetConfig();
  foreach my $module (@$modules) {
    print "  - Processing $module module\n";

    if (!-d "$Genoring::MODULES_DIR/$module/services") {
      # No service to enable.
      next;
    }
    # Get version.
    my $module_info = GetModuleInfo($module);
    # Work on module services.
    opendir(my $dh, "$Genoring::MODULES_DIR/$module/services")
      or die "ERROR: GenerateDockerComposeFile: Failed to access '$Genoring::MODULES_DIR/$module/services' directory!\n$!";
    my @service_files = readdir($dh);
    my @service_override_files = (grep { $_ =~ m/^[^\.]*\.override\.yml$/ && -f "$Genoring::MODULES_DIR/$module/services/$_" } @service_files);
    my @service_merge_files = (grep { $_ =~ m/^[^\.]*\.merge\.yml$/ && -f "$Genoring::MODULES_DIR/$module/services/$_" } @service_files);
    closedir($dh);
    # Get environment files if some.
    my @env_files = GetEnvironmentFiles($module);
    my @services = @{GetModuleServices($module)};
    foreach my $service (@services) {
      my $service_path = "$Genoring::MODULES_DIR/$module/services/$service.yml";
      if (!-f $service_path) {
        $service_path = "$Genoring::MODULES_DIR/$module/services/alt/$service.yml";
      }
      my $yaml = ReadYaml($service_path, \@env_files);
      $services{$service} = {
        'version' => $module_info->{'version'} || '',
        'module' => $module,
        'definition' => $yaml->[0],
      };
      # Remove dependencies as they are managed after.
      delete($services{$service}->{'definition'}->{'depends_on'});

      if ($g_flags->{'no-exposed-volumes'} || $config->{'no_exposed_volumes'}) {
        # Replace all exposed volumes by named volumes instead.
        my @new_service_volumes;
        foreach my $service_volume (@{$services{$service}->{'definition'}->{'volumes'} || []}) {
          # For explicit definition, we keep them as they are. Indeed, in case
          # of direct file binding, we can not use named volumes.
          if ('HASH' eq ref($service_volume)) {
            push(@new_service_volumes, $service_volume);
            next;
          }

          if ($service_volume =~ m~^\$\{GENORING_VOLUMES_DIR\}/~) {
            my $original_path = $service_volume;
            $original_path =~ s~:.*~~;
            # Replaces GenoRing volume root path by 'genoring-volume-'.
            $service_volume =~ s~^\$\{GENORING_VOLUMES_DIR\}/~genoring-volume-~;
            # Replaces all slashs before ":" by dashes.
            my ($before_colon, $after_colon) = split /:/, $service_volume, 2;
            $before_colon =~ s~/~-~g;
            $service_volume = $before_colon . (defined $after_colon ? ':' . $after_colon : '');
            # Extract new volume name (until ":").
            my ($unexposed_volume) = $service_volume =~ m~^(\S+?)\s*:~;
            $volumes{$unexposed_volume} = {
              'module' => $module,
              # We create (below) and manage non-exposed volumes before the use
              # of Docker Compose.
              'definition' => {'external' => 'true'},
            };
            $volume_mapping{$unexposed_volume} = $original_path;
          }
          if ($service_volume) {
            push(@new_service_volumes, $service_volume);
          }
        }
        $services{$service}->{'definition'}->{'volumes'} = [@new_service_volumes];
      }
    }
    # Manages overrides.
    foreach my $service_yml (@service_override_files) {
      my $yaml = ReadYaml("$Genoring::MODULES_DIR/$module/services/$service_yml", \@env_files);
      # Trim "override" extension.
      my $service = substr($service_yml, 0, -13);
      $service_overrides->{$service} ||= [];
      push(@{$service_overrides->{$service}}, $yaml->[0]);
    }
    # Manages merges.
    foreach my $service_yml (@service_merge_files) {
      my $yaml = ReadYaml("$Genoring::MODULES_DIR/$module/services/$service_yml", \@env_files);
      # Trim "merge" extension.
      my $service = substr($service_yml, 0, -10);
      $service_merges->{$service} ||= [];
      push(@{$service_merges->{$service}}, $yaml->[0]);
    }

    # Parse module dependencies to compute service dependencies.
    # @todo Take into account versions.
    foreach my $module_dep (@{$module_info->{'dependencies'}->{'services'} || []}) {
      my $dependencies = ParseDependencies($module_dep);
      my @mod_services;
      if (!$dependencies->{'service'}) {
        push(@mod_services, keys(%{$module_info->{'services'} || {}}));
      }
      else {
        push(@mod_services, $dependencies->{'service'});
      }
      my @dep_services;
      foreach my $dependency (@{$dependencies->{'dependencies'} || []}) {
        if ($dependency->{'element'}) {
          push(@dep_services, $dependency->{'element'});
        }
        else {
          # @todo If no element specified, get all dependent module services.
          warn "Module dependency calculation currently does not manage implicit services.\n";
        }
      }
      if (@dep_services && @mod_services) {
        if ('BEFORE' eq $dependencies->{'constraint'}) {
          # The dependency service(s) ('element') must be started after the module
          # service.
          foreach my $dep_service (@dep_services) {
            $service_dependencies->{$dep_service} ||= {};
            if ($dependencies->{'profiles'} && @{$dependencies->{'profiles'}}) {
              foreach my $dep_profile (@{$dependencies->{'profiles'}}) {
                $service_dependencies->{$dep_service}->{$dep_profile} ||= [];
                push(@{$service_dependencies->{$dep_service}->{$dep_profile}}, @mod_services);
              }
            }
            else {
              $service_dependencies->{$dep_service}->{''} ||= [];
              push(@{$service_dependencies->{$dep_service}->{''}}, @mod_services);
            }
          }
        }
        elsif ('AFTER' eq $dependencies->{'constraint'}) {
          # The module service must be started after the dependency service(s)
          # ('element').
          foreach my $mod_service (@mod_services) {
            $service_dependencies->{$mod_service} ||= {};
            if ($dependencies->{'profiles'} && @{$dependencies->{'profiles'}}) {
              foreach my $dep_profile (@{$dependencies->{'profiles'}}) {
                if ('online' eq $dep_profile) {
                  foreach $dep_profile ('dev', 'staging', 'prod') {
                    $service_dependencies->{$mod_service}->{$dep_profile} ||= [];
                    push(
                      @{$service_dependencies->{$mod_service}->{$dep_profile}},
                      @dep_services
                    );
                  }
                }
                else {
                  $service_dependencies->{$mod_service}->{$dep_profile} ||= [];
                  push(
                    @{$service_dependencies->{$mod_service}->{$dep_profile}},
                    @dep_services
                  );
                }
              }
            }
            else {
              $service_dependencies->{$mod_service}->{''} ||= [];
              push(@{$service_dependencies->{$mod_service}->{''}}, @dep_services);
            }
          }
        }
      }
    }

    # Work on module volumes.
    opendir($dh, "$Genoring::MODULES_DIR/$module/volumes")
      or next;
    my @volumes = (grep { $_ =~ m/^[^\.].*\.yml$/ && -f "$Genoring::MODULES_DIR/$module/volumes/$_" } readdir($dh));
    closedir($dh);
    foreach my $volume_yml (@volumes) {
      my $yaml = ReadYaml("$Genoring::MODULES_DIR/$module/volumes/$volume_yml", \@env_files);
      my $volume = substr($volume_yml, 0, -4);
      $volumes{$volume} = {
        'module' => $module,
        'definition' => $yaml->[0],
      };
      if (($g_flags->{'no-exposed-volumes'} || $config->{'no_exposed_volumes'})
        && exists($volumes{$volume}->{'definition'}->{'driver'})
      ) {
        # Keep track of original path mapping.
        if (('local' eq $volumes{$volume}->{'definition'}->{'driver'})
            && exists($volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'})
            && ($volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'} =~ m/^\$\{GENORING_VOLUMES_DIR\}/)
        ) {
          $volume_mapping{$volume} = $volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'};
        }
        # We create (below) and manage non-exposed volumes before the use of
        # Docker Compose.
        $volumes{$volume}->{'definition'} = {'external' => 'true'};
      }
    }
    # Check required shared volume are available.
    foreach my $volume_dep (@{$module_info->{'dependencies'}->{'volumes'} || []}) {
      my $dependencies = ParseDependencies($volume_dep);
      if ('REQUIRES' eq $dependencies->{'constraint'}) {
        $volume_dependencies->{$module} ||= [];
        push(@{$volume_dependencies->{$module}}, @{$dependencies->{'dependencies'}});
      }
    }
    print "    OK\n";
  }

  # Apply overrides.
  foreach my $service (keys(%$service_overrides)) {
    if (exists($services{$service})) {
      # Apply overrides.
      foreach my $override (@{$service_overrides->{$service}}) {
        $services{$service}->{'definition'} = OverrideData(
          $services{$service}->{'definition'},
          $override
        );
      }
    }
  }

  # Apply merges.
  foreach my $service (keys(%$service_merges)) {
    if (exists($services{$service})) {
      # Apply merges.
      foreach my $merge (@{$service_merges->{$service}}) {
        $services{$service}->{'definition'} = MergeData(
          $services{$service}->{'definition'},
          $merge
        );
      }
    }
  }

  # Manage environment file renaming.
  my $module_prefix_re = '(?:' . join('|', @$modules) . ')_';
  foreach my $service (keys(%services)) {
    if (exists($services{$service}->{'definition'}->{'env_file'})
      && ('ARRAY' eq ref($services{$service}->{'definition'}->{'env_file'}))
    ) {
      my $module_prefix = $services{$service}->{'module'} . '_';
      my $env_files = [];
      foreach my $env_file (@{$services{$service}->{'definition'}->{'env_file'}}) {
        if (($env_file =~ m~^\$\{PWD\}/env/~)
          && ($env_file !~ m~^\$\{PWD\}/env/$module_prefix_re~)
        ) {
          # Prefix file.
          $env_file =~ s~^\$\{PWD\}/env/~\${PWD}/env/$module_prefix~;
        }
        push(@$env_files, $env_file);
      }
      $services{$service}->{'definition'}->{'env_file'} = $env_files;
    }
  }

  # Check volume dependencies.
  foreach my $module (keys(%$volume_dependencies)) {
    my $volume_ok = 0;
    foreach my $volume_dep (@{$volume_dependencies->{$module}}) {
      # Check if the requirement is on a whole module (ie. no volume name).
      if (!$volume_dep->{'element'}) {
        if (grep { $_ eq $volume_dep->{'module'} } @$modules) {
          $volume_ok = 1;
        }
        # else warn "WARNING: module '$module' requires volumes from module '$module' but that module is not enabled! GenoRing may fail to start.\n";
      }
      elsif ($volume_dep->{'element'}
          && exists($volumes{$volume_dep->{'element'}})
      ) {
        # Check for version constraints.
        if ($volume_dep->{'major_version'}) {
          my $module_info = GetModuleInfo($volume_dep->{'module'});
          my $version_constraint = $volume_dep->{'version_constraint'} || '=';
          my $dep_version = $volume_dep->{'major_version'} . '.' . ($volume_dep->{'minor_version'} || '0');
          # Missing or invalid versions can not satisfy a version constraint.
          if (ParseVersion($module_info->{'version'})
            && ((('=' eq $version_constraint) && (CompareVersions($module_info->{'version'}, $dep_version) == 0))
              || (('<' eq $version_constraint) && (CompareVersions($module_info->{'version'}, $dep_version) < 0))
              || (('<=' eq $version_constraint) && (CompareVersions($module_info->{'version'}, $dep_version) <= 0))
              || (('>' eq $version_constraint) && (CompareVersions($module_info->{'version'}, $dep_version) > 0))
              || (('>=' eq $version_constraint) && (CompareVersions($module_info->{'version'}, $dep_version) >= 0)))
          ) {
            $volume_ok = 1;
          }
        }
        else {
          # No version constraint and volume is there.
          $volume_ok = 1;
        }
      }
      if ($volume_ok) {
        last;
      }
    }
    if (!$volume_ok) {
      # @todo Display a more informative message.
      warn "WARNING: module '$module' has unmet volume dependencies! GenoRing may fail to start.\n";
    }
  }
  # Done with all modules info.

  # Add internal volumes.
  foreach my $service (keys(%services)) {
    next if (!exists($services{$service}->{'definition'}->{'volumes'})
     || !@{$services{$service}->{'definition'}->{'volumes'}});
    foreach my $volume (@{$services{$service}->{'definition'}->{'volumes'}}) {
      next if (ref($volume));
      my ($volume_name) = ($volume =~ m/^([\w\-]+):/);
      if ($volume_name && !exists($volumes{$volume_name})) {
        if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
          $volumes{$volume_name} = {};
        }
        else {
          $volumes{$volume_name} = {
            'name' => GetVolumeName($volume_name),
          };
        }
      }
    }
  }

  # Generate "services" and "volumes" sections from enabled services.
  print "  All modules processed.\n";

  # If $Genoring::DOCKER_COMPOSE_FILE already exists, delete unused volumes from
  # Docker system.
  if (-f $Genoring::DOCKER_COMPOSE_FILE) {
    my $yaml = ReadYaml($Genoring::DOCKER_COMPOSE_FILE);
    if ('HASH' eq ref($yaml->[0]{'volumes'})) {
      my @existing_volumes = keys(%{$yaml->[0]{'volumes'}});
      # Remove unused volumes.
      foreach my $unused_volume (@existing_volumes) {
        # Never remove external volumes: they are not managed by Docker Compose
        # and may hold data (non-exposed volumes).
        my $volume_definition = $yaml->[0]{'volumes'}{$unused_volume};
        next if (('HASH' eq ref($volume_definition))
          && $volume_definition->{'external'}
          && ('false' ne $volume_definition->{'external'}));
        if (!exists($volumes{$unused_volume})) {
          my $unused_volume_name = GetVolumeName($unused_volume);
          Run(
            "$Genoring::DOCKER_COMMAND volume rm -f $unused_volume_name",
            "Failed to remove GenoRing volume '$unused_volume_name'!",
            0,
            $g_debug || $g_flags->{'verbose'}
          );
        }
      }
    }
  }

  # Check for extra hosts to add.
  # Use scalars ("host:ip") to avoid "circular reference" detection in
  # CPAN::Meta::YAML->write_string().
  my $extra_hosts = _ReadExtraHosts();
  my @extra_hosts = map { "$_:$extra_hosts->{$_}" } sort keys(%$extra_hosts);

  # Get additional networks of each service.
  my $service_networks = GetServiceNetworks(
    {map { $_ => $services{$_}->{'module'} } keys(%services)},
    $config->{'networks'}
  );

  my $compose = {
    'services' => {},
    # Prevent Docker Compose from creating or starting containers when it is
    # not run through genoring.pl (which sets GENORING_RUNNING): required
    # environment variables would be missing and hooks would not be applied.
    # Note: commands working on existing containers (ps, logs, exec, stop,
    # down, ...) are not blocked.
    'x-genoring-guard' => '${GENORING_RUNNING:?This GenoRing instance must be managed using genoring.pl script (see README.md). If you know what you are doing, use "perl genoring.pl shell -local" to get a shell with GenoRing environment variables set}',
  };
  if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
    $compose->{'version'} = '3.7';
  }
  # For each enabled service, add the section name, the indented definition,
  # and the 'container_name:' field.
  foreach my $service (sort keys(%services)) {
    my $service_name = GetContainerName($service);
    $compose->{'services'}->{$service} = $services{$service}->{'definition'};
    # Note: avoid autovivification of "service_overrides" entries in config.
    my $service_override = ('HASH' eq ref($config->{'service_overrides'}))
      ? $config->{'service_overrides'}->{$service}
      : undef;
    if (('HASH' eq ref($service_override)) && $service_override->{'image'}) {
      $compose->{'services'}->{$service}->{'image'} = $service_override->{'image'};
      delete($compose->{'services'}->{$service}->{'build'});
      $compose->{'services'}->{$service}->{'pull_policy'} = 'never';
    }
    if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
      delete($compose->{'services'}->{$service}->{'profiles'});
      delete($compose->{'services'}->{$service}->{'pull_policy'});
      delete($compose->{'services'}->{$service}->{'restart'});
    }
    $compose->{'services'}->{$service}->{'container_name'} = $service_name;
    # Remove exposed ports if needed (after overrides and merges).
    if ($config->{'no_exposed_ports'}) {
      delete($compose->{'services'}->{$service}->{'ports'});
    }
    # Add dependencies between services.
    if (exists($service_dependencies->{$service})
      && (my $profile_count = scalar(keys(%{$service_dependencies->{$service}})))
    ) {
      # Filter service dependencies to only keep used services.
      if ((1 < $profile_count) || !exists($service_dependencies->{$service}->{''})) {
        # Profile-specific.
        foreach my $dep_profile ('dev', 'staging', 'prod', 'backend', 'offline') {
          my %higher_services = map
            { $_ => 1 }
            grep
              {exists($services{$_})}
              (
                @{$service_dependencies->{$service}->{$dep_profile} || []},
                @{$service_dependencies->{$service}->{''} || []}
              );
          my @higher_services = sort keys(%higher_services);
          my $ds_fh;
          # Create "dependencies" directory if missing.
          mkdir('dependencies') unless (-d 'dependencies');
          my $dependencies = {'services' => {$service => {}}};
          if (@higher_services) {
            foreach my $higher_service (@higher_services) {
              if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
                push(@{$dependencies->{'services'}->{$service}->{'depends_on'}}, $higher_service);
              }
              else {
                $dependencies->{'services'}->{$service}->{'depends_on'} ||= {};
                $dependencies->{'services'}->{$service}->{'depends_on'}->{$higher_service} = {
                  'condition' => 'service_started',
                };
              }
            }
          }
          WriteYaml("dependencies/$service.$dep_profile.yml", $dependencies);
        }
        if ($Genoring::COMPATIBILITY !~ /\bdc1\b/) {
          $compose->{'services'}->{$service}->{'extends'} = {
            'file' => "\${PWD}/dependencies/$service.\${COMPOSE_PROFILES}.yml",
            'service' => $service,
          };
        }
      }
      else {
        # All profiles.
        my %higher_services = map { $_ => 1 } grep {exists($services{$_})} @{$service_dependencies->{$service}->{''}};
        my @higher_services = sort keys(%higher_services);
        if ($Genoring::COMPATIBILITY =~ /\bdc1\b/) {
          $compose->{'services'}->{$service}->{'depends_on'} = [@higher_services];
        }
        else {
          foreach my $higher_service (@higher_services) {
            $compose->{'services'}->{$service}->{'depends_on'} ||= {};
            $compose->{'services'}->{$service}->{'depends_on'}->{$higher_service} = {
              'condition' => 'service_started',
            };
          }
        }
      }
    }
    # Add extra hosts if some.
    if (@extra_hosts) {
      $compose->{'services'}->{$service}->{'extra_hosts'} = [@extra_hosts];
    }
    # Add additional networks if some.
    if ($service_networks->{$service}) {
      _AddServiceNetworks(
        $compose->{'services'}->{$service},
        $service_networks->{$service}
      );
      foreach my $network (@{$service_networks->{$service}}) {
        $compose->{'networks'}->{$network} ||= {
          'name' => $network,
          'external' => 'true',
        };
      }
    }
  }

  # For volumes, add the section name, the indented definition and the
  # 'name:' field. Section names and volume names are prefixed with
  # 'genoring-'.
  $compose->{'volumes'} = {};
  foreach my $volume (sort keys(%volumes)) {
    my $volume_name = GetVolumeName($volume);
    $compose->{'volumes'}->{$volume} = $volumes{$volume}->{'definition'};
    if ($Genoring::COMPATIBILITY !~ /\bdc1\b/) {
      $compose->{'volumes'}->{$volume}->{'name'} = $volume_name;
    }
    if (exists($volumes{$volume}->{'definition'}->{'driver'})
        && ('local' eq $volumes{$volume}->{'definition'}->{'driver'})
        && exists($volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'})
        && ($volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'} =~ m/^\$\{GENORING_VOLUMES_DIR\}/)
    ) {
      $volume_mapping{$volume} = $volumes{$volume}->{'definition'}->{'driver_opts'}->{'device'};
    }
    # Manage non-exposed volumes.
    if ($g_flags->{'no-exposed-volumes'} || $config->{'no_exposed_volumes'}) {
      Run(
        "$Genoring::DOCKER_COMMAND volume create $volume_name",
        "Failed to create volume '$volume_name'.",
        0,
        $g_debug || $g_flags->{'verbose'}
      );
    }
  }
  WriteYaml($Genoring::DOCKER_COMPOSE_FILE, $compose, "# GenoRing docker compose file\n# COMPOSE_PROJECT_NAME=$ENV{'COMPOSE_PROJECT_NAME'}\n# WARNING: This file is auto-generated by genoring.sh script. Any direct\n# modification may be lost when genoring.pl will need to regenerate it.\n");
  # It may contain environment values (ie. passwords).
  RestrictPermissions($Genoring::DOCKER_COMPOSE_FILE, $Genoring::PRIVATE_FILE_MODE);
  # Make sure external networks exist.
  if ($compose->{'networks'}) {
    EnsureNetworks(sort keys(%{$compose->{'networks'}}));
  }
  # Update config volume lookup.
  $_g_config->{'volume_mapping'} = \%volume_mapping;
  SaveConfig();
}


=pod

=head2 PrepareOperations

B<Description>: Prepares GenoRing platform for operations (update, install,
uninstall, etc.).

B<ArgsCount>: 0-1

=over 4

=item $skip_backup: (bool) (O)

Skip the automatic operation backup. Used for operations that do not modify
backed-up data.

=back

B<Return>: (hash ref)

An operation context hash.

=cut

sub PrepareOperations {
  my ($skip_backup) = @_;
  my $context = {};
  $context->{'skip_backup'} = $skip_backup || $g_flags->{'no-backup'};

  # Clear caches.
  ClearInternalCache();

  # Check if GenoRing is running or not. The running mode only depends on the
  # main container: other non-running containers (ie. crashed or one-shot ones)
  # must not prevent GenoRing from being restarted after the operation.
  $context->{'current_mode'} = GetRunningMode();
  if ($context->{'current_mode'}) {
    my $global_state = GetState() || '';
    if ($global_state !~ m/^(?:running|backend|offline)$/) {
      warn "WARNING: Some GenoRing containers are not running (state: '$global_state'). GenoRing will be restarted in '" . $context->{'current_mode'} . "' mode after the operation.\n";
    }
  }
  $context->{'operation_mode'} = 'offline';
  if (('running' eq $context->{'current_mode'})
    || ('backend' eq $context->{'current_mode'})
  ) {
    $context->{'operation_mode'} = 'backend';
  }

  # Stop if running.
  print "- Stopping GenoRing...\n";
  eval {StopGenoring();};
  if ($@) {
    die "ERROR: Failed to stop GenoRing!\n$@\n";
  }
  print "  ...OK.\n";

  # Make a backup.
  if (!$context->{'skip_backup'}) {
    eval {
      Backup('operation', undef, 1);
    };
    if ($@) {
      my $backup_error = $@;
      # Nothing has been changed yet: put GenoRing back in its previous mode
      # rather than leaving it stopped.
      warn "ERROR: Failed to backup GenoRing before the operation! Restoring previous running mode...\n";
      eval {
        EndOperations($context);
      };
      if ($@) {
        warn "ERROR: Failed to restore GenoRing previous running mode!\n$@\n";
      }
      die "ERROR: Operation aborted: unable to backup GenoRing.\n$backup_error\n";
    }
  }

  return $context;
}


=pod

=head2 PerformLocalOperations

B<Description>: Performs local operations and return new context.

B<ArgsCount>: 1

=over 4

=item $context: (hash ref) (R)

The operation context.

=back

B<Return>: (nothing)

=cut

sub PerformLocalOperations {

  my ($context) = @_;
  return if $context->{'failed'};

  my ($mode, $current_mode, $local_hooks, $module) = (
    $context->{'operation_mode'},
    $context->{'current_mode'},
    $context->{'local_hooks'},
    $context->{'module'},
  );

  eval {
    # Make sure GenoRing is stopped.
    StopGenoring();

    # Apply local hooks (modules/*/hooks/${hook}.pl).
    print "- Applying local hooks...\n";
    my @local_hooks = sort {
        my $ao = $local_hooks->{$a}->{'order'} || 0;
        my $bo = $local_hooks->{$b}->{'order'} || 0;
        return $ao <=> $bo;
      }
      keys(%$local_hooks);
    foreach my $local_hook (@local_hooks) {
      my $args = $context->{'local_hooks'}->{$local_hook}->{'args'};
      my $hook_modules = $context->{'local_hooks'}->{$local_hook}->{'modules'} || $module;
      my $errors = ApplyLocalHooks($local_hook, $hook_modules, $args);
      $context->{'local_hooks'}->{$local_hook}->{'ok'} = 1;
      if (%$errors) {
        $context->{'failed'} = join("\n", map { $_ . ': ' . $errors->{$_} } sort keys(%$errors));
        last;
      }
    }
    print "  ...OK.\n";
  };

  # Check for errors.
  if ($@) {
    $context->{'failed'} = $@;
  }
}


=pod

=head2 PerformContainerOperations

B<Description>: Performs an operation and restore GenoRing system after a
successfull or unsuccessfull operation.

B<ArgsCount>: 1

=over 4

=item $context: (hash ref) (R)

The operation context.

=back

B<Return>: (nothing)

=cut

sub PerformContainerOperations {

  my ($context) = @_;
  return if $context->{'failed'};

  my ($mode, $current_mode, $container_hooks, $module) = (
    $context->{'operation_mode'},
    $context->{'current_mode'},
    $context->{'container_hooks'},
    $context->{'module'},
  );

  eval {
    # Start containers in backend mode.
    print "- Starting GenoRing backend...\n";
    StartGenoring($mode);
    print "  ...OK.\n";

    # Apply docker hooks of each enabled module service for each
    # enabled module service (ie. modules/"svc1"/hooks/${hook}_"svc2".sh).
    print "  - Applying service hooks"
      . ($module ? ' (' . (ref($module) ? join(', ', @$module) : $module) . ')' : '')
      . "...\n";
    my @container_hooks = sort {
        my $ao = $container_hooks->{$a}->{'order'} || 0;
        my $bo = $container_hooks->{$b}->{'order'} || 0;
        return $ao <=> $bo;
      }
      keys(%$container_hooks);

    foreach my $container_hook (@container_hooks) {
      my $related = $context->{'container_hooks'}->{$container_hook}->{'related'};
      my $args = $context->{'container_hooks'}->{$container_hook}->{'args'};
      my $hook_modules = $context->{'container_hooks'}->{$container_hook}->{'modules'} || $module;
      my $errors = ApplyContainerHooks($container_hook, $hook_modules, $related, $args);
      $context->{'container_hooks'}->{$container_hook}->{'ok'} = 1;
      if (%$errors) {
        $context->{'failed'} = join("\n", map { $_ . ': ' . $errors->{$_} } sort keys(%$errors));
        last;
      }
    }
    print "  ...OK.\n";
  };

  # Check for errors.
  if ($@) {
    $context->{'failed'} = $@;
  }
}


=pod

=head2 CleanupOperations

B<Description>: Cleanup GenoRing system and revert changes in case of operation
failure.

B<ArgsCount>: 1

=over 4

=item $context: (hash ref) (R)

The operation context.

=back

B<Return>: (nothing)

=cut

sub CleanupOperations {

  my ($context) = @_;

  my ($mode, $current_mode, $local_hooks, $container_hooks, $module) = (
    $context->{'operation_mode'},
    $context->{'current_mode'},
    $context->{'local_hooks'},
    $context->{'container_hooks'},
    $context->{'module'},
  );

  if ($context->{'failed'}) {
    warn "ERROR: Failed!\n" . $context->{'failed'} . "\n";

    # Revert container hooks.
    print "  - Reverting service hooks...\n";
    my $failed = 0;
    foreach my $container_hook (sort {
        ($container_hooks->{$b}->{'order'} || 0) <=> ($container_hooks->{$a}->{'order'} || 0)
      } keys(%$container_hooks)) {
      my $revert_hook = $context->{'container_hooks'}->{$container_hook}->{'revert'};
      if ($revert_hook && $context->{'container_hooks'}->{$container_hook}->{'ok'}) {
        my $related = $context->{'container_hooks'}->{$container_hook}->{'related'};
        my $args = $context->{'container_hooks'}->{$container_hook}->{'args'};
        my $hook_modules = $context->{'container_hooks'}->{$container_hook}->{'modules'} || $module;
        eval {
          ApplyContainerHooks($revert_hook, $hook_modules, $related, $args);
          $context->{'container_hooks'}->{$container_hook}->{'reverted'} = 1;
        };
        if ($@) {
          $failed = 1;
        }
      }
    }
    print "  ..." . ($failed ? 'Failed' : 'OK') . ".\n";

    # Revert local hooks.
    StopGenoring();
    print "- Reverting local hooks...\n";
    $failed = 0;
    foreach my $local_hook (sort {
        ($local_hooks->{$b}->{'order'} || 0) <=> ($local_hooks->{$a}->{'order'} || 0)
      } keys(%$local_hooks)) {
      my $revert_hook = $context->{'local_hooks'}->{$local_hook}->{'revert'};
      if ($revert_hook && $context->{'local_hooks'}->{$local_hook}->{'ok'}) {
        my $args = $context->{'local_hooks'}->{$local_hook}->{'args'};
        my $hook_modules = $context->{'local_hooks'}->{$local_hook}->{'modules'} || $module;
        eval {
          ApplyLocalHooks($revert_hook, $hook_modules, $args);
          $context->{'local_hooks'}->{$local_hook}->{'reverted'} = 1;
        };
        if ($@) {
          $failed = 1;
        }
      }
    }
    print "  ..." . ($failed ? 'Failed' : 'OK') . ".\n";

    # Restore backups.
    if (!$context->{'skip_backup'}) {
      eval {
        Restore('operation');
      };
      if ($@) {
        $context->{'restore_failed'} = $@;
        warn "ERROR: Failed to restore GenoRing pre-operation backup!\n$@\n";
        # Keep the backup safe: the next operation would overwrite it.
        $context->{'preserved_backup'} = PreserveOperationBackup();
      }
      else {
        $context->{'restored'} = 1;
      }
    }
    else {
      warn "WARNING: No pre-operation backup to restore (backup skipped).\n";
    }
  }
}


=pod

=head2 VerifyOperations

B<Description>: Verifies that GenoRing services are working after a
successful operation. GenoRing is started in the running mode it had before the
operation (or in backend mode if it was stopped) and all enabled modules must
reach their ready state. If they do not, the operation is marked as failed so
that CleanupOperations() reverts it.

B<ArgsCount>: 1

=over 4

=item $context: (hash ref) (R)

The operation context.

=back

B<Return>: (nothing)

=cut

sub VerifyOperations {

  my ($context) = @_;
  return if $context->{'failed'};

  my ($operation_mode, $current_mode) = (
    $context->{'operation_mode'},
    $context->{'current_mode'} || '',
  );

  eval {
    print "- Verifying GenoRing services...\n";
    if ('running' eq $current_mode) {
      StartGenoring('online');
    }
    elsif ((('backend' eq $current_mode) || ('offline' eq $current_mode))
      && ($current_mode ne $operation_mode)
    ) {
      StopGenoring();
      StartGenoring($current_mode);
    }
    # Otherwise, services are already running in the operation (backend) mode.
    WaitModulesReady(@{GetModules(1)});
    $context->{'verified'} = 1;
    print "  ...OK.\n";
  };

  if ($@) {
    $context->{'failed'} = "Post-operation verification failed: GenoRing services are not ready.\n$@";
  }
}


=pod

=head2 PreserveOperationBackup

B<Description>: Renames the pre-operation backup ("operation") so it will not
be overwritten by a next operation. Used when an operation failed and the
backup could not be restored automatically.

B<ArgsCount>: 0

B<Return>: (string)

The new backup name or an empty string if the backup could not be renamed.

=cut

sub PreserveOperationBackup {
  my $source = File::Spec->catdir($Genoring::SYSBACKUPS_DIR, 'operation');
  return '' if !-d $source;
  my $backup_name = localtime->strftime('operation_failed_%Y%m%dT%H%M%S');
  my $target = File::Spec->catdir($Genoring::SYSBACKUPS_DIR, $backup_name);
  if (!move($source, $target)) {
    warn "WARNING: Failed to rename backup '$source' into '$target'!\n$!\n";
    return '';
  }
  print "NOTE: Pre-operation backup kept as '$backup_name' (restore it with 'perl genoring.pl restore $backup_name').\n";
  return $backup_name;
}


=pod

=head2 EndOperations

B<Description>: Restore GenoRing system after a successfull or unsuccessfull
operation.

B<ArgsCount>: 1

=over 4

=item $context: (hash ref) (R)

The operation context.

=back

B<Return>: (nothing)

=cut

sub EndOperations {

  my ($context) = @_;

  my ($operation_mode, $current_mode) = (
    $context->{'operation_mode'},
    $context->{'current_mode'},
  );

  # Restore the mode that was active before the operation.
  if ('running' eq $current_mode) {
    print "- Restarting GenoRing...\n";
    StartGenoring('online');
    print "  ...OK.\n";
  }
  elsif ('backend' eq $current_mode) {
    if ('backend' ne $operation_mode) {
      StopGenoring();
      StartGenoring('backend');
      print "  ...Restored backend mode.\n";
    }
  }
  elsif ('offline' eq $current_mode) {
    if ('offline' ne $operation_mode) {
      StopGenoring();
      StartGenoring('offline');
      print "  ...Restored offline mode.\n";
    }
  }
  else {
    print "- Stopping Genoring...\n";
    StopGenoring();
    print "  ...OK.\n";
  }
  print "Operation done.\n";
}


=pod

=head2 ClearModuleCaches

B<Description>: Clears caches managed by enabled modules using the standard
operation lifecycle.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub ClearModuleCaches {
  my $context = PrepareOperations(1);
  $context->{'local_hooks'} = {
    'clearcache' => {},
  };
  $context->{'container_hooks'} = {
    'clearcache' => {},
  };

  PerformLocalOperations($context);
  PerformContainerOperations($context);
  CleanupOperations($context);
  EndOperations($context);

  if ($context->{'failed'}) {
    die "ERROR: Failed to clear module caches.\n$context->{'failed'}\n";
  }
}


=pod

=head2 CompareVersions

B<Description>: Compare two version strings. Version string must follow the
format:
<MAJOR_VERSION>.<MINOR_VERSION>[-[RC | beta | alpha | dev][QUALIFIER_VERSION]]
Eg.: "1.0", "2.3-beta1", "3.4-dev", "5.12-RC".

B<ArgsCount>: 2

=over 4

=item $version_a: (string) (R)

The first version string.

=item $version_b: (string) (R)

The second version string.

=back

B<Return>: (int)

0 if the 2 versions are equal, >0 if $version_a is above $version_b, and <0 if
$version_a is below $version_b.
Dies if one of the versions can not be parsed (see ParseVersion()).

=cut

sub CompareVersions {
  my ($version_a, $version_b) = @_;

  # Parse versions.
  my ($maj_a, $min_a, $qual_a, $qualver_a) = ParseVersion($version_a)
    or die "ERROR: CompareVersions: Invalid version '" . ($version_a // '') . "'!\n";
  my ($maj_b, $min_b, $qual_b, $qualver_b) = ParseVersion($version_b)
    or die "ERROR: CompareVersions: Invalid version '" . ($version_b // '') . "'!\n";

  return $maj_a <=> $maj_b if $maj_a != $maj_b;
  return $min_a <=> $min_b if $min_a != $min_b;

  my %priority = (
    'dev'   => 5,
    ''      => 4,
    'RC'    => 3,
    'beta'  => 2,
    'alpha' => 1,
  );

  my $cmp_qual = ($priority{$qual_a} // 0) <=> ($priority{$qual_b} // 0);
  return $cmp_qual if $cmp_qual != 0;

  return $qualver_a <=> $qualver_b;
}


=pod

=head2 ParseVersion

B<Description>: Parse a version into major, minor, qualifier and qualifier
version. Supported version formats:
<MAJOR_VERSION>.<MINOR_VERSION>[-[RC | beta | alpha | dev][QUALIFIER_VERSION]]
Eg.: "1.0", "2.3-beta1", "3.4-dev", "5.12-RC".


B<ArgsCount>: 1

=over 4

=item $version: (string) (R)

A version string.

=back

B<Return>: (list)

A list of 4 elements: major version number (int), minor version number (int),
qualifier (string) and qualifier version (int). The qualifier can be an empty
string, 'RC', 'beta', 'alpha' or 'dev'. The qualifier version is 0 if absent.
The list is empty if parsing failed.
In scalar context, returns 1 (TRUE) if the version could be parsed and a false
value otherwise, which can be used to check a version string.

=cut

sub ParseVersion {
  my ($version) = @_;
  $version //= '';
  my ($maj, $min, $qual, $qualver) = ($version =~ /^(\d+)\.(\d+)(?:-(alpha|beta|dev|RC)(\d+)?)?$/)
    or return;
  $qual //= '';
  $qualver //= 0;
  return wantarray ? ($maj, $min, $qual, $qualver) : 1;
}


=pod

=head2 IsGitAvailable

B<Description>: Tell if local copy of GenoRing is using git, and the git
command is available.

B<ArgsCount>: 0

B<Return>: (boolean)

1 if GenoRing has a .git directory and git is available, 0 otherwise.

=cut

sub IsGitAvailable {
  if (!defined($_g_git_available)) {
    $_g_git_available = 0;
    if (-d "$Genoring::GENORING_DIR/.git") {
      my $result = qx(git --version 2>&1);
      if (0 == $?) {
        $_g_git_available = 1;
      }
    }
  }
  return $_g_git_available;
}


=pod

=head2 GetAvailableVersions

B<Description>: Returns a sorted list of available versions.

B<ArgsCount>: 0-2

=over 4

=item $module: (string) (U)

If set, the version of a module will be fetched instead of GenoRing core.

=item $stability: (string) (O)

Minimum stability. Can be empty, RC, beta, alpha or dev.

=back

B<Return>: (list)

A sorted list of version strings, the first one being the most recent one.

=cut

sub GetAvailableVersions {
  my ($module, $stability) = @_;
  if ($module) {
    die "ERROR: Not implemented yet!\n";
  }
  my @versions;
  # Try with git first.
  if (IsGitAvailable()) {
    # Update tags.
    my $original_dir = getcwd();
    chdir($Genoring::GENORING_DIR);
    Run("git fetch --tags");
    my $tag_output = Run("git tag -l");
    chdir($original_dir);
    if ($tag_output) {
      @versions = split(/\n/, $tag_output);
    }
  }

  if (!@versions) {
    eval {
      my $json = Run("curl -s $Genoring::GENORING_TAGS_URL", '', 1);
      my $version_set = decode_json($json);
      foreach my $version (@$version_set) {
        push(@versions, $version->{'name'});
      }
    };
  }

  # Only keep valid versions (ie. skip tags not following the version format).
  @versions = grep { ParseVersion($_) } @versions;

  # Filter versions.
  if ($stability && ($stability =~ m/^(?:RC|beta|alpha|dev)$/)) {
    my %stability_check = ('' => 1, 'RC' => 1);
    if ('beta' eq $stability) {
      $stability_check{'beta'} = 1;
    }
    elsif ('alpha' eq $stability) {
      $stability_check{'beta'} = 1;
      $stability_check{'alpha'} = 1;
    }
    elsif ('dev' eq $stability) {
      $stability_check{'beta'} = 1;
      $stability_check{'alpha'} = 1;
      $stability_check{'dev'} = 1;
    }
    @versions = grep {
        my ($maj, $min, $qual, $qualver) = ParseVersion($_);
        exists($stability_check{$qual});
      }
      @versions;
  }
  else {
    # Only stable.
    my @stable_versions = grep {
      my ($maj, $min, $qual, $qualver) = ParseVersion($_);
      !$qual;
    }
    @versions;
    if (@stable_versions) {
      @versions = @stable_versions;
    }
  }
  @versions = sort { CompareVersions($b, $a) } @versions;

  return @versions;
}


=pod

=head2 Update

B<Description>: Updates what is managed by the enabled GenoRing modules (ie.
Drupal core and extensions for the "genoring" module), or only by the given
modules. It is designed to be run unattended (ie. by a cron job):

=over 4

=item 1.

Updates are refused while an update blocker file exists (see
$Genoring::UPDATE_BLOCKER_FILE), unless the "-f" flag is used.

=item 2.

Only modules providing "update" hooks are considered.

=item 3.

Modules providing "update-check" hooks are asked if updates are available.
Modules reporting no available update are skipped (unless the "-f" flag is
used). Modules reporting updates that can not be applied ("unresolvable") are
not updated either but the update is reported as failed (or partial if other
modules were updated) so the admin is notified. If no module needs an update,
GenoRing is not stopped.

=item 4.

GenoRing is backed up ("operation" backup), "update" hooks are run in backend
mode and GenoRing services are then verified in their previous running mode.

=item 5.

On failure, GenoRing is restored from the backup. If the restoration fails, the
backup is preserved and an update blocker file is created.

=item 6.

A report is written in the instance reports directory and, depending on the
instance config, the admin is notified (see Notify()).

=back

Hooks can give a feedback using report files (see ApplyLocalHooks()).

B<ArgsCount>: 0-n

=over 4

=item @modules: (list of string) (O)

Names of the modules to update. All enabled modules if empty.

=back

B<Return>: (hash ref)

The update report. Its 'status' key contains the update global status:
'unchanged' (nothing to update), 'updated' (all updates applied), 'partial'
(some updates could not be applied, ie. Drupal extensions but the system works),
'failed' (updates not applied, GenoRing restored to its previous state),
'critical' (update failed and GenoRing could not be restored: manual
intervention required) or 'blocked' (a previous critical failure has not been
resolved).

=cut

sub Update {

  my (@modules) = @_;
  print 'Updating GenoRing' . (@modules ? ' module(s) ' . join(', ', @modules) : '') . "...\n";

  my $report = {
    'project' => GetProjectName(),
    'host' => $ENV{'GENORING_HOST'} || '',
    'started' => localtime->strftime('%Y-%m-%d %H:%M:%S'),
    'requested' => [@modules],
    'status' => 'unchanged',
    'modules' => {},
    'messages' => [],
    'errors' => [],
  };

  eval {
    _RunUpdate($report, @modules);
  };
  if ($@) {
    # Errors occurring before any change (ie. invalid module, backup failure).
    push(@{$report->{'errors'}}, "$@");
    if ($report->{'status'} !~ m/^(?:critical|blocked)$/) {
      $report->{'status'} = 'failed';
    }
  }
  $report->{'ended'} = localtime->strftime('%Y-%m-%d %H:%M:%S');

  my $report_text = FormatUpdateReport($report);
  print "\n$report_text\n";
  $report->{'file'} = WriteUpdateReport($report, $report_text);
  Notify(
    $report->{'status'},
    '[GenoRing ' . $report->{'project'} . ($report->{'host'} ? ' - ' . $report->{'host'} : '') . '] Update ' . $report->{'status'},
    $report_text,
    $report->{'file'}
  );

  return $report;
}


=pod

=head2 _RunUpdate

B<Description>: Performs the update steps described in Update() and fills the
given report.

B<ArgsCount>: 1-n

=over 4

=item $report: (hash ref) (R)

The update report to fill.

=item @modules: (list of string) (O)

Names of the modules to update. All enabled modules if empty.

=back

B<Return>: (nothing)

=cut

sub _RunUpdate {
  my ($report, @modules) = @_;

  # Check if updates are blocked by a previous failure.
  my $blocker_file = File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE);
  if (-e $blocker_file) {
    my $reason = '';
    if (open(my $bfh, '<', $blocker_file)) {
      local $/;
      $reason = <$bfh> // '';
      close($bfh);
    }
    if (!$g_flags->{'f'}) {
      $report->{'status'} = 'blocked';
      push(@{$report->{'messages'}},
        "Updates are blocked: a previous update failed and GenoRing could not be restored automatically. Check the instance, then remove '$blocker_file' (or use the '-f' flag).",
        $reason
      );
      return;
    }
    warn "WARNING: Update blocker file '$blocker_file' ignored (forced).\n";
  }

  # Check modules.
  my $enabled_modules = GetModules(1);
  my %enabled_modules = map { $_ => 1 } @$enabled_modules;
  foreach my $module (@modules) {
    if (!$enabled_modules{$module}) {
      die "ERROR: Update: Module '$module' is not enabled!\n";
    }
  }
  my @selected = @modules ? @modules : @$enabled_modules;

  # Only keep modules that have something to update.
  my $services = GetServices();
  my @candidates = grep { _HasModuleHook($_, 'update', $services) } @selected;
  if (!@candidates) {
    push(@{$report->{'messages'}}, 'No selected module provides update hooks: nothing to update.');
    return;
  }
  foreach my $module (@candidates) {
    _GetReportModule($report, $module)->{'status'} = 'unchanged';
  }

  # Check for available updates.
  my @to_update = @candidates;
  my @skipped;
  if (!$g_flags->{'f'}) {
    @to_update = _GetModulesToUpdate($report, \@candidates, $services);
    @skipped = grep { 'skipped' eq _GetReportModule($report, $_)->{'status'} } @candidates;
    if (@skipped) {
      push(@{$report->{'messages'}},
        'Updates are available but can not be applied for module(s) '
        . join(', ', @skipped)
        . ': manual intervention required (see module errors).'
      );
    }
    if (!@to_update) {
      if (@skipped) {
        # Nothing has been changed but the admin must be notified.
        $report->{'status'} = 'failed';
      }
      else {
        push(@{$report->{'messages'}}, 'Everything is up-to-date.');
      }
      return;
    }
  }
  print "Modules to update: " . join(', ', @to_update) . "\n";
  foreach my $module (@to_update) {
    _GetReportModule($report, $module)->{'status'} = 'pending';
  }

  # Run update operations.
  StartHookReports();
  my $context = eval { PrepareOperations(); };
  if ($@) {
    StopHookReports();
    die $@;
  }
  $context->{'module'} = [@to_update];
  $context->{'local_hooks'} = {
    'update' => {},
  };
  $context->{'container_hooks'} = {
    'update' => {},
  };
  PerformLocalOperations($context);
  PerformContainerOperations($context);
  VerifyOperations($context);
  _MergeHookReports($report, StopHookReports(), 'update');
  CleanupOperations($context);
  eval {
    EndOperations($context);
  };
  if ($@) {
    push(@{$report->{'errors'}}, "Failed to restore GenoRing running mode:\n$@");
    $context->{'end_failed'} = 1;
  }
  $report->{'backup'} = $context->{'skip_backup'} ? '' : 'operation';

  # Compute update statuses.
  if ($context->{'failed'}) {
    push(@{$report->{'errors'}}, $context->{'failed'});
    foreach my $module (@to_update) {
      _GetReportModule($report, $module)->{'status'} = 'failed';
    }
    if ($context->{'skip_backup'} || $context->{'restore_failed'}) {
      $report->{'status'} = 'critical';
      if ($context->{'restore_failed'}) {
        push(@{$report->{'errors'}}, "Restoration failed:\n" . $context->{'restore_failed'});
      }
      if ($context->{'preserved_backup'}) {
        $report->{'backup'} = $context->{'preserved_backup'};
      }
      push(@{$report->{'messages'}},
        'GenoRing could not be restored to its previous state'
        . ($context->{'skip_backup'} ? ' (no backup was made)' : '')
        . '. Manual intervention is required.'
        . ($report->{'backup'} ? " Pre-update backup: '" . $report->{'backup'} . "'." : '')
      );
      _CreateUpdateBlocker($report);
    }
    else {
      $report->{'status'} = 'failed';
      push(@{$report->{'messages'}}, 'Updates were not applied: GenoRing has been restored to its previous state.');
      # Make sure the restored instance works.
      if (!$context->{'end_failed'} && ('running' eq ($context->{'current_mode'} || ''))) {
        eval {
          WaitModulesReady(@{GetModules(1)});
        };
        if ($@) {
          $report->{'status'} = 'critical';
          push(@{$report->{'errors'}}, "GenoRing services are not ready after restoration:\n$@");
        }
      }
    }
  }
  else {
    my $global_status = 'unchanged';
    foreach my $module (@to_update) {
      my $module_report = _GetReportModule($report, $module);
      my %statuses = map { $_ => 1 } @{$module_report->{'statuses'} || []};
      if ($statuses{'partial'} || $statuses{'failed'}) {
        $module_report->{'status'} = 'partial';
      }
      elsif (%statuses && !grep { $_ ne 'unchanged' } keys(%statuses)) {
        $module_report->{'status'} = 'unchanged';
      }
      else {
        # Hooks without status report are considered as successful updates.
        $module_report->{'status'} = 'updated';
      }
      if ('partial' eq $module_report->{'status'}) {
        $global_status = 'partial';
      }
      elsif (('updated' eq $module_report->{'status'}) && ('unchanged' eq $global_status)) {
        $global_status = 'updated';
      }
    }
    # Skipped modules (updates that can not be applied) must be notified.
    if (@skipped) {
      $global_status = ('unchanged' eq $global_status) ? 'failed' : 'partial';
    }
    $report->{'status'} = $context->{'end_failed'} ? 'critical' : $global_status;
  }
}


=pod

=head2 _HasModuleHook

B<Description>: Tells if a module provides the given hook as a local hook or as
a container hook targeting an enabled service.

B<ArgsCount>: 2-3

=over 4

=item $module: (string) (R)

The module name.

=item $hook_name: (string) (R)

The hook name.

=item $services: (hash ref) (O)

Enabled services (see GetServices()). Loaded if not provided.

=back

B<Return>: (list)

A boolean telling if a local hook is available and an array ref of the services
targeted by the container hooks of the module. In scalar context, returns the
number of available hooks.

=cut

sub _HasModuleHook {
  my ($module, $hook_name, $services) = @_;
  $services ||= GetServices();
  my $hook_dir = File::Spec->catdir($Genoring::MODULES_DIR, $module, 'hooks');
  my $has_local = (-e File::Spec->catfile($hook_dir, "$hook_name.pl")) ? 1 : 0;
  my @hook_services;
  if (opendir(my $dh, $hook_dir)) {
    @hook_services = sort grep { exists($services->{$_}) }
      map { m/^\Q$hook_name\E_(.+)\.sh$/ ? $1 : () } readdir($dh);
    closedir($dh);
  }
  return wantarray ? ($has_local, \@hook_services) : ($has_local + scalar(@hook_services));
}


=pod

=head2 _GetModulesToUpdate

B<Description>: Runs the "update-check" hooks of the given modules and returns
the modules that need to be updated. A module is considered up-to-date only if
all its "update-check" hooks have been run without error and reported the
"unchanged" status. Modules without "update-check" hooks are always updated.
Modules for which an "update-check" hook reported the "unresolvable" status
(updates are available but can not be applied) are not updated: their report
status is set to 'skipped'.
Container "update-check" hooks require GenoRing to be running: when it is not,
modules with container check hooks are considered as needing an update.

B<ArgsCount>: 3

=over 4

=item $report: (hash ref) (R)

The update report to fill.

=item $candidates: (array ref) (R)

Names of the modules providing update hooks.

=item $services: (hash ref) (R)

Enabled services.

=back

B<Return>: (list of string)

Names of the modules to update.

=cut

sub _GetModulesToUpdate {
  my ($report, $candidates, $services) = @_;

  my %expected_checks;
  foreach my $module (@$candidates) {
    my ($has_local, $hook_services) = _HasModuleHook($module, 'update-check', $services);
    if ($has_local || @$hook_services) {
      $expected_checks{$module} = {
        'local' => $has_local,
        'container' => scalar(@$hook_services),
      };
    }
  }
  if (!%expected_checks) {
    return @$candidates;
  }

  my $state = eval { GetRunningMode(); } || '';
  my $containers_up = ($state =~ m/^(?:running|backend|offline)$/);
  my @checked_modules = sort keys(%expected_checks);
  print "Checking for available updates (" . join(', ', @checked_modules) . ")...\n";
  my ($local_errors, $container_errors) = ({}, {});
  StartHookReports();
  eval {
    $local_errors = ApplyLocalHooks('update-check', \@checked_modules);
    if ($containers_up) {
      $container_errors = ApplyContainerHooks('update-check', \@checked_modules);
    }
  };
  my $check_error = $@;
  my $entries = StopHookReports();
  _MergeHookReports($report, $entries, 'update-check');
  if ($check_error) {
    push(@{$report->{'messages'}}, "Update checks failed, updating anyway:\n$check_error");
  }

  my @to_update;
  foreach my $module (@$candidates) {
    my $expected = $expected_checks{$module};
    if (!$expected || $check_error) {
      push(@to_update, $module);
      next;
    }
    my $module_report = _GetReportModule($report, $module);
    my @check_statuses = @{$module_report->{'check_statuses'} || []};
    my $expected_count = $expected->{'local'} + $expected->{'container'};
    my $has_errors = (exists($local_errors->{$module})
      || grep { m/^\Q$module\E\// } keys(%$container_errors));
    if (grep { 'unresolvable' eq $_ } @check_statuses) {
      # Updates are available but can not be applied: do not try to update
      # (which would stop and back up GenoRing for nothing) and let the admin
      # know.
      $module_report->{'status'} = 'skipped';
      push(@{$module_report->{'errors'}}, 'Updates are available but can not be applied: manual intervention required.');
      next;
    }
    if ($has_errors) {
      push(@{$module_report->{'warnings'}}, 'Update check failed: updating anyway.');
    }
    if ($has_errors
      || ($expected->{'container'} && !$containers_up)
      || ($expected_count != scalar(@check_statuses))
      || (grep { $_ ne 'unchanged' } @check_statuses)
    ) {
      push(@to_update, $module);
    }
  }
  return @to_update;
}


=pod

=head2 _GetReportModule

B<Description>: Returns (and initializes if needed) the report section of a
module.

B<ArgsCount>: 2

=over 4

=item $report: (hash ref) (R)

The update report.

=item $module: (string) (R)

The module name.

=back

B<Return>: (hash ref)

The module report section.

=cut

sub _GetReportModule {
  my ($report, $module) = @_;
  $report->{'modules'}->{$module} ||= {
    'status' => '',
    'statuses' => [],
    'check_statuses' => [],
    'available' => [],
    'updated' => [],
    'info' => [],
    'warnings' => [],
    'errors' => [],
  };
  return $report->{'modules'}->{$module};
}


=pod

=head2 _MergeHookReports

B<Description>: Merges hook report entries into an update report.

B<ArgsCount>: 3

=over 4

=item $report: (hash ref) (R)

The update report.

=item $entries: (array ref) (R)

Hook report entries (see StopHookReports()).

=item $phase: (string) (R)

Either 'update-check' or 'update'.

=back

B<Return>: (nothing)

=cut

sub _MergeHookReports {
  my ($report, $entries, $phase) = @_;
  foreach my $entry (@{$entries || []}) {
    my $module_report = _GetReportModule($report, $entry->{'module'});
    my ($type, $message) = ($entry->{'type'}, $entry->{'message'});
    my $prefix = ('update-check' eq $phase) ? '[check] ' : '';
    if ('status' eq $type) {
      push(
        @{$module_report->{('update-check' eq $phase) ? 'check_statuses' : 'statuses'}},
        lc($message)
      );
    }
    elsif (('update-check' eq $phase) && ($type =~ m/^(?:available|updated|info)$/)) {
      push(@{$module_report->{'available'}}, $message);
    }
    elsif ('updated' eq $type) {
      push(@{$module_report->{'updated'}}, $message);
    }
    elsif ($type =~ m/^warn(?:ing)?$/) {
      push(@{$module_report->{'warnings'}}, $prefix . $message);
    }
    elsif ($type =~ m/^err(?:or)?$/) {
      push(@{$module_report->{'errors'}}, $prefix . $message);
    }
    else {
      push(@{$module_report->{'info'}}, $prefix . $message);
    }
  }
}


=pod

=head2 _CreateUpdateBlocker

B<Description>: Creates the update blocker file that prevents further updates
until an admin checks the instance.

B<ArgsCount>: 1

=over 4

=item $report: (hash ref) (R)

The update report.

=back

B<Return>: (nothing)

=cut

sub _CreateUpdateBlocker {
  my ($report) = @_;
  if (!-d $Genoring::REPORTS_DIR && !make_path($Genoring::REPORTS_DIR)) {
    warn "WARNING: Failed to create reports directory '$Genoring::REPORTS_DIR'!\n";
    return;
  }
  my $blocker_file = File::Spec->catfile($Genoring::REPORTS_DIR, $Genoring::UPDATE_BLOCKER_FILE);
  if (open(my $bfh, '>:utf8', $blocker_file)) {
    print {$bfh} 'Update failed on ' . localtime->strftime('%Y-%m-%d %H:%M:%S')
      . " and GenoRing could not be restored.\n"
      . ($report->{'backup'} ? "Pre-update backup: " . $report->{'backup'} . "\n" : '')
      . "Remove this file once the instance has been repaired to re-enable updates.\n";
    close($bfh);
    push(@{$report->{'messages'}}, "Further updates are blocked until '$blocker_file' is removed.");
  }
  else {
    warn "WARNING: Failed to create update blocker file '$blocker_file'!\n$!\n";
  }
}


=pod

=head2 FormatUpdateReport

B<Description>: Returns a human-readable text version of an update report.

B<ArgsCount>: 1

=over 4

=item $report: (hash ref) (R)

The update report (see Update()).

=back

B<Return>: (string)

The report text.

=cut

sub FormatUpdateReport {
  my ($report) = @_;
  my $text = "GenoRing update report\n======================\n"
    . 'Instance: ' . ($report->{'project'} || '') . ($report->{'host'} ? ' (' . $report->{'host'} . ')' : '') . "\n"
    . 'Started:  ' . ($report->{'started'} || '') . "\n"
    . 'Ended:    ' . ($report->{'ended'} || '') . "\n"
    . 'Requested modules: ' . (@{$report->{'requested'} || []} ? join(', ', @{$report->{'requested'}}) : 'all') . "\n"
    . 'Status:   ' . uc($report->{'status'} || 'unknown') . "\n";
  if ($report->{'backup'}) {
    $text .= 'Pre-update backup: ' . $report->{'backup'} . "\n";
  }
  my %labels = (
    'available' => 'Available updates',
    'updated' => 'Updated',
    'info' => 'Information',
    'warnings' => 'Warnings',
    'errors' => 'Errors',
  );
  foreach my $module (sort keys(%{$report->{'modules'} || {}})) {
    my $module_report = $report->{'modules'}->{$module};
    $text .= "\nModule '$module': " . ($module_report->{'status'} || 'n/a') . "\n";
    foreach my $section ('updated', 'available', 'info', 'warnings', 'errors') {
      # Available updates are only meaningful when updates were not applied.
      next if (('available' eq $section) && @{$module_report->{'updated'} || []});
      my @lines = @{$module_report->{$section} || []};
      next if !@lines;
      $text .= '  ' . $labels{$section} . ":\n";
      foreach my $line (@lines) {
        $line =~ s/\n/\n      /g;
        $text .= "    - $line\n";
      }
    }
  }
  foreach my $section ('messages', 'errors') {
    my @lines = grep { defined($_) && ($_ ne '') } @{$report->{$section} || []};
    next if !@lines;
    $text .= "\n" . ucfirst($section) . ":\n";
    foreach my $line (@lines) {
      chomp($line);
      $line =~ s/\n/\n    /g;
      $text .= "  - $line\n";
    }
  }
  return $text;
}


=pod

=head2 WriteUpdateReport

B<Description>: Saves an update report text in the instance reports directory
($Genoring::REPORTS_DIR) as "update_<YYYYMMDDTHHMMSS>_<status>.txt".

B<ArgsCount>: 2

=over 4

=item $report: (hash ref) (R)

The update report.

=item $report_text: (string) (R)

The report text (see FormatUpdateReport()).

=back

B<Return>: (string)

The report file path or an empty string if it could not be written.

=cut

sub WriteUpdateReport {
  my ($report, $report_text) = @_;
  if (!-d $Genoring::REPORTS_DIR && !make_path($Genoring::REPORTS_DIR)) {
    warn "WARNING: Failed to create reports directory '$Genoring::REPORTS_DIR'!\n";
    return '';
  }
  RestrictPermissions($Genoring::REPORTS_DIR, $Genoring::PRIVATE_DIR_MODE);
  my $report_file = File::Spec->catfile(
    $Genoring::REPORTS_DIR,
    localtime->strftime('update_%Y%m%dT%H%M%S_') . ($report->{'status'} || 'unknown') . '.txt'
  );
  if (open(my $rfh, '>:utf8', $report_file)) {
    print {$rfh} $report_text;
    close($rfh);
    return $report_file;
  }
  warn "WARNING: Failed to write update report '$report_file'!\n$!\n";
  return '';
}


=pod

=head2 Notify

B<Description>: Notifies the admin of an event (ie. an update status) according
to the "notifications" section of the instance config file:

  notifications:
    # Event list (default: updated, partial, failed, critical, blocked).
    # Use "all" to also be notified when nothing was updated ("unchanged").
    events: [partial, failed, critical, blocked]
    # E-mail address(es) to notify (comma-separated).
    email: admin@example.org
    # Optional sender address.
    from: genoring@example.org
    # Optional sendmail command to use. By default, the local sendmail is used
    # if available, otherwise, the sendmail of the running "genoring" service.
    sendmail: /usr/sbin/sendmail -t -i
    # Optional command to run. It receives the message on its standard input
    # and environment variables GENORING_NOTIFICATION_EVENT,
    # GENORING_NOTIFICATION_SUBJECT and GENORING_REPORT_FILE.
    command: /usr/local/bin/my_notifier.sh

B<ArgsCount>: 3-4

=over 4

=item $event: (string) (R)

The event name (ie. an update status).

=item $subject: (string) (R)

The notification subject.

=item $message: (string) (R)

The notification message.

=item $report_file: (string) (O)

Path to the corresponding report file.

=back

B<Return>: (integer)

The number of notifications successfully sent.

=cut

sub Notify {
  my ($event, $subject, $message, $report_file) = @_;
  my $config = GetConfig()->{'notifications'};
  return 0 if (!$config || ('HASH' ne ref($config)));

  my $events = $config->{'events'} || $Genoring::NOTIFICATION_EVENTS;
  if (!ref($events)) {
    $events = [split(/[\s,]+/, $events)];
  }
  return 0 if !grep { ($_ eq $event) || ($_ eq 'all') } @$events;

  my $sent = 0;
  if ($config->{'command'}) {
    local $ENV{'GENORING_NOTIFICATION_EVENT'} = $event;
    local $ENV{'GENORING_NOTIFICATION_SUBJECT'} = $subject;
    local $ENV{'GENORING_REPORT_FILE'} = $report_file ? File::Spec->rel2abs($report_file) : '';
    if (open(my $nfh, '|-', $config->{'command'})) {
      print {$nfh} $message;
      close($nfh);
      if ($?) {
        warn "WARNING: Notification command failed (error " . ($? >> 8) . ")!\n";
      }
      else {
        ++$sent;
      }
    }
    else {
      warn "WARNING: Failed to run notification command!\n$!\n";
    }
  }
  if ($config->{'email'}) {
    $sent += _SendMail($config->{'email'}, $subject, $message, $config) ? 1 : 0;
  }
  if ($sent) {
    print "Notification sent ($event).\n";
  }
  return $sent;
}


=pod

=head2 _SendMail

B<Description>: Sends a plain text e-mail using a sendmail command: the
configured one, the local sendmail if available or the sendmail of the
"genoring" service container if it is running.

B<ArgsCount>: 4

=over 4

=item $to: (string) (R)

Recipient address(es), comma-separated.

=item $subject: (string) (R)

E-mail subject.

=item $message: (string) (R)

E-mail body.

=item $config: (hash ref) (R)

Notification config (see Notify()).

=back

B<Return>: (bool)

TRUE if the e-mail was handed to sendmail successfully.

=cut

sub _SendMail {
  my ($to, $subject, $message, $config) = @_;

  # Prevent header injections.
  foreach ($to, $subject) {
    s/[\r\n]+/ /g;
  }
  my $from = $config->{'from'} || '';
  $from =~ s/[\r\n]+/ /g;

  my $sendmail = $config->{'sendmail'} || '';
  if (!$sendmail) {
    foreach my $path ('/usr/sbin/sendmail', '/usr/lib/sendmail') {
      if (-x $path) {
        $sendmail = "$path -t -i";
        last;
      }
    }
  }
  if (!$sendmail) {
    # Fallback to the CMS service mail system.
    my $container = eval { GetContainerName('genoring'); } || '';
    my (undef, $state) = $container ? IsContainerRunning($container) : ();
    if ($state && ($state =~ m/running/)) {
      $sendmail = "$Genoring::DOCKER_COMMAND exec -i $container /usr/sbin/sendmail -t -i";
    }
  }
  if (!$sendmail) {
    warn "WARNING: No sendmail command available to send notification e-mails. Set 'notifications.sendmail' in '$Genoring::CONFIG_FILE'.\n";
    return 0;
  }

  my $mail = "To: $to\n"
    . ($from ? "From: $from\n" : '')
    . "Subject: $subject\n"
    . "MIME-Version: 1.0\n"
    . "Content-Type: text/plain; charset=UTF-8\n"
    . "Content-Transfer-Encoding: 8bit\n"
    . "\n"
    . $message;
  if (open(my $mfh, '|-', $g_exec_prefix . $sendmail)) {
    binmode($mfh, ':utf8');
    print {$mfh} $mail;
    close($mfh);
    if (!$?) {
      return 1;
    }
    warn "WARNING: Failed to send notification e-mail (error " . ($? >> 8) . ").\n";
  }
  else {
    warn "WARNING: Failed to run sendmail command '$sendmail'!\n$!\n";
  }
  return 0;
}


=pod

=head2 StartHookReports

B<Description>: Starts collecting hook reports (see ApplyLocalHooks()). Any
previously collected report is discarded.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub StartHookReports {
  $_g_hook_reports = [];
}


=pod

=head2 StopHookReports

B<Description>: Stops collecting hook reports and returns the collected
entries.

B<ArgsCount>: 0

B<Return>: (array ref)

Collected entries. Each entry is a hash with the keys 'module', 'hook',
'service' (empty for local hooks), 'type' and 'message'.

=cut

sub StopHookReports {
  my $entries = $_g_hook_reports || [];
  $_g_hook_reports = undef;
  return $entries;
}


=pod

=head2 ParseHookReport

B<Description>: Parses the content of a hook report file. Each line has the
format "<type>: <message>" where type is one of "status", "updated",
"available", "info", "warning" and "error" (other types are considered as
"info"). Other lines are ignored.

B<ArgsCount>: 1

=over 4

=item $content: (string) (R)

The report file content.

=back

B<Return>: (list of hash ref)

Report entries with the keys 'type' (lower case) and 'message'.

=cut

sub ParseHookReport {
  my ($content) = @_;
  my @entries;
  foreach my $line (split(/\r?\n/, $content // '')) {
    if ($line =~ m/^\s*([a-z][\w\-]*)\s*:\s*(.*?)\s*$/i) {
      push(@entries, {'type' => lc($1), 'message' => $2});
    }
  }
  return @entries;
}


=pod

=head2 _CollectHookReport

B<Description>: Adds a hook report content to the collected hook reports (if
collection is active).

B<ArgsCount>: 4

=over 4

=item $module: (string) (R)

The module of the hook.

=item $hook_name: (string) (R)

The hook name.

=item $service: (string) (R)

The service name for container hooks or an empty string for local hooks.

=item $content: (string) (R)

The report file content.

=back

B<Return>: (nothing)

=cut

sub _CollectHookReport {
  my ($module, $hook_name, $service, $content) = @_;
  return if !$_g_hook_reports;
  foreach my $entry (ParseHookReport($content)) {
    push(
      @$_g_hook_reports,
      {
        'module' => $module,
        'hook' => $hook_name,
        'service' => $service,
        %$entry,
      }
    );
  }
}


=pod

=head2 AcquireInstanceLock

B<Description>: Acquires the instance lock (see $Genoring::LOCK_FILE) to
prevent concurrent GenoRing operations on the current instance. The lock is
automatically released when the process ends. Nested GenoRing calls (ie. a hook
script calling genoring.pl on the same instance) are allowed through the
GENORING_LOCK environment variable.

B<ArgsCount>: 0-1

=over 4

=item $description: (string) (O)

Description of the operation holding the lock (ie. the command line).

=back

B<Return>: (list)

TRUE if the lock was acquired and FALSE otherwise. In list context, the second
value contains the description of the lock holder when the lock could not be
acquired.

=cut

sub AcquireInstanceLock {
  my ($description) = @_;
  return 1 if $_g_lock_fh;

  my $lock_path = File::Spec->rel2abs($Genoring::LOCK_FILE);
  if ($ENV{'GENORING_LOCK'} && ($ENV{'GENORING_LOCK'} eq $lock_path)) {
    # Lock held by a parent GenoRing process.
    return 1;
  }

  my $lock_fh;
  if (!open($lock_fh, '>>', $lock_path)) {
    die "ERROR: Failed to open lock file '$lock_path'!\n$!\n";
  }
  if (!flock($lock_fh, LOCK_EX | LOCK_NB)) {
    close($lock_fh);
    my $holder = '';
    if (open(my $hfh, '<', $lock_path)) {
      local $/;
      $holder = <$hfh> // '';
      close($hfh);
    }
    return wantarray ? (0, $holder) : 0;
  }
  # Record lock holder.
  truncate($lock_fh, 0);
  my $previous_fh = select($lock_fh);
  $| = 1;
  select($previous_fh);
  print {$lock_fh} "PID: $$\n"
    . 'Command: ' . ($description || '') . "\n"
    . 'Started: ' . localtime->strftime('%Y-%m-%d %H:%M:%S') . "\n";
  $_g_lock_fh = $lock_fh;
  $ENV{'GENORING_LOCK'} = $lock_path;
  return 1;
}


=pod

=head2 ReleaseInstanceLock

B<Description>: Releases the instance lock if it is held by the current
process.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub ReleaseInstanceLock {
  return if !$_g_lock_fh;
  truncate($_g_lock_fh, 0);
  flock($_g_lock_fh, LOCK_UN);
  close($_g_lock_fh);
  $_g_lock_fh = undef;
  delete($ENV{'GENORING_LOCK'});
}


=pod

=head2 Upgrade

B<Description>: Asks and upgrades the GenoRing framework or the specified
module.

B<ArgsCount>: 0-1

=over 4

=item $element: (string) (O)

A version string if the core needs to be upgraded to a specific version or a
module name  if only the given module should be upgraded. The module name may
be followed by a colon and a module version string.

=back

B<Return>: (nothing)

=cut

sub Upgrade {

  my ($element) = @_;
  my $new_version = '';
  my $config = GetConfig();
  my $current_version = $config->{'version'}|| $Genoring::GENORING_VERSION;
  my $module = '';
  # @todo Complete implementation. Add error checks and feedback.
  #   Implement module upgrades.
  warn "WARNING: Experimental! This procedure has not been tested yet! Use at your own risks.\n";
  if ($element) {
    if (ParseVersion($element)) {
      $new_version = $element;
    }
    else {
      ($module, $new_version) = split(/:/, $element);
    }
  }

  if ($module) {
    my $module_config = GetModuleConf($module);
    my $module_info = GetModuleInfo($module);
    $current_version = $module_config->{'version'} || 'unknown';
    $new_version ||= $current_version;
    if ($new_version ne $module_info->{'version'}) {
      # @todo Implement a way to fetch a version from the web.
      die "ERROR: Unable to upgrade module '$module' to requested version '$new_version' as the only new version available is " . $module_info->{'version'} . ".\n";
    }
    # An unknown (or invalid) current version is considered as older.
    my $version_comparison = ParseVersion($current_version)
      ? CompareVersions($new_version, $current_version)
      : 1;
    if (((0 < $version_comparison) && Confirm("Upgrade '$module' module from version $current_version to $new_version?"))
      || ((0 > $version_comparison) && Confirm("Are you sure you want to *DOWNGRADE* '$module' module from version $current_version to $new_version?"))
    ) {
      UpgradeModule($current_version, $new_version, $module);
    }
    elsif (0 == $version_comparison) {
      print "Module '$module' is already up-to-date.\n";
    }
    else {
      print "Upgrade aborted.\n";
    }

  }
  else {
    if (!$new_version) {
      # Get last available stable version.
      ($new_version) = GetAvailableVersions();
    }
    print "Upgrading GenoRing framework...\n";
    # If there is something to upgrade, ask for upgrade and upgrade.
    if ($new_version) {
      # Check if it is an upgrade and ask for upgrade confirmation.
      my $version_comparison = CompareVersions($new_version, $current_version);
      if (((0 < $version_comparison) && Confirm("Upgrade GenoRing framework to version $new_version?"))
        || ((0 > $version_comparison) && Confirm("Are you sure you want to *DOWNGRADE* your current version ($current_version) of GenoRing framework to version $new_version?"))
      ) {
        UpgradeFramework($current_version, $new_version);
      }
      elsif (0 == $version_comparison) {
        print "GenoRing is already up-to-date.\n";
      }
      else {
        print "Upgrade aborted.\n";
      }
    }
    else {
      warn "WARNING: Unable to fetch version information. Upgrade failed.\n";
    }
  }
}


=pod

=head2 UpgradeModule

B<Description>: Upgrades a given module.

B<ArgsCount>: 3

=over 4

=item $current_version: (string) (R)

A version string of the current module in use.

=item $new_version: (string) (R)

A version string of the module to use.

=item $module: (string) (R)

The name of the module to upgrade.

=back

B<Return>: (nothing)

=cut

sub UpgradeModule {
  my ($current_version, $new_version, $module) = @_;
  print "Upgrading '$module' module from version $current_version to $new_version...\n";
  # Perform a backup of GenoRing files.
  my $context = PrepareOperations();
  $context->{'local_hooks'} = {
    'upgrade' => {
      'args' => "$current_version $new_version $module",
    },
  };
  $context->{'container_hooks'} = {
    'upgrade' => {
      'args' => "$current_version $new_version $module",
    },
  };
  PerformLocalOperations($context);
  PerformContainerOperations($context);
  CleanupOperations($context);
  EndOperations($context);
  # If all went well, update module version in config.
  if (!$context->{'failed'}) {
    my $module_config = GetModuleConf($module);
    $module_config->{'version'} = $new_version;
    SaveConfig();
  }
}


=pod

=head2 UpgradeFrameworkAlpha8

B<Description>: Migrates module configurations from GenoRing 1.0-alpha8 (and
earlier) format: legacy disabled services ("*.yml.dis") and alternative services
("alt/*.yml.alt") files are renamed to "*.yml" and services status are stored
in the module configuration instead.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub UpgradeFrameworkAlpha8 {
  my $modules = GetModules();
  foreach my $module (@$modules) {
    my $module_config = GetModuleConf($module);
    $module_config->{'services'} ||= {};

    my $services_dir = File::Spec->catdir($Genoring::MODULES_DIR, $module, 'services');
    if (-d $services_dir) {
      opendir(my $dh, $services_dir)
        or die "ERROR: UpgradeFrameworkAlpha8: Failed to list '$services_dir' directory!\n$!";
      foreach my $entry (readdir($dh)) {
        next if $entry =~ /^\./;
        next if $entry =~ /\.(?:merge|override)\.yml$/;
        if ($entry =~ /^(.*)\.yml\.dis$/) {
          my $service = $1;
          my $old_path = File::Spec->catfile($services_dir, $entry);
          my $new_path = File::Spec->catfile($services_dir, "$service.yml");
          if (-e $new_path) {
            unlink($old_path) || die "ERROR: UpgradeFrameworkAlpha8: Failed to remove legacy disabled service '$old_path'!\n$!";
          }
          else {
            rename($old_path, $new_path)
              or die "ERROR: UpgradeFrameworkAlpha8: Failed to restore legacy disabled service '$old_path'!\n$!";
          }
          $module_config->{'services'}->{$service} ||= {};
          $module_config->{'services'}->{$service}->{'status'} = 'disabled';
        }
        elsif ($entry =~ /^(.*)\.yml$/) {
          my $service = $1;
          $module_config->{'services'}->{$service} ||= {};
          $module_config->{'services'}->{$service}->{'status'} ||= 'enabled';
        }
      }
      closedir($dh);
    }

    my $alt_dir = File::Spec->catdir($services_dir, 'alt');
    if (-d $alt_dir) {
      opendir(my $dh, $alt_dir)
        or die "ERROR: UpgradeFrameworkAlpha8: Failed to list '$alt_dir' directory!\n$!";
      foreach my $entry (readdir($dh)) {
        next if $entry =~ /^\./;
        if ($entry =~ /^(.*)\.yml\.alt$/) {
          my $service = $1;
          my $old_path = File::Spec->catfile($alt_dir, $entry);
          my $new_path = File::Spec->catfile($alt_dir, "$service.yml");
          if (-e $new_path) {
            unlink($old_path) || die "ERROR: UpgradeFrameworkAlpha8: Failed to remove legacy alternative service '$old_path'!\n$!";
          }
          else {
            rename($old_path, $new_path)
              or die "ERROR: UpgradeFrameworkAlpha8: Failed to restore legacy alternative service '$old_path'!\n$!";
          }
          $module_config->{'services'}->{$service} ||= {};
          $module_config->{'services'}->{$service}->{'status'} ||= 'enabled';
        }
      }
      closedir($dh);
    }

    if ($module_config->{'services'}) {
      foreach my $service (keys(%{$module_config->{'services'}})) {
        $module_config->{'services'}->{$service}->{'status'} ||= 'enabled';
      }
    }

    SetModuleConf($module, $module_config);
  }

  ClearInternalCache('modules');
  ClearInternalCache('services');
}


=pod

=head2 UpgradeFramework

B<Description>: Upgrades the GenoRing framework.

B<ArgsCount>: 2

=over 4

=item $current_version: (string) (R)

A version string of the current framework in use.

=item $new_version: (string) (R)

A version string of the new framework to use.

=back

B<Return>: (nothing)

=cut

sub UpgradeFramework {

  my ($current_version, $new_version) = @_;
  my $run_hooks = 1;
  # @todo Add support for Git "dev" qualifier (not tagged).
  # Perform a backup of GenoRing files.
  my $context = PrepareOperations();

  # Upgrade old alphas to the new structure prior further upgrades.
  if (CompareVersions($current_version || $Genoring::GENORING_VERSION, '1.0-alpha8') <= 0) {
    UpgradeFrameworkAlpha8();
  }

  # Upgrade operations must be performed in the GenoRing directory, not in the
  # instance directory.
  my $original_dir = getcwd();
  if (!chdir($Genoring::GENORING_DIR)) {
    $run_hooks = 0;
    warn "WARNING: Failed to upgrade to $new_version: unable to enter GenoRing directory '$Genoring::GENORING_DIR': $!\n";
  }
  elsif (IsGitAvailable()) {
    # Use git.
    eval {
      # Make sure the target version exists and no local changes would be
      # overwritten or prevent the checkout.
      Run("git rev-parse --verify --quiet \"$new_version^{commit}\"", "Unknown version '$new_version'.", 1);
      Run("git diff --quiet HEAD", "Local modifications prevent the upgrade.", 1);
      Run("git checkout $new_version", '', 1);
      # @todo Check for issues (conflicts, checkout failure, etc.).
    };
    if ($@) {
        # In case of failure, avoid upgrade hooks.
      $run_hooks = 0;
      warn "WARNING: Failed to upgrade to $new_version.\n$@";
    }
  }
  else {
    # Without git, try download service.
    my $download_url = "$Genoring::GENORING_REPOSITORY";
    $download_url =~ s~\.git$~/archive/refs/tags/$new_version.tar.gz~;
    my $tar_file = basename($download_url);
    Run("curl -L -o $tar_file $download_url");
    # @todo Make sure we got the file right. We should include a file
    # signature verification system.
    # Extract new files.
    # "--strip-components=1" removes "genoring-$version" directory level.
    Run("tar -xzf $tar_file -C $Genoring::GENORING_DIR --strip-components=1");
    # @todo Make sure all went well.
    unlink $tar_file;
    # @todo In case of failure, restore backups and set $version_comparison to 0.
  }
  chdir($original_dir);
  if ($run_hooks) {
    # Perform upgrade hooks only if it is an effective upgrade.
    $context->{'local_hooks'} = {
      'upgrade' => {
        'args' => "$current_version $new_version",
      },
    };
    $context->{'container_hooks'} = {
      'upgrade' => {
        'args' => "$current_version $new_version",
      },
    };
    PerformLocalOperations($context);
    PerformContainerOperations($context);
  }
  CleanupOperations($context);
  EndOperations($context);
}


=pod

=head2 _ValidateModuleFrameworkCompatibility

B<Description>: Checks that the given module is supported by the current
GenoRing script version (i.e. its "genoring_script_version" is defined and not
greater than $Genoring::GENORING_VERSION). Dies with an explicit error message
otherwise.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module name.

=back

B<Return>: (hash ref)

The module info.

=cut

sub _ValidateModuleFrameworkCompatibility {
  my ($module) = @_;
  my $module_info = GetModuleInfo($module);
  if (!$module_info
      || !exists($module_info->{'genoring_script_version'})
      || !$module_info->{'genoring_script_version'}
      || !ParseVersion($module_info->{'genoring_script_version'})
      || (0 < CompareVersions($module_info->{'genoring_script_version'}, $Genoring::GENORING_VERSION))
  ) {
    die "ERROR: Module '$module' is not supported by current GenoRing script version!\nRequired version: "
      . ($module_info->{'genoring_script_version'} || 'n/a')
      . ", current script version: $Genoring::GENORING_VERSION.\n";
  }
  return $module_info;
}


=pod

=head2 _ModuleDependencyApplies

B<Description>: Tells if a parsed dependency constraint applies to the given
module, i.e. if its profile restriction matches the current profile and its
service restriction matches one of the module services.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module name.

=item $dependency: (hash ref) (R)

A parsed dependency constraint as returned by ParseDependencies().

=back

B<Return>: (boolean)

A true value if the dependency applies, a false value otherwise.

=cut

sub _ModuleDependencyApplies {
  my ($module, $dependency) = @_;
  my $profiles = $dependency->{'profiles'} || [];
  if (@$profiles && !grep { $_ eq GetProfile() } @$profiles) {
    return 0;
  }
  if ($dependency->{'service'}) {
    my %services = map { $_ => 1 } @{GetModuleServices($module)};
    return 0 if !$services{$dependency->{'service'}};
  }
  return 1;
}


=pod

=head2 _ModuleDependencyTargetMatches

B<Description>: Tells if a candidate module satisfies a parsed dependency
constraint, checking module presence, version constraints (major/minor version
with "=", "<", "<=", ">" or ">=" constraint) and service or volume element
constraints.

B<ArgsCount>: 4

=over 4

=item $dependency: (hash ref) (R)

A parsed dependency constraint as returned by ParseDependencies().

=item $candidate: (string) (R)

The candidate module name to check.

=item $installed: (hash ref) (R)

A mapping of installed module names (used to select config or info version).

=item $dependency_type: (string) (R)

The type of dependency: "services" or "volumes".

=back

B<Return>: (boolean)

A true value if the candidate matches the dependency, a false value otherwise.

=cut

sub _ModuleDependencyTargetMatches {
  my ($dependency, $candidate, $installed, $dependency_type) = @_;
  return 0 if !-d "$Genoring::MODULES_DIR/$candidate";

  my $candidate_info = GetModuleInfo($candidate);
  my $candidate_config = GetModuleConf($candidate);
  my $version = $installed->{$candidate}
    ? ($candidate_config->{'version'} || $candidate_info->{'version'} || '')
    : ($candidate_info->{'version'} || '');
  if ($dependency->{'major_version'}) {
    # Missing or invalid versions can not satisfy a version constraint.
    return 0 if !ParseVersion($version);
    my $required_version = $dependency->{'major_version'} . '.' . ($dependency->{'minor_version'} || '0');
    my $comparison = CompareVersions($version, $required_version);
    my $version_constraint = $dependency->{'version_constraint'} || '=';
    return 0 if ('=' eq $version_constraint && $comparison != 0)
      || ('<' eq $version_constraint && $comparison >= 0)
      || ('<=' eq $version_constraint && $comparison > 0)
      || ('>' eq $version_constraint && $comparison <= 0)
      || ('>=' eq $version_constraint && $comparison < 0);
  }

  if ($dependency->{'element'}) {
    my $element = $dependency->{'element'};
    my %elements;
    if ('volumes' eq $dependency_type) {
      %elements = map { $_ => 1 } @{GetModuleVolumes($candidate, 'all')};
    }
    else {
      %elements = map { $_ => 1 } @{GetModuleServices($candidate)};
    }
    return 0 if !$elements{$element};
  }
  return 1;
}


=pod

=head2 _ResolveModuleActivation

B<Description>: Recursively plans the activation of the given module and its
requirements. For each "REQUIRES" dependency, tries enabled modules first,
then resolves one of the candidate modules (with backtracking on failure),
running module requirements hooks for new installs. Updates the given state
(i.e. "enabled", "installed", "planned", "new_install" and "order" entries).
Dies on circular dependencies, missing modules, unmet requirements or
unsatisfied dependencies.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module name to activate.

=item $state: (hash ref) (R)

The activation state to update (see _GetModuleActivationPlan()).

=back

B<Return>: (nothing)

=cut

sub _ResolveModuleActivation {
  my ($module, $state) = @_;
  return if $state->{'enabled'}->{$module};
  return if $state->{'planned'}->{$module};
  die "ERROR: Circular module dependency involving '$module'.\n" if $state->{'visiting'}->{$module};
  die "ERROR: Module '$module' not found!\n" if !-d "$Genoring::MODULES_DIR/$module";

  my $new_install = !$state->{'installed'}->{$module};
  my $module_info = $new_install
    ? _ValidateModuleFrameworkCompatibility($module)
    : GetModuleInfo($module);

  if ($new_install && !$state->{'requirements_checked'}->{$module}) {
    my $errors = ApplyLocalHooks('requirements', $module);
    if (%$errors) {
      die "ERROR: Could not install module '$module': some requirements were not met.\n"
        . ($errors->{$module} || join("\n", values(%$errors)));
    }
    $state->{'requirements_checked'}->{$module} = 1;
  }

  $state->{'visiting'}->{$module} = 1;
  my $dependencies = $module_info->{'dependencies'} || {};
  foreach my $dependency_type (qw(services volumes)) {
    foreach my $dependency_line (@{$dependencies->{$dependency_type} || []}) {
      my $constraint = ParseDependencies($dependency_line);
      next if !%$constraint
        || 'REQUIRES' ne $constraint->{'constraint'}
        || !_ModuleDependencyApplies($module, $constraint);

      my $satisfied = 0;
      my @candidate_errors;
      foreach my $candidate (@{$constraint->{'dependencies'}}) {
        my $candidate_module = $candidate->{'module'};
        if ($state->{'enabled'}->{$candidate_module}
            && _ModuleDependencyTargetMatches($candidate, $candidate_module, $state->{'installed'}, $dependency_type)) {
          $satisfied = 1;
          last;
        }
        next if !-d "$Genoring::MODULES_DIR/$candidate_module";
        if ($state->{'installed'}->{$candidate_module}
            && !_ModuleDependencyTargetMatches($candidate, $candidate_module, $state->{'installed'}, $dependency_type)) {
          push(@candidate_errors, "$candidate_module does not satisfy the requested version/service");
          next;
        }
        my %trial = %$state;
        foreach my $key (qw(enabled installed planned visiting requirements_checked)) {
          $trial{$key} = {%{$state->{$key}}};
        }
        $trial{'order'} = [@{$state->{'order'}}];
        my $resolved = eval {
          _ResolveModuleActivation($candidate_module, \%trial);
          die "dependency target does not satisfy its constraint"
            if !_ModuleDependencyTargetMatches($candidate, $candidate_module, $trial{'installed'}, $dependency_type);
          1;
        };
        if ($resolved) {
          %$state = %trial;
          $satisfied = 1;
          last;
        }
        push(@candidate_errors, "$candidate_module: $@");
      }
      if (!$satisfied) {
        my $alternatives = join(' OR ', map {
          $_->{'module'} . ($_->{'major_version'} ? ' ' . ($_->{'version_constraint'} || '=') . ' '
            . $_->{'major_version'} . (defined($_->{'minor_version'}) ? '.' . $_->{'minor_version'} : '') : '')
            . ($_->{'element'} ? ' ' . $_->{'element'} : '')
        } @{$constraint->{'dependencies'}});
        die "ERROR: Module '$module' requires an available and compatible module/service: $alternatives.\n"
          . (@candidate_errors ? join("\n", @candidate_errors) . "\n" : '');
      }
    }
  }
  delete $state->{'visiting'}->{$module};
  $state->{'planned'}->{$module} = 1;
  $state->{'enabled'}->{$module} = 1;
  push(@{$state->{'order'}}, $module);
  $state->{'new_install'}->{$module} = $new_install;
}


=pod

=head2 _CheckModuleActivationConflicts

B<Description>: Checks that none of the given modules declares a "CONFLICTS"
dependency matching another enabled module of the list. Dies with an explicit
error message on the first conflict found.

B<ArgsCount>: 1

=over 4

=item $modules: (array ref) (R)

The list of module names to check.

=back

B<Return>: (nothing)

=cut

sub _CheckModuleActivationConflicts {
  my ($modules) = @_;
  my %installed = map { $_ => 1 } @$modules;
  foreach my $module (@$modules) {
    my $module_info = GetModuleInfo($module);
    my $dependencies = $module_info->{'dependencies'} || {};
    foreach my $dependency_type (qw(services volumes)) {
      foreach my $dependency_line (@{$dependencies->{$dependency_type} || []}) {
        my $constraint = ParseDependencies($dependency_line);
        next if !%$constraint
          || 'CONFLICTS' ne $constraint->{'constraint'}
          || !_ModuleDependencyApplies($module, $constraint);
        foreach my $candidate (@{$constraint->{'dependencies'}}) {
          if ($installed{$candidate->{'module'}}
              && _ModuleDependencyTargetMatches($candidate, $candidate->{'module'}, \%installed, $dependency_type)) {
            my $conflict_module = $candidate->{'module'};
            my $conflict_element = $candidate->{'element'};
            die "ERROR: Module '$module' conflicts with module/service '$conflict_module'"
              . ($conflict_element ? " '$conflict_element'" : '') . ".\n";
          }
        }
      }
    }
  }
}


=pod

=head2 _GetModuleActivationPlan

B<Description>: Computes the activation plan for the given root modules:
resolves required modules (see _ResolveModuleActivation()) and checks for
conflicts (see _CheckModuleActivationConflicts()).

B<ArgsCount>: 1

=over 4

=item $roots: (array ref) (R)

The list of root module names to activate.

=back

B<Return>: (hash ref)

The activation state with "enabled", "installed", "planned", "new_install" and
"order" entries. The "order" list gives the modules to activate in dependency
order.

=cut

sub _GetModuleActivationPlan {
  my ($roots) = @_;
  my $installed_config = GetModulesConfig();
  my %installed = map { $_ => 1 } keys(%$installed_config);
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  my $state = {
    'enabled' => {%enabled},
    'installed' => {%installed},
    'planned' => {},
    'visiting' => {},
    'requirements_checked' => {},
    'new_install' => {},
    'order' => [],
  };
  foreach my $module (@$roots) {
    _ResolveModuleActivation($module, $state);
  }
  my %final_modules = %{$state->{'enabled'}};
  _CheckModuleActivationConflicts([sort keys(%final_modules)]);
  return $state;
}


=pod

=head2 _ActivateModulePlan

B<Description>: Applies an activation plan: saves module configuration (with
status "enabled" and, for new installs, module version), sets up environment
of new modules, builds missing containers, applies service overrides, then
applies local and container "enable" (and "init" for new modules) hooks in
backend mode. On failure, restores previous module configurations and
regenerates files.

B<ArgsCount>: 1

=over 4

=item $plan: (hash ref) (R)

The activation plan as returned by _GetModuleActivationPlan(), with an
additional "enabled_before" entry (mapping of previously enabled modules).

=back

B<Return>: (nothing)

=cut

sub _ActivateModulePlan {
  my ($plan) = @_;
  my @modules = @{$plan->{'order'}};
  return if !@modules;
  my $context = PrepareOperations();
  $context->{'operation_mode'} = 'backend';
  my @new_modules = grep { $plan->{'new_install'}->{$_} } @modules;
  my @enabled_modules = grep { !$plan->{'enabled_before'}->{$_} } @modules;
  my %old_config;
  foreach my $module (@enabled_modules) {
    my $config = GetModuleConf($module);
    $old_config{$module} = $config && %$config ? {%$config} : undef;
  }

  $context->{'module'} = \@enabled_modules;
  $context->{'local_hooks'} = {
    'enable' => {
      'modules' => \@enabled_modules,
      'revert' => 'disable',
      'order' => 2,
    },
  };
  if (@new_modules) {
    $context->{'local_hooks'}->{'init'} = {
      'modules' => \@new_modules,
      'revert' => 'uninstall',
      'order' => 1,
    };
  }
  $context->{'container_hooks'} = {
    'enable' => {
      'modules' => \@enabled_modules,
      'revert' => 'disable',
      'related' => 1,
    },
  };

  eval {
    foreach my $module (@enabled_modules) {
      my $module_config = GetModuleConf($module);
      $module_config->{'status'} = 'enabled';
      if ($plan->{'new_install'}->{$module}) {
        $module_config->{'version'} = GetModuleInfo($module)->{'version'};
      }
      SetModuleConf($module, $module_config);
    }
    SetupGenoringEnvironment(undef, $_) for @new_modules;

    if (!exists($g_flags->{'quiet-build'})) {
      BuildMissingContainers();
    }
    PerformLocalOperations($context);
    GenerateDockerComposeFile();
    PerformContainerOperations($context);
  };
  $context->{'failed'} = $@ if $@;

  CleanupOperations($context);
  if ($context->{'failed'}) {
    foreach my $module (@enabled_modules) {
      eval {
        if (defined($old_config{$module})) {
          SetModuleConf($module, $old_config{$module});
        }
        else {
          RemoveModuleConf($module);
        }
      };
      warn "WARNING: $@\n" if $@;
    }
    eval {
      GenerateDockerComposeFile();
    };
    warn "WARNING: $@\n" if $@;
  }
  EndOperations($context);
}


=pod

=head2 InstallModule

B<Description>: Installs and enables the given module.

B<ArgsCount>: 1-n

=over 4

=item @requested_modules: (list of strings) (R)

One or more module names. Required modules are included in the same operation.

=back

B<Return>: (nothing)

=cut

sub InstallModule {
  my (@requested_modules) = @_;
  die "ERROR: InstallModule: Missing module name!\n" if !@requested_modules;
  my %seen;
  @requested_modules = grep { defined($_) && length($_) && !$seen{$_}++ } @requested_modules;

  my @to_install;
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  foreach my $module (@requested_modules) {
    die "ERROR: InstallModule: Module '$module' not found!\n" if !-d "$Genoring::MODULES_DIR/$module";
    if ($enabled{$module}) {
      warn "WARNING: InstallModule: Module '$module' already enabled!\n";
      next;
    }
    push(@to_install, $module);
  }
  return if !@to_install;

  my $plan = _GetModuleActivationPlan(\@to_install);
  $plan->{'enabled_before'} = \%enabled;
  my %requested = map { $_ => 1 } @to_install;
  my @additional = grep { !$requested{$_} } @{$plan->{'order'}};
  if (@additional && !Confirm(
      "Installing these modules also requires enabling the following modules:\n- "
        . join("\n- ", @additional) . "\nContinue?"
    )) {
    print "Operation canceled!\n";
    return;
  }
  _ActivateModulePlan($plan);
}


=pod

=head2 EnableModule

B<Description>: Enables the given installed module and its required modules.

B<ArgsCount>: 1-n

=over 4

=item @modules: (list of strings) (R)

One or more installed module names. Required modules are activated in the same
operation after confirmation.

=back

B<Return>: (nothing)

=cut

sub EnableModule {
  my (@modules) = @_;
  die "ERROR: EnableModule: Missing module name!\n" if !@modules;
  my %seen;
  @modules = grep { defined($_) && length($_) && !$seen{$_}++ } @modules;
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  foreach my $module (@modules) {
    die "ERROR: EnableModule: Module '$module' not found!\n" if !-d "$Genoring::MODULES_DIR/$module";
    die "ERROR: EnableModule: Module '$module' already enabled!\n" if $enabled{$module};
    die "ERROR: EnableModule: Module '$module' not installed!\n" if !GetModuleConf($module)->{'status'};
  }

  my $plan = _GetModuleActivationPlan(\@modules);
  $plan->{'enabled_before'} = \%enabled;
  my %requested = map { $_ => 1 } @modules;
  my @additional = grep { !$requested{$_} } @{$plan->{'order'}};
  if (@additional && !Confirm(
      "Enabling these modules also requires enabling the following modules:\n- "
        . join("\n- ", @additional) . "\nContinue?"
    )) {
    print "Operation canceled!\n";
    return;
  }
  _ActivateModulePlan($plan);
}


=pod

=head2 _FindDependentModules

B<Description>: Finds, among installed modules, those that transitively
require (i.e. "REQUIRES" dependency) at least one of the given root modules
and would be left with an unsatisfied dependency. Depending on $uninstall,
only enabled or all installed modules are considered. Modules are ordered by
decreasing dependency depth, so that dependents appear before the modules they
depend on (i.e. suitable for a disable/uninstall order).

B<ArgsCount>: 1-2

=over 4

=item $roots: (array ref) (R)

The list of root module names to disable or uninstall.

=item $uninstall: (boolean) (U)

If TRUE, all installed modules are considered (uninstall case), otherwise only
enabled modules are (disable case).

=back

B<Return>: (list)

Two array refs: the ordered list of all affected modules (roots and
dependents, deepest dependents first) and the list of dependent modules only
(same order).

=cut

sub _FindDependentModules {
  my ($roots, $uninstall) = @_;
  my $config = GetModulesConfig();
  my %installed = map { $_ => 1 } keys(%$config);
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  my %removed = map { $_ => 1 } @$roots;
  my %depth = map { $_ => 0 } @$roots;
  my $changed = 1;
  while ($changed) {
    $changed = 0;
    foreach my $candidate (sort keys(%installed)) {
      next if $removed{$candidate} || (!$uninstall && !$enabled{$candidate});
      my $module_info = GetModuleInfo($candidate);
      my $dependencies = $module_info->{'dependencies'} || {};
      DEPENDENCY_TYPES:
      foreach my $dependency_type (qw(services volumes)) {
        foreach my $line (@{$dependencies->{$dependency_type} || []}) {
          my $constraint = ParseDependencies($line);
          next if !%$constraint
            || 'REQUIRES' ne $constraint->{'constraint'}
            || !_ModuleDependencyApplies($candidate, $constraint);
          my ($uses_removed, $uses_remaining) = (0, 0);
          foreach my $dependency (@{$constraint->{'dependencies'}}) {
            my $dependency_module = $dependency->{'module'};
            next if !$installed{$dependency_module};
            next if !$uninstall && !$enabled{$dependency_module};
            next if !_ModuleDependencyTargetMatches($dependency, $dependency_module, \%installed, $dependency_type);
            if ($removed{$dependency_module}) {
              $uses_removed = 1;
            }
            elsif ($uninstall ? $installed{$dependency_module} : $enabled{$dependency_module}) {
              $uses_remaining = 1;
            }
          }
          if ($uses_removed && !$uses_remaining) {
            my $parent_depth = 0;
            foreach my $dependency (@{$constraint->{'dependencies'}}) {
              $parent_depth = $depth{$dependency->{'module'}}
                if $removed{$dependency->{'module'}} && ($depth{$dependency->{'module'}} || 0) > $parent_depth;
            }
            $removed{$candidate} = 1;
            $depth{$candidate} = $parent_depth + 1;
            $changed = 1;
            last DEPENDENCY_TYPES;
          }
        }
      }
    }
  }
  my %roots = map { $_ => 1 } @$roots;
  my @ordered = sort { $depth{$b} <=> $depth{$a} || $a cmp $b } keys(%removed);
  my @dependents = grep { !$roots{$_} } @ordered;
  return (\@ordered, \@dependents);
}


=pod

=head2 _DisableModuleSet

B<Description>: Disables (or uninstalls if $uninstall is TRUE) the given
module and all its dependents (see _FindDependentModules()), after user
confirmation in interactive mode. Applies local and container "disable" (and
"uninstall") hooks in backend mode, removes module environment files on
uninstall, and restores previous module configurations on failure.

B<ArgsCount>: 1-3

=over 4

=item $module: (string) (R)

The module name.

=item $non_interactive: (boolean) (U)

If TRUE, no confirmation is asked.

=item $uninstall: (boolean) (U)

If TRUE, the modules are uninstalled instead of just disabled.

=back

B<Return>: (nothing)

=cut

sub _DisableModuleSet {
  my ($module, $non_interactive, $uninstall) = @_;
  my ($ordered_modules, $dependents) = _FindDependentModules([$module], $uninstall);
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  if (!$non_interactive && ($enabled{$module} || @$dependents)) {
    my $message = $uninstall
      ? "This action removes data files used or generated by module '$module'. Are you sure you want to UNINSTALL it?"
      : "Are you sure you want to disable module '$module'?";
    if (@$dependents) {
      my $action = $uninstall ? 'uninstalled' : 'disabled';
      $message .= "\nThe following dependent modules will also be $action:\n- "
        . join("\n- ", @$dependents);
    }
    if (!Confirm($message)) {
      print "Operation canceled!\n";
      return;
    }
  }

  my $enabled = \%enabled;
  my $context = PrepareOperations();
  $context->{'operation_mode'} = 'backend';
  my %old_config;
  foreach my $target (@$ordered_modules) {
    my $config = GetModuleConf($target);
    $old_config{$target} = $config && %$config ? {%$config} : undef;
  }
  my @affected_enabled = grep { $enabled->{$_} } @$ordered_modules;
  $context->{'module'} = \@affected_enabled;
  $context->{'local_hooks'} = {
    'disable' => {
      'modules' => \@affected_enabled,
      'revert' => 'enable',
      'order' => 1,
    },
  };
  $context->{'container_hooks'} = {
    'disable' => {
      'modules' => \@affected_enabled,
      'revert' => 'enable',
      'related' => 1,
      'order' => 1,
    },
  };
  if ($uninstall) {
    $context->{'local_hooks'}->{'uninstall'} = {
      'modules' => $ordered_modules,
      'order' => 2,
    };
    $context->{'container_hooks'}->{'uninstall'} = {
      'modules' => $ordered_modules,
      'related' => 1,
      'order' => 2,
    };
  }

  eval {
    foreach my $target (@$ordered_modules) {
      if ($uninstall) {
        RemoveModuleConf($target);
      }
      elsif ($enabled->{$target}) {
        my $module_config = GetModuleConf($target);
        $module_config->{'status'} = 'disabled';
        SetModuleConf($target, $module_config);
      }
    }
    GenerateDockerComposeFile();
    PerformContainerOperations($context);
    PerformLocalOperations($context);
  };
  $context->{'failed'} = $@ if $@;
  CleanupOperations($context);
  if ($context->{'failed'}) {
    foreach my $target (@$ordered_modules) {
      eval {
        if (defined($old_config{$target})) {
          SetModuleConf($target, $old_config{$target});
        }
        else {
          RemoveModuleConf($target);
        }
      };
      warn "WARNING: $@\n" if $@;
    }
    eval {
      GenerateDockerComposeFile();
    };
    warn "WARNING: $@\n" if $@;
  }
  elsif ($uninstall && !$g_flags->{'preserve-env'}) {
    RemoveEnvFiles($_) for @$ordered_modules;
  }
  EndOperations($context);
}


=pod

=head2 DisableModule

B<Description>: Disables the given module.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

The module name.

=item $non_interactive: (boolean) (O)

If 1 (TRUE), no confirmation is asked before disabling.

=back

B<Return>: (nothing)

=cut

sub DisableModule {
  my ($module, $non_interactive) = @_;
  die "ERROR: DisableModule: Missing module name!\n" if !$module;
  if (!-d "$Genoring::MODULES_DIR/$module") {
    warn "WARNING: DisableModule: Module '$module' not found!\n";
  }
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  warn "WARNING: DisableModule: Module '$module' already disabled! Will retry to disable it.\n" if !$enabled{$module};
  _DisableModuleSet($module, $non_interactive, 0);
}


=pod

=head2 UninstallModule

B<Description>: Disables and uninstalls the given GenoRing module.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

The module to disable and uninstall.

=item $non_interactive: (boolean) (O)

If 1 (TRUE), no confirmation is asked before uninstalling.

=back

B<Return>: (nothing)

=cut

sub UninstallModule {
  my ($module, $non_interactive) = @_;

  if (!$module) {
    # Die on logic error.
    die "ERROR: UninstallModule: Missing module name!\n";
  }

  if (!-d "$Genoring::MODULES_DIR/$module" && !GetModuleConf($module)->{'status'}) {
    die "ERROR: UninstallModule: Module '$module' not found or not installed!\n";
  }
  if (!GetModuleConf($module)->{'status'}) {
    warn "WARNING: UninstallModule: Module '$module' already uninstalled! Will retry to uninstall it.\n";
  }
  _DisableModuleSet($module, $non_interactive, 1);
}


=pod

=head2 ListAlternatives

B<Description>: Lists module alternatives.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module of interest.

=back

B<Return>: (nothing)

=cut

sub ListAlternatives {
  my ($module) = @_;

  if (!$module) {
    # Die on logic error.
    die "ERROR: ListAlternatives: Missing module name!\n";
  }

  my $alternatives = GetModuleAlternatives($module);
  if (%$alternatives) {
    print "Alternatives for module '$module':\n";
    foreach my $alternative_name (sort keys(%$alternatives)) {
      my $alternative = $alternatives->{$alternative_name};
      print "- $alternative_name:\n";
      my $changes = _GetAlternativeChanges($alternative);
      if (%{$changes->{'substitute'}}) {
        foreach my $substituted (keys(%{$changes->{'substitute'}})) {
          print "    - service '$substituted' is replaced by service '" . $changes->{'substitute'}->{$substituted} . "'\n";
        }
      }
      if (@{$changes->{'add'}}) {
        foreach my $added (@{$changes->{'add'}}) {
          print "    - new service '$added' is added\n";
        }
      }
      if (@{$changes->{'remove'}}) {
        foreach my $removed (@{$changes->{'remove'}}) {
          print "    - service '$removed' is removed\n";
        }
      }
    }
  }
  else {
    print "No alternatives for module '$module'.\n";
  }
}


=pod

=head2 EnableAlternative

B<Description>: Enables a module alternative.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module of interest.

=item $alternative_name: (string) (R)

The alternative to enable.

=back

B<Return>: (nothing)

=cut

sub EnableAlternative {
  my ($module, $alternative_name) = @_;

  if (!$module) {
    # Die on logic error.
    die "ERROR: EnableAlternative: Missing module name!\n";
  }
  if (!-d "$Genoring::MODULES_DIR/$module") {
    die "ERROR: EnableAlternative: Module '$module' not found!\n";
  }
  my $alternatives = GetModuleAlternatives($module);
  if (!defined($alternative_name)) {
    die "ERROR: No alternative name provided for module '$module'. You must provide the name of the alternative to enable.\n";
  }
  elsif ($alternatives->{$alternative_name}) {
    my $changes = _GetAlternativeChanges($alternatives->{$alternative_name});
    my @missing_services;
    foreach my $old_service (keys(%{$changes->{'substitute'}}), @{$changes->{'remove'}}) {
      if (!-f "$Genoring::MODULES_DIR/$module/services/$old_service.yml") {
        push(@missing_services, $old_service);
      }
    }
    foreach my $new_service (values(%{$changes->{'substitute'}}), @{$changes->{'add'}}) {
      if (!-f "$Genoring::MODULES_DIR/$module/services/alt/$new_service.yml") {
        push(@missing_services, $new_service);
      }
    }
    if (@missing_services) {
      my %seen;
      @missing_services = grep { !$seen{$_}++ } @missing_services;
      die "ERROR: Cannot enable alternative '$alternative_name' on module '$module': some service definitions are missing (services: " . join(', ', @missing_services) . ").\n";
    }

    _ChangeAlternative($module, $alternative_name);
  }
  else {
    die "ERROR: alternative '$alternative_name' not found for module '$module'.\n";
  }
}


=pod

=head2 DisableAlternative

B<Description>: Disables a module alternative.

B<ArgsCount>: 2

=over 4

=item $module: (string) (R)

The module of interest.

=item $alternative_name: (string) (R)

The alternative to disable.

=back

B<Return>: (nothing)

=cut

sub DisableAlternative {
  my ($module, $alternative_name) = @_;
  if (!$module) {
    die "ERROR: DisableAlternative: Missing module name!\n";
  }
  my $alternatives = GetModuleAlternatives($module);
  if (!defined($alternative_name)) {
    die "ERROR: No alternative name provided for module '$module'. You must provide the name of the alternative to disable.\n";
  }
  elsif ($alternatives->{$alternative_name}) {
    _GetAlternativeChanges($alternatives->{$alternative_name});
    my $module_config = GetModuleConf($module);
    if (!$module_config->{'alternative'} || ($module_config->{'alternative'} ne $alternative_name)) {
      die "ERROR: Cannot disable alternative '$alternative_name' on module '$module': it is not currently enabled.\n";
    }
    _ChangeAlternative($module, undef);
  }
  else {
    die "ERROR: alternative '$alternative_name' not found for module '$module'.\n";
  }
}


=pod

=head2 _GetAlternativeChanges

B<Description>: Extracts and validates the service changes of an alternative
service definition: the "substitute" mapping and the "add"/"remove" lists.
Dies if the definition structure is invalid.

B<ArgsCount>: 1

=over 4

=item $alternative: (hash ref) (R)

The alternative service definition.

=back

B<Return>: (hash ref)

A hash ref with "substitute", "add" and "remove" entries.

=cut

sub _GetAlternativeChanges {
  my ($alternative) = @_;

  my $substitute = $alternative->{'substitute'} || $alternative->{'substitue'} || {};
  my $add = $alternative->{'add'} || [];
  my $remove = $alternative->{'remove'} || [];
  if (('HASH' ne ref($substitute)) || ('ARRAY' ne ref($add)) || ('ARRAY' ne ref($remove))) {
    die "ERROR: Invalid alternative service definition: 'substitute' must be a mapping and 'add'/'remove' must be lists.\n";
  }

  return {
    'substitute' => $substitute,
    'add' => $add,
    'remove' => $remove,
  };
}


=pod

=head2 _AlternativeServiceSet

B<Description>: Returns the set of services of the given module for the given
alternative (or the default service set if no alternative name is provided).

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

The module name.

=item $alternative_name: (string) (U)

The alternative name. If not set, the default services are used.

=back

B<Return>: (hash ref)

A mapping of service names (as keys) to TRUE values.

=cut

sub _AlternativeServiceSet {
  my ($module, $alternative_name) = @_;
  my %services = map { $_ => 1 } @{GetModuleServices($module, undef, $alternative_name)};
  return \%services;
}


=pod

=head2 _ApplyAlternativeServiceHooks

B<Description>: Applies the given container hook to the given service set of
the given module. Starts GenoRing in the operation mode of the given context
first. Dies with a detailed error message on hook failures.

B<ArgsCount>: 4

=over 4

=item $context: (hash ref) (R)

An operation context as returned by PrepareOperations().

=item $hook: (string) (R)

The container hook name (e.g. "enable" or "disable").

=item $module: (string) (R)

The module name.

=item $services: (array ref) (R)

The list of service names the hook applies to.

=back

B<Return>: (nothing)

=cut

sub _ApplyAlternativeServiceHooks {
  my ($context, $hook, $module, $services) = @_;
  return if !@$services;

  StartGenoring($context->{'operation_mode'});
  my $errors = ApplyContainerHooks($hook, $module, 1, '', $services);
  if (%$errors) {
    die "ERROR: Failed to apply '$hook' service hooks for module '$module': "
      . join("\n", map { $_ . ': ' . $errors->{$_} } sort keys(%$errors)) . "\n";
  }
}


=pod

=head2 _ChangeAlternative

B<Description>: Switches the given module to the given service alternative
(or removes it if no alternative name is provided): disables container hooks
of removed services, updates module configuration, applies service overrides
and regenerates the Docker Compose file, then enables container hooks of added
services. On failure, rolls back configuration, files and hooks as far as
possible and reports rollback errors.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

The module name.

=item $new_alternative: (string) (U)

The alternative name to enable. If not set, the current alternative is
removed.

=back

B<Return>: (nothing)

=cut

sub _ChangeAlternative {
  my ($module, $new_alternative) = @_;
  my $module_config = GetModuleConf($module);
  my $old_alternative = $module_config->{'alternative'};

  if (defined($old_alternative) && defined($new_alternative) && ($old_alternative eq $new_alternative)) {
    warn "WARNING: Alternative '$new_alternative' is already enabled for module '$module'.\n";
    return;
  }

  my $old_services = _AlternativeServiceSet($module, $old_alternative);
  my $new_services = _AlternativeServiceSet($module, $new_alternative);
  my @removed_services = sort grep { !$new_services->{$_} } keys(%$old_services);
  my @added_services = sort grep { !$old_services->{$_} } keys(%$new_services);
  my %enabled_modules = map { $_ => 1 } @{GetModules(1)};
  my $module_is_enabled = $enabled_modules{$module};

  my $context = PrepareOperations();
  $context->{'module'} = $module;
  $context->{'local_hooks'} = {};
  $context->{'container_hooks'} = {};
  my $disable_hooks_attempted = 0;
  my $enable_hooks_attempted = 0;
  my $configuration_changed = 0;

  eval {
    # Refresh the generated file before using the current service set.
    GenerateDockerComposeFile();
    if ($module_is_enabled && @removed_services) {
      $disable_hooks_attempted = 1;
      _ApplyAlternativeServiceHooks($context, 'disable', $module, \@removed_services);
    }

    my %new_config = %$module_config;
    if (defined($new_alternative)) {
      $new_config{'alternative'} = $new_alternative;
    }
    else {
      delete($new_config{'alternative'});
    }
    SetModuleConf($module, \%new_config);
    $configuration_changed = 1;
    GenerateDockerComposeFile();

    if ($module_is_enabled && @added_services) {
      $enable_hooks_attempted = 1;
      _ApplyAlternativeServiceHooks($context, 'enable', $module, \@added_services);
    }
  };

  if ($@) {
    my $failure = $@;
    my @rollback_errors;

    if ($enable_hooks_attempted && $configuration_changed) {
      eval {
        my %new_config = %$module_config;
        if (defined($new_alternative)) {
          $new_config{'alternative'} = $new_alternative;
        }
        else {
          delete($new_config{'alternative'});
        }
        SetModuleConf($module, \%new_config);
        GenerateDockerComposeFile();
        _ApplyAlternativeServiceHooks($context, 'disable', $module, \@added_services);
      };
      push(@rollback_errors, $@) if $@;
    }

    eval {
      my %old_config = %$module_config;
      if (defined($old_alternative)) {
        $old_config{'alternative'} = $old_alternative;
      }
      else {
        delete($old_config{'alternative'});
      }
      SetModuleConf($module, \%old_config);
      GenerateDockerComposeFile();
    };
    push(@rollback_errors, $@) if $@;

    if ($module_is_enabled && $disable_hooks_attempted) {
      eval {
        _ApplyAlternativeServiceHooks($context, 'enable', $module, \@removed_services);
      };
      push(@rollback_errors, $@) if $@;
    }

    $context->{'failed'} = $failure;
    $context->{'failed'} .= "\nRollback errors:\n" . join("\n", @rollback_errors) if @rollback_errors;
    eval { CleanupOperations($context); };
    push(@rollback_errors, $@) if $@;
    eval { EndOperations($context); };
    push(@rollback_errors, $@) if $@;
    die "ERROR: Failed to change alternative for module '$module'.\n"
      . $failure
      . (@rollback_errors ? "\nRollback errors:\n" . join("\n", @rollback_errors) : '');
  }

  CleanupOperations($context);
  EndOperations($context);
}


=pod

=head2 _ReadExtraHosts

B<Description>: Reads the extra hosts file into a hash of host names to IPs.
Legacy formats (YAML lists of mappings or of "host:ip" strings) are also
supported.

B<ArgsCount>: 0

B<Return>: (hash ref)

Keys are host (service) names and values are their IPs. The hash is empty if
the extra hosts file does not exist.

=cut

sub _ReadExtraHosts {
  my %extra_hosts;
  return \%extra_hosts if !-f $Genoring::EXTRA_HOSTS;

  my $yaml = ReadYaml($Genoring::EXTRA_HOSTS);
  my @items = ('ARRAY' eq ref($yaml)) ? @$yaml : ();
  while (@items) {
    my $item = shift(@items);
    if ('HASH' eq ref($item)) {
      @extra_hosts{keys(%$item)} = values(%$item);
    }
    elsif ('ARRAY' eq ref($item)) {
      unshift(@items, @$item);
    }
    elsif (defined($item) && ($item =~ m/^\s*([^:\s]+)\s*:\s*(.+?)\s*$/)) {
      $extra_hosts{$1} = $2;
    }
  }
  return \%extra_hosts;
}


=pod

=head2 _WriteExtraHosts

B<Description>: Writes the extra hosts file as a YAML mapping of host names to
IPs. The file is removed if there are no extra hosts.

B<ArgsCount>: 1

=over 4

=item $extra_hosts: (hash ref) (R)

Keys are host (service) names and values are their IPs.

=back

B<Return>: (nothing)

=cut

sub _WriteExtraHosts {
  my ($extra_hosts) = @_;
  if (%$extra_hosts) {
    WriteYaml($Genoring::EXTRA_HOSTS, $extra_hosts, "");
  }
  elsif (-e $Genoring::EXTRA_HOSTS) {
    unlink($Genoring::EXTRA_HOSTS)
      or die "ERROR: Failed to remove extra hosts file '$Genoring::EXTRA_HOSTS'!\n$!\n";
  }
}


=pod

=head2 ToExternalService

B<Description>: Turns a docker service into a local service.

B<ArgsCount>: 2

=over 4

=item $service: (string) (R)

The service name.

=item $ip: (string) (R)

The IP running the service. The keywords "host", "host-gateway" and
"localhost" (case insensitive) can be used instead to designate the Docker
host: they are stored as "host-gateway", which Docker resolves to the host IP
on its default bridge network (i.e. "docker0") when containers start.
Loopback addresses (127.x.x.x and ::1), which would otherwise designate each
container itself, are also replaced by "host-gateway" with a warning.

=back

B<Return>: (nothing)

=cut

sub ToExternalService {
  my ($service, $ip) = @_;
  if (!$service) {
    die "ERROR: Turn docker service into local service: no service name provided!\n";
  }
  # Docker host keywords.
  if ($ip && ($ip =~ m/^\s*(?:host(?:-gateway)?|localhost)\s*$/i)) {
    $ip = 'host-gateway';
  }
  # Loopback addresses would designate each container itself: assume the Docker
  # host was meant.
  elsif ($ip && ($ip =~ m/^\s*(?:127(?:\.\d{1,3}){3}|::1|0:0:0:0:0:0:0:1)\s*$/)) {
    warn "WARNING: Loopback address '$ip' would designate each container itself. Using the Docker host instead ('host-gateway').\n";
    $ip = 'host-gateway';
  }
  if ($ip && ('host-gateway' eq $ip)) {
    print "NOTE: '$service' will be resolved to the Docker host IP on its default bridge network (i.e. 'docker0', usually 172.17.0.1) by the other containers. The host service must listen on that interface and not only on 127.0.0.1.\n";
  }
  if (!$ip
    || (($ip ne 'host-gateway') && ($ip !~ m/
      (
        # IP v4.
        (^(?:(?:[0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.){3}(?:[0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])$)
        # IP v6.
        | (^
            (?:
              # One of those syntaxes:
              (?:(?:[0-9a-f]{1,4}:){7}(?:[0-9a-f]{1,4}|:))
              | (?:(?:[0-9a-f]{1,4}:){6}(?::[0-9a-f]{1,4}|(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3})|:))
              | (?:(?:[0-9a-f]{1,4}:){5}(?:(?:(?::[0-9a-f]{1,4}){1,2})|:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3})|:))
              | (?:(?:[0-9a-f]{1,4}:){4}(?:(?:(?::[0-9a-f]{1,4}){1,3})|(?:(?::[0-9a-f]{1,4})?:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}))|:))
              | (?:(?:[0-9a-f]{1,4}:){3}(?:(?:(?::[0-9a-f]{1,4}){1,4})|(?:(?::[0-9a-f]{1,4}){0,2}:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}))|:))
              | (?:(?:[0-9a-f]{1,4}:){2}(?:(?:(?::[0-9a-f]{1,4}){1,5})|(?:(?::[0-9a-f]{1,4}){0,3}:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}))|:))
              | (?:(?:[0-9a-f]{1,4}:){1}(?:(?:(?::[0-9a-f]{1,4}){1,6})|(?:(?::[0-9a-f]{1,4}){0,4}:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}))|:))
              | (?::(?:(?:(?::[0-9a-f]{1,4}){1,7})|(?:(?::[0-9a-f]{1,4}){0,5}:(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}))|:))
            )
            # Optional zone index.
            (?:%.+)?
          $)
      )
    /ix))
  ) {
    die "ERROR: Turn docker service into local service: no valid replacing IP or host keyword ('host' or 'host-gateway') provided!\n";
  }
  my $services = GetServices();
  if (!$services->{$service}) {
    die "ERROR: Turn docker service into local service: the given service does not exist or is not enabled!\n";
  }
  my $module = $services->{$service};

  my $module_config = GetModuleConf($module);
  $module_config->{'external_services'} ||= {};
  $module_config->{'external_services'}->{$service} = $ip;
  SetModuleConf($module, $module_config);

  # Add replacing host to "extra_hosts".
  # @todo "$service" should use the COMPOSE_PROJECT_NAME.
  my $extra_hosts = _ReadExtraHosts();
  $extra_hosts->{$service} = $ip;
  _WriteExtraHosts($extra_hosts);
  GenerateDockerComposeFile();
}


=pod

=head2 ToGenoringService

B<Description>: Turns back a local service into a docker service.

B<ArgsCount>: 1-2

=over 4

=item $service: (string) (R)

The service name.

=item $alternative_name: (string) (O)

The service alternative to enable if needed.

=back

B<Return>: (nothing)

=cut

sub ToGenoringService {
  my ($service, $alternative_name) = @_;
  if (!$service) {
    die "ERROR: Turn back local service into docker service: no service name provided!\n";
  }

  my $module;
  foreach my $candidate (@{GetModules(1)}) {
    my $module_conf = GetModuleConf($candidate);
    if ($module_conf->{'external_services'} && exists($module_conf->{'external_services'}->{$service})) {
      $module = $candidate;
      last;
    }
  }
  if (!$module) {
    die "ERROR: Turn back local service into docker service: the given service is not marked as external in the instance config!\n";
  }

  my $module_config = GetModuleConf($module);
  delete($module_config->{'external_services'}->{$service});
  if (!keys(%{$module_config->{'external_services'} || {}})) {
    delete($module_config->{'external_services'});
  }
  SetModuleConf($module, $module_config);

  if (-f $Genoring::EXTRA_HOSTS) {
    my $extra_hosts = _ReadExtraHosts();
    delete($extra_hosts->{$service});
    _WriteExtraHosts($extra_hosts);
  }

  if ($alternative_name) {
    EnableAlternative($module, $alternative_name);
  }

  GenerateDockerComposeFile();
}


=pod

=head2 WriteBackupManifest

B<Description>: Writes a backup manifest file in the given backup directory.

B<ArgsCount>: 2-6

=over 4

=item $backupdir: (string) (R)

The backup directory where the manifest will be written.

=item $backup_name: (string) (R)

The name of the backup.

=item $archive_name: (string) (O)

The name of the archive file containing the backup volumes.

=item $volumes: (arrayref) (O)

An array reference containing the names of the volumes included in the backup.

=item $modules: (arrayref) (O)

An array reference containing the names of the modules included in the backup.

=item $extra: (hashref) (O)

A hash reference containing extra information to include in the manifest.

=back

B<Return>: (hashref) The manifest data structure.

=cut

sub WriteBackupManifest {
  my ($backupdir, $backup_name, $archive_name, $volumes, $modules, $extra) = @_;
  my $manifest = {
    'backup_name' => $backup_name,
    'archive' => $archive_name || 'genoring-volumes.tar.gz',
    'date' => localtime->strftime('%Y-%m-%d %H:%M:%S %z'),
    'timestamp' => time(),
    'genoring_version' => $Genoring::GENORING_VERSION,
    'modules' => [sort map { $_ || () } (@{$modules || []})],
    'volumes' => [sort map { $_ || () } (@{$volumes || []})],
    'active_modules' => [sort map { $_ || () } (@{$modules || []})],
    'module_versions' => {},
    'config_dir' => 'config',
    'created_by' => 'genoring',
  };

  foreach my $module (@{$modules || []}) {
    next if !$module;
    my $module_config = GetModuleConf($module);
    my $module_info = GetModuleInfo($module);
    my $module_version = $module_config->{'version'} || $module_info->{'version'};
    if ($module_version) {
      $manifest->{'module_versions'}->{$module} = $module_version;
    }
  }
  if ('HASH' eq ref($extra)) {
    foreach my $key (keys(%$extra)) {
      $manifest->{$key} = $extra->{$key};
    }
  }

  my $manifest_path = File::Spec->catfile($backupdir, 'manifest.yml');
  WriteYaml($manifest_path, $manifest, "# GenoRing backup manifest\n");
  return $manifest;
}


=pod

=head2 ReadBackupManifest

B<Description>: Reads a backup manifest file from the given backup directory.

B<ArgsCount>: 1

=over 4

=item $backupdir: (string) (R)

The backup directory where the manifest is located.

=back

B<Return>: (hashref) The manifest data structure, or an empty hashref if the manifest is not found or invalid.

=cut

sub ReadBackupManifest {
  my ($backupdir) = @_;
  my $manifest_path = File::Spec->catfile($backupdir, 'manifest.yml');
  if (!-f $manifest_path) {
    return {};
  }

  my $yaml = ReadYaml($manifest_path);
  if ('ARRAY' eq ref($yaml) && @$yaml && ('HASH' eq ref($yaml->[0]))) {
    return $yaml->[0];
  }
  elsif ('HASH' eq ref($yaml)) {
    return $yaml;
  }
  return {};
}


=pod

=head2 ValidateBackupManifest

B<Description>: Validates a backup manifest file from the given backup directory
against the current GenoRing version and installed modules.

B<ArgsCount>: 2

=over 4

=item $backupdir: (string) (R)

The backup directory where the manifest is located.

=item $selected_modules: (arrayref) (R)

An array reference containing the names of the modules to consider to validate
the manifest. Only those modules will be checked.

=back

B<Return>: (hashref) The manifest data structure.

=cut

sub ValidateBackupManifest {
  my ($backupdir, $selected_modules) = @_;
  my $manifest = ReadBackupManifest($backupdir);
  if (!%{$manifest || {}}) {
    die "ERROR: Backup manifest not found in '$backupdir'.\n";
  }

  my $backup_version = $manifest->{'genoring_version'} || $manifest->{'version'} || '';
  if ($backup_version) {
    my $comparison = CompareVersions($Genoring::GENORING_VERSION, $backup_version);
    if ($comparison < 0) {
      die "ERROR: Backup manifest requires GenoRing version '$backup_version' but current version is '$Genoring::GENORING_VERSION'.\n";
    }
  }

  if ('HASH' eq ref($manifest->{'module_versions'})) {
    my %selected_module_set = $selected_modules ? map { $_ => 1 } @$selected_modules : ();
    foreach my $module (sort keys(%{$manifest->{'module_versions'}})) {
      next if $selected_modules && !$selected_module_set{$module};
      my $required_version = $manifest->{'module_versions'}->{$module};
      next if !$required_version;
      my $module_config = GetModuleConf($module);
      my $module_info = GetModuleInfo($module);
      my $available_version = $module_config->{'version'} || $module_info->{'version'};
      if (!$available_version) {
        die "ERROR: Backup manifest references module '$module' but it is not installed in the current instance.\n";
      }
      my $comparison = CompareVersions($available_version, $required_version);
      if ($comparison < 0) {
        die "ERROR: Module '$module' is installed at version '$available_version' but the backup was created with '$required_version'.\n";
      }
    }
  }

  return $manifest;
}


=pod

=head2 CreateVolumeArchive

B<Description>: Creates a backup archive of the specified Docker volumes and environment files.

B<ArgsCount>: 1-4

=over 4

=item $backupdir: (string) (R)

The directory where the backup archive will be created.

=item $archive_name: (string) (O)

The name of the backup archive file. Defaults to 'genoring-volumes.tar.gz' if not provided.

=item $volumes: (arrayref) (O)

An array reference containing the names of the Docker volumes to include in the backup.

=item $env_files: (arrayref) (O)

An array reference containing the paths of environment files to include in the
backup.

=back

B<Return>: (string) The path to the created backup archive.

=cut

sub CreateVolumeArchive {
  my ($backupdir, $archive_name, $volumes, $env_files) = @_;
  $archive_name ||= 'genoring-volumes.tar.gz';
  my $archive_path = File::Spec->catfile($backupdir, $archive_name);
  my $staging_dir = File::Spec->catdir($backupdir, '.archive-stage');
  my $absolute_backupdir = File::Spec->rel2abs($backupdir);
  my $remove_staging_command =
    "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
    . _ShellQuote("$absolute_backupdir:/backup")
    . " alpine rm -rf /backup/.archive-stage";

  if (-d $staging_dir) {
    Run(
      $remove_staging_command,
      "Failed to remove temporary archive directory '$staging_dir'.",
      1,
      0
    );
  }
  make_path($staging_dir);

  my $volumes_dir = File::Spec->catdir($staging_dir, 'volumes');
  make_path($volumes_dir);

  if (-d File::Spec->catdir($backupdir, 'config')) {
    CopyDirectory(File::Spec->catdir($backupdir, 'config'), File::Spec->catdir($staging_dir, 'config'));
  }

  if ($env_files && @$env_files) {
    my $env_dir = File::Spec->catdir($staging_dir, 'env');
    make_path($env_dir);
    foreach my $env_file (@$env_files) {
      my $target = File::Spec->catfile($env_dir, File::Basename::basename($env_file));
      if (!copy($env_file, $target)) {
        die "ERROR: Failed to include environment file '$env_file' in backup archive.\n$!\n";
      }
      my @metadata = stat($env_file);
      chmod($metadata[2] & 07777, $target) if @metadata;
      utime($metadata[8], $metadata[9], $target) if @metadata;
    }
  }

  my @volume_names = sort grep { $_ } map { $_ || () } (@{$volumes || []});
  foreach my $volume (@volume_names) {
    my $volume_dir = File::Spec->catdir($volumes_dir, $volume);
    make_path($volume_dir);
    my $storage = _GetBackupVolumeStorage($volume);
    my $source_path = '/source';
    my $source_mount;
    if ($storage && exists($storage->{'path'})) {
      die "ERROR: Exposed volume '$volume' is missing its mapped directory '$storage->{'path'}'.\n"
        if !-d $storage->{'path'};
      $source_mount = File::Spec->rel2abs($storage->{'path'}) . ':/source:ro';
    }
    elsif ($storage && exists($storage->{'volume'})) {
      $source_mount = $storage->{'volume'} . ':/source:ro';
      $source_path .= $storage->{'subdirectory'} || '';
    }
    else {
      $source_mount = GetVolumeName($volume) . ':/source:ro';
    }
    Run(
      "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
        . _ShellQuote($source_mount)
        . " -v "
        . _ShellQuote(File::Spec->rel2abs($volume_dir) . ':/dest')
        . " alpine sh -c "
        . _ShellQuote('cp -a "$1/." /dest/')
        . " sh "
        . _ShellQuote($source_path),
      "Failed to copy Docker volume '$volume' into backup archive.",
      1,
      0
    );
  }

  my $absolute_staging_dir = File::Spec->rel2abs($staging_dir);
  my $absolute_archive_path = File::Spec->rel2abs($archive_path);
  my $archive_uid = $>;
  my $archive_gid = $) + 0;
  my $tar_cmd =
    "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
    . _ShellQuote("$absolute_staging_dir:/source:ro")
    . " -v "
    . _ShellQuote(dirname($absolute_archive_path) . ':/destination')
    . " alpine sh -c "
    . _ShellQuote('tar --numeric-owner -czpf "$1" -C /source . && chown "$2:$3" "$1"')
    . " sh "
    . _ShellQuote('/destination/' . basename($absolute_archive_path))
    . " $archive_uid $archive_gid";
  Run($tar_cmd, "Failed to create backup archive '$archive_path'.", 1, 0);
  Run(
    $remove_staging_command,
    "Failed to remove temporary archive directory '$staging_dir'.",
    1,
    0
  );
  if (-d File::Spec->catdir($backupdir, 'config')) {
    remove_tree(File::Spec->catdir($backupdir, 'config'));
  }

  return $archive_path;
}


=pod

=head2 _GetBackupVolumeStorage

B<Description>: Tells where the data of a given volume is stored, for backup
and restore operations. Only "exposed" and "shared" volumes of enabled modules
that have a mapping are considered.

B<ArgsCount>: 1

=over 4

=item $volume: (string) (R)

The volume name.

=back

B<Return>: (hash ref|undef)

A hash with either a 'path' key (local directory of the exposed volume) or
'volume' and 'subdirectory' keys (Docker volume and sub-directory holding the
mapped path when volumes are not exposed). Returns undef (empty list in list
context) if the volume is not an exposed or shared mapped volume of an enabled
module: the Docker named volume should then be used.

=cut

sub _GetBackupVolumeStorage {
  my ($volume) = @_;
  foreach my $module (@{GetModules(1)}) {
    my $volume_info = GetModuleInfo($module)->{'volumes'}->{$volume};
    next if !$volume_info || ($volume_info->{'type'} || '') !~ m/^(?:exposed|shared)$/;
    my $mapping = $volume_info->{'mapping'} || next;
    $mapping =~ s~^volumes/~~;
    my $volumes_dir = $ENV{'GENORING_VOLUMES_DIR'} || $Genoring::VOLUMES_DIR;
    my $volume_path = File::Spec->catdir($volumes_dir, split(m~/~, $mapping));
    my $mapped_path = '${GENORING_VOLUMES_DIR}/' . $mapping;
    my ($mapped_volume, $subdirectory) = GetPathVolume($mapped_path);
    # Also test if the path exists for old versions of Docker not using the
    # volume definition.
    if ($mapped_volume && (!-e $volume_path)) {
      return {
        'volume' => $mapped_volume,
        'subdirectory' => $subdirectory || '',
      };
    }
    return {
      'path' => $volume_path,
    };
  }
  return;
}


=pod

=head2 RestoreEnvironmentFiles

B<Description>: Copies environment files from a restored backup directory into
the instance "env" directory, preserving their mode and timestamps and
restricting their permissions. Nothing is done if the source directory does
not exist. Dies if a file can not be read or copied.

B<ArgsCount>: 1-2

=over 4

=item $source_dir: (string) (R)

The directory containing the environment files to restore.

=item $selected_modules: (array ref) (O)

If set, only the environment files of the given modules (ie. files prefixed by
"<module>_") are restored. Otherwise, all the files are restored.

=back

B<Return>: (nothing)

=cut

sub RestoreEnvironmentFiles {
  my ($source_dir, $selected_modules) = @_;
  return if !-d $source_dir;

  make_path('env') unless -d 'env';
  RestrictPermissions('env', $Genoring::PRIVATE_DIR_MODE);
  my %selected_prefixes = $selected_modules ? map { $_ . '_' => 1 } @$selected_modules : ();
  opendir(my $env_dh, $source_dir)
    or die "ERROR: Failed to read restored environment files from '$source_dir'.\n$!\n";
  foreach my $env_file (grep { $_ ne '.' && $_ ne '..' } readdir($env_dh)) {
    next if $selected_modules && !grep { index($env_file, $_) == 0 } keys(%selected_prefixes);
    my $source = File::Spec->catfile($source_dir, $env_file);
    my $target = File::Spec->catfile('env', $env_file);
    copy($source, $target)
      or die "ERROR: Failed to restore environment file '$target'.\n$!\n";
    my @metadata = stat($source);
    chmod($metadata[2] & 07777, $target) if @metadata;
    utime($metadata[8], $metadata[9], $target) if @metadata;
    RestrictPermissions($target, $Genoring::PRIVATE_FILE_MODE);
  }
  closedir($env_dh);
}


=pod

=head2 RestoreVolumeArchive

B<Description>: Restores a backup archive created by CreateVolumeArchive(): the
archive is extracted in a temporary staging directory, then the volumes listed
in the manifest are copied back (into their exposed directories or their
Docker volumes), the archived config directory is restored in the backup
directory and the environment files are restored. Dies on failures.

B<ArgsCount>: 1-4

=over 4

=item $backupdir: (string) (R)

The backup directory containing the archive.

=item $archive_name: (string) (U)

The name of the archive file. Defaults to the manifest "archive" value or
'genoring-volumes.tar.gz'.

=item $manifest: (hash ref) (U)

The backup manifest (see ReadBackupManifest()). Its "volumes" list gives the
volumes to restore: without manifest, no volume is restored.

=item $selected_modules: (array ref) (O)

If set, only the volumes and environment files of the given modules are
restored, and the archived config directory is not restored (only its
environment files for these modules).

=back

B<Return>: (boolean)

1 if the archive was restored, 0 if the archive file was not found.

=cut

sub RestoreVolumeArchive {
  my ($backupdir, $archive_name, $manifest, $selected_modules) = @_;
  $archive_name ||= ($manifest && $manifest->{'archive'}) || 'genoring-volumes.tar.gz';
  my $archive_path = File::Spec->catfile($backupdir, $archive_name);
  if (!-f $archive_path) {
    return 0;
  }

  my $restore_dir = File::Spec->catdir($backupdir, '.restore-stage');
  my $absolute_backupdir = File::Spec->rel2abs($backupdir);
  my $remove_restore_command =
    "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
    . _ShellQuote("$absolute_backupdir:/backup")
    . " alpine rm -rf /backup/.restore-stage";
  if (-d $restore_dir) {
    Run(
      $remove_restore_command,
      "Failed to remove temporary restore directory '$restore_dir'.",
      1,
      0
    );
  }
  make_path($restore_dir);

  my $absolute_archive = abs_path($archive_path)
    or die "ERROR: Unable to resolve backup archive '$archive_path'.\n";
  my $absolute_restore_dir = abs_path($restore_dir)
    or die "ERROR: Unable to resolve restore staging directory '$restore_dir'.\n";
  my $restore_uid = $>;
  my $restore_gid = $) + 0;
  my $extract_command =
    "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
    . _ShellQuote("$absolute_archive:/archive.tar.gz:ro")
    . " -v "
    . _ShellQuote("$absolute_restore_dir:/restore")
    . " alpine sh -c "
    . _ShellQuote(
      'tar --numeric-owner -xzpf /archive.tar.gz -C /restore'
      . ' && for path in /restore/config /restore/env; do'
      . ' if [ -e "$path" ]; then chown -R "$1:$2" "$path"; fi;'
      . ' done'
    )
    . " sh $restore_uid $restore_gid";
  Run(
    $extract_command,
    "Failed to extract backup archive '$archive_path'.",
    1,
    0
  );

  my $volumes = $manifest->{'volumes'} || [];
  my %allowed_volumes;
  if ($selected_modules) {
    %allowed_volumes = map { $_ => 1 } @{GetBackupVolumes($selected_modules)};
  }
  foreach my $volume (@{$volumes}) {
    next if $selected_modules && !$allowed_volumes{$volume};
    my $storage = _GetBackupVolumeStorage($volume);
    my $destination_path = '/dest';
    my $destination_mount;
    if ($storage && exists($storage->{'path'})) {
      $destination_mount = $storage->{'path'} . ':/dest';
    }
    elsif ($storage && exists($storage->{'volume'})) {
      $destination_mount = $storage->{'volume'} . ':/dest';
      $destination_path .= $storage->{'subdirectory'} || '';
    }
    else {
      $destination_mount = GetVolumeName($volume) . ':/dest';
    }
    Run(
      "$Genoring::DOCKER_COMMAND run --rm -u 0 -v "
        . _ShellQuote($destination_mount)
        . " -v "
        . _ShellQuote("$absolute_restore_dir:/restore:ro")
        . " alpine sh -c "
        . _ShellQuote(
          'source="/restore/volumes/$1";'
          . ' if [ -d "$source" ]; then mkdir -p "$2"; cp -a "$source/." "$2/"; fi'
        )
        . " sh "
        . _ShellQuote($volume)
        . " "
        . _ShellQuote($destination_path),
      "Failed to restore Docker volume '$volume' from backup archive.",
      1,
      0
    );
  }

  if (-d File::Spec->catdir($restore_dir, 'config')) {
    my $archived_config_dir = File::Spec->catdir($restore_dir, 'config');
    if ($selected_modules) {
      RestoreEnvironmentFiles(File::Spec->catdir($archived_config_dir, 'env'), $selected_modules);
    }
    else {
      my $config_dir = File::Spec->catdir($backupdir, 'config');
      if (-d $config_dir) {
        remove_tree($config_dir);
      }
      CopyDirectory($archived_config_dir, $config_dir);
    }
  }
  if (-d File::Spec->catdir($restore_dir, 'env')) {
    RestoreEnvironmentFiles(File::Spec->catdir($restore_dir, 'env'), $selected_modules);
  }

  Run(
    $remove_restore_command,
    "Failed to remove temporary restore directory '$restore_dir'.",
    1,
    0
  );
  return 1;
}


=pod

=head2 NormalizeBackupModules

B<Description>: Validates and normalizes a module selection for backup and
restore operations. Dies if a module is not enabled or if the selection does
not contain any valid module name.

B<ArgsCount>: 0-1

=over 4

=item $module_selection: (string|array ref) (O)

A comma-separated list of module names or an array of module names.

=back

B<Return>: (array ref|undef)

The sorted list of unique selected module names, or undef if no selection was
given (ie. all modules).

=cut

sub NormalizeBackupModules {
  my ($module_selection) = @_;
  return undef if !defined($module_selection) || !length($module_selection);

  my @requested = ('ARRAY' eq ref($module_selection))
    ? @$module_selection
    : split(/\s*,\s*/, $module_selection);
  my %enabled = map { $_ => 1 } @{GetModules(1)};
  my %selected;
  foreach my $module (@requested) {
    $module =~ s/^\s+|\s+$//g;
    next if !length($module);
    if (!$enabled{$module}) {
      die "ERROR: Backup/Restore: Module '$module' is not enabled.\n";
    }
    $selected{$module} = 1;
  }
  die "ERROR: Backup/Restore: No valid module was specified.\n" if !%selected;
  return [sort keys(%selected)];
}


=pod

=head2 GetBackupVolumes

B<Description>: Returns the volumes to include in a backup. Backup volumes
(named "backups" or ending with "-backups-volume") are always excluded.

B<ArgsCount>: 0-1

=over 4

=item $modules: (array ref) (O)

If set and not empty, only the volumes of the given modules (all their volumes,
see GetModuleVolumes()) are returned. Otherwise, the volumes of all the
enabled modules are returned.

=back

B<Return>: (array ref)

The sorted list of volume names.

=cut

sub GetBackupVolumes {
  my ($modules) = @_;
  my %volumes;
  if ($modules && @$modules) {
    foreach my $module (@$modules) {
      $volumes{$_} = 1 for @{GetModuleVolumes($module, 'all')};
    }
  }
  else {
    $volumes{$_} = 1 for keys(%{GetVolumes()});
  }
  return [sort grep { $_ !~ m/-backups-volume$/ && $_ ne 'backups' } keys(%volumes)];
}

=pod

=head2 Backup

B<Description>: Performs a general backup of the GenoRing system into an archive
file or a backup of the given module data and config. Backups are stored in the
GenoRing framework backup directory ($Genoring::SYSBACKUPS_DIR), one
sub-directory per backup name.

B<ArgsCount>: 0-3

=over 4

=item $backup_name: (string) (U)

The backup name. If not set, a default one is provided. Backup names must only
contain letters, numbers, dots, underscores and dashes and must begin with a
letter.

=item $module: (string) (U)

Module machine name if only one module should be backuped.

=item $no_confirm: (bool) (U)

If set to a TRUE value, existing backup would be overwritten without
confirmation.

=back

B<Return>: (nothing)

=cut

sub Backup {
  my ($backup_name, $module, $no_confirm) = @_;
  my $errors;
  $module = NormalizeBackupModules($module);

  if (!$backup_name) {
    # No name provided, use a default one.
    $backup_name = localtime->strftime('backup_%Y%m%dT%H%M');
  }
  elsif ($backup_name !~ m/^[a-z][\w._\-]*$/i) {
    die "ERROR: Backup: Invalid back name '$backup_name'. Only letters, numbers, dots, underscores and dashes are allowed and the name must begin with a letter.\n";
  }

  my $backupdir = File::Spec->catdir($Genoring::SYSBACKUPS_DIR, $backup_name);
  if (-d $backupdir) {
    # Check if directory is not empty.
    opendir(my $dh, $backupdir)
      or die "ERROR: Backup: Failed to open backup directory '$backupdir'.";
    if (scalar(grep { $_ ne "." && $_ ne ".." } readdir($dh)) != 0) {
      if (!$no_confirm && !Confirm("WARNING: The backup directory '$backupdir' is not empty! Overwrite existing backups?")) {
        die "ERROR: Backup: Backup directory '$backupdir' is not empty. Aborting.";
      }
    }
  }
  else {
    if (!make_path($backupdir)) {
      die "ERROR: Backup: Failed to create backup directory '$backupdir'.\n";
    }
  }
  RestrictPermissions($Genoring::SYSBACKUPS_DIR, $Genoring::PRIVATE_DIR_MODE);

  print "Backuping GenoRing...\n";
  # Backup GenoRing config.
  if (!$module) {
    # Check if GenoRing is running or not.
    my $current_mode = GetRunningMode() || '';
    my $was_running = ($current_mode =~ m/^(?:running|backend|offline)$/);

    eval {
      # When GenoRing is running, data are prepared for backup in backend mode
      # and GenoRing is stopped to archive consistent volumes (ie. databases).
      # When it is not running, volumes are already consistent.
      if ($was_running) {
        print "- Switching GenoRing to backend mode for backup preparation...\n";
        StartGenoring('backend');
        print "- Preparing data for backup...\n";
        $errors = ApplyLocalHooks('pre-backup', undef, $backup_name);
        die join("\n", values(%$errors)) . "\n" if %$errors;
        $errors = ApplyContainerHooks('pre-backup', undef, 0, $backup_name);
        die join("\n", values(%$errors)) . "\n" if %$errors;
        print "- Stopping GenoRing...\n";
        StopGenoring();
        print "  ...OK.\n";
      }

      # @todo Check if git is available and if there are modifications to backup.
      print "- Backuping GenoRing config...\n";
      if (!-d "$backupdir/config" && !mkdir "$backupdir/config") {
        warn "WARNING: Backup: Failed to create config backup directory '$backupdir/config'.\n";
      }
      if (IsInstalled()
        && !copy($Genoring::DOCKER_COMPOSE_FILE, "$backupdir/config/$Genoring::DOCKER_COMPOSE_FILE")
      ) {
        warn "WARNING: Failed to backup $Genoring::DOCKER_COMPOSE_FILE.\n$!";
      }
      if (-e $Genoring::DOCKER_COMPOSE_OVERRIDE_FILE
        && !copy($Genoring::DOCKER_COMPOSE_OVERRIDE_FILE, "$backupdir/config/$Genoring::DOCKER_COMPOSE_OVERRIDE_FILE")
      ) {
        warn "WARNING: Failed to backup $Genoring::DOCKER_COMPOSE_OVERRIDE_FILE.\n$!";
      }
      if (-e $Genoring::CONFIG_FILE
        && !copy($Genoring::CONFIG_FILE, "$backupdir/config/$Genoring::CONFIG_FILE")
      ) {
        warn "WARNING: Failed to backup $Genoring::CONFIG_FILE.\n$!";
      }
      if (-e $Genoring::EXTRA_HOSTS
        && !copy($Genoring::EXTRA_HOSTS, "$backupdir/config/$Genoring::EXTRA_HOSTS")
      ) {
        warn "WARNING: Failed to backup $Genoring::EXTRA_HOSTS.\n$!";
      }
      if (-d './env'
        && !CopyDirectory('env', "$backupdir/config/env")
      ) {
        warn "WARNING: Failed to backup 'env' directory.\n$!";
      }

      my $modules = GetModules(1);
      my $saved_volumes = GetBackupVolumes();
      my $archive_name = 'genoring-volumes.tar.gz';
      my $archive_path = CreateVolumeArchive($backupdir, $archive_name, $saved_volumes);
      my $manifest = WriteBackupManifest(
        $backupdir,
        $backup_name,
        File::Basename::basename($archive_path),
        $saved_volumes,
        $modules,
        {
          'project' => GetProjectName(),
          'config_dir' => 'config',
          'backup_dir' => $backup_name,
        }
      );
      print "  ...OK.\n";
      print "  - Full volume archive saved to '$archive_path' and manifest written to '$backupdir/manifest.yml'.\n";
    };
    if ($@ && (!$errors || !%$errors)) {
      # Capture errors not supported by hooks.
      $errors = "Backup failed!\n$@\n";
    }

    # Restore the mode that was active before the backup.
    if ($was_running) {
      print "- Restarting GenoRing...\n";
      StartGenoring('running' eq $current_mode ? 'online' : $current_mode);
      print "  ...OK.\n";
    }
  }
  else {
    # Check if GenoRing is running or not.
    my $current_mode = GetRunningMode();
    my $started_for_backup = 0;
    my $snapshot_stopped = 0;

    eval {
      if (($current_mode || '') !~ m/^(?:running|backend|offline)$/) {
        print "- Starting GenoRing backend for backup preparation...\n";
        StartGenoring('backend');
        $started_for_backup = 1;
      }
      print "- Preparing module data for backup...\n";
      $errors = ApplyLocalHooks('pre-backup', $module, $backup_name);
      die join("\n", values(%$errors)) . "\n" if %$errors;
      $errors = ApplyContainerHooks('pre-backup', $module, 1, $backup_name);
      die join("\n", values(%$errors)) . "\n" if %$errors;

      print "- Stopping GenoRing...\n";
      StopGenoring();
      $snapshot_stopped = 1;
      print "  ...OK.\n";

      my $saved_volumes = GetBackupVolumes($module);
      my @env_files;
      foreach my $selected_module (@$module) {
        push(@env_files, GetEnvironmentFiles($selected_module));
      }
      my %seen_env;
      @env_files = grep { !$seen_env{$_}++ } @env_files;
      my $archive_name = 'module-volumes.tar.gz';
      my $archive_path = CreateVolumeArchive($backupdir, $archive_name, $saved_volumes, \@env_files);
      WriteBackupManifest(
        $backupdir,
        $backup_name,
        File::Basename::basename($archive_path),
        $saved_volumes,
        $module,
        {
          'project' => GetProjectName(),
          'scope' => 'modules',
          'config_dir' => '',
          'backup_dir' => $backup_name,
        }
      );
      print "  ...Module volumes and environment files archived.\n";
      print "Backup done. Backup created in '$Genoring::SYSBACKUPS_DIR/$backup_name/'.\n";
    };

    if ($@ && (!$errors || !%$errors)) {
      # Capture errors not supported by hooks.
      $errors = "Backup failed!\n$@\n";
    }
    if ($started_for_backup && !$snapshot_stopped) {
      StopGenoring();
    }

    # Restart as needed.
    if (('running' eq $current_mode) || ('backend' eq $current_mode) || ('offline' eq $current_mode)) {
      print "- Restarting GenoRing...\n";
      StartGenoring('running' eq $current_mode ? 'online' : $current_mode);
      print "  ...OK.\n";
    }
    elsif (('backend' ne $current_mode) && ('offline' ne $current_mode)) {
      # Stop containers.
      print "- Stopping Genoring...\n";
      StopGenoring();
      print "  ...OK.\n";
    }
  }

  if ($errors && !ref($errors)) {
    # Other errors.
    die "Aborted:\n$errors\n";
  }
  elsif (('HASH' eq ref($errors)) && %$errors) {
    # Errors from hook executions.
    die "Aborted:\n" . join("\n", values(%$errors));
  }
}


=pod

=head2 Restore

B<Description>: Restores GenoRing from a given backup.

B<ArgsCount>: 1-2

=over 4

=item $backup_name: (string) (R)

The backup name.

=item $module: (string) (O)

Module machine name if only one module should be restored.

=back

B<Return>: (nothing)

=cut

sub Restore {
  my ($backup_name, $module) = @_;
  if (!$backup_name) {
    die "ERROR: no backup name provided! Nothing to restore.";
  }
  $module = NormalizeBackupModules($module);

  print "Restore GenoRing...\n";
  my $backupdir = File::Spec->catdir($Genoring::SYSBACKUPS_DIR, $backup_name);
  if (!-d $backupdir) {
    die "ERROR: Backup '$backup_name' does not exist.\n";
  }
  my $manifest = ReadBackupManifest($backupdir);
  if (-f File::Spec->catfile($backupdir, 'manifest.yml')) {
    $manifest = ValidateBackupManifest($backupdir, $module);
    if ($module && 'ARRAY' eq ref($manifest->{'modules'})) {
      my %backup_modules = map { $_ => 1 } @{$manifest->{'modules'}};
      foreach my $selected_module (@$module) {
        die "ERROR: Module '$selected_module' is not included in backup '$backup_name'.\n"
          if !$backup_modules{$selected_module};
      }
    }
  }

  # Check if GenoRing is running or not.
  my $current_mode = GetRunningMode() || '';
  my $mode = ('offline' eq $current_mode) ? 'offline' : 'backend';

  eval {
    print "- Stopping GenoRing...\n";
    StopGenoring();
    print "  ...OK.\n";

    my $archive_name = $manifest->{'archive'} || ($module ? 'module-volumes.tar.gz' : 'genoring-volumes.tar.gz');
    if (-f File::Spec->catfile($backupdir, $archive_name)) {
      RestoreVolumeArchive($backupdir, $archive_name, $manifest, $module);
    }

    if (!$module) {
      print "- Restoring GenoRing config...\n";
      if (-e "$backupdir/config/$Genoring::DOCKER_COMPOSE_FILE"
        && !copy("$backupdir/config/$Genoring::DOCKER_COMPOSE_FILE", $Genoring::DOCKER_COMPOSE_FILE)
      ) {
        warn "WARNING: Failed to restore $Genoring::DOCKER_COMPOSE_FILE.\n$!";
      }
      if (-e "$backupdir/config/$Genoring::DOCKER_COMPOSE_OVERRIDE_FILE"
        && !copy("$backupdir/config/$Genoring::DOCKER_COMPOSE_OVERRIDE_FILE", $Genoring::DOCKER_COMPOSE_OVERRIDE_FILE)
      ) {
        warn "WARNING: Failed to restore $Genoring::DOCKER_COMPOSE_OVERRIDE_FILE.\n$!";
      }
      if (-e "$backupdir/config/$Genoring::CONFIG_FILE"
        && !copy("$backupdir/config/$Genoring::CONFIG_FILE", $Genoring::CONFIG_FILE)
      ) {
        warn "WARNING: Failed to restore $Genoring::CONFIG_FILE.\n$!";
      }
      if (-e "$backupdir/config/$Genoring::EXTRA_HOSTS"
        && !copy("$backupdir/config/$Genoring::EXTRA_HOSTS", $Genoring::EXTRA_HOSTS)
      ) {
        warn "WARNING: Failed to restore $Genoring::EXTRA_HOSTS.\n$!";
      }
      if (-d "$backupdir/config/env"
        && !CopyDirectory("$backupdir/config/env", 'env')
      ) {
        warn "WARNING: Failed to restore 'env' directory.\n$!";
      }
      ClearInternalCache();
      print "  ...OK.\n";
    }

    print "- Applying post-restore local hooks...\n";
    my $local_hook_errors = ApplyLocalHooks('post-restore', $module, $backup_name);
    die join("\n", values(%$local_hook_errors)) . "\n" if %$local_hook_errors;

    print "  - Starting GenoRing backend for restoration...\n";
    StartGenoring($mode);
    print "    ...OK.\n";

    print "  - Applying post-restore container hooks...\n";
    my $container_hook_errors = ApplyContainerHooks('post-restore', $module, 1, $backup_name);
    die join("\n", values(%$container_hook_errors)) . "\n" if %$container_hook_errors;

    print "Restore done.\n";
  };

  my $restore_error = $@;

  # Restart as needed.
  if (('running' eq $current_mode) || ('backend' eq $current_mode) || ('offline' eq $current_mode)) {
    print "- Restarting GenoRing...\n";
    StartGenoring('running' eq $current_mode ? 'online' : $current_mode);
    print "  ...OK.\n";
  }
  elsif (('backend' ne $current_mode) && ('offline' ne $current_mode)) {
    # Stop containers.
    print "- Stopping Genoring...\n";
    StopGenoring();
    print "  ...OK.\n";
  }

  if ($restore_error) {
    die "ERROR: Restore failed!\n$restore_error\n";
  }
}


=pod

=head2 ApplyLocalHooks

B<Description>: Find and run the given local hook scripts.

Local hook scripts are PERL scripts run on the current server running
"genoring.pl". They can be called for a given module, a list of modules, or all
modules implementing the hook. The return code can be used to raise errors.

Hook file name sructure: "<hook_name>.pl"

List of supported local hooks:
- requirements: called before a module is installed to check for its local
  requirements.
- init: called just before a module is enabled, in order to setup the file
  system (ie. create local data directories, generate, download or copy files,
  etc.).
- enable: called when a module is enabled (after "init" for newly installed
  modules) to perform actions on the file system.
- disable: perform actions on file system to disable the module.
- uninstall: cleanup local file system and remove data files and directories
  generated by the module.
- update-check: tells if the module has updates available (see "Hook reports"
  below). Called while GenoRing is running, before stopping it for updates.
- update: update local file system for the given module.
- upgrade: upgrade local file system for the given module. First argument is
  current version and second argument is the new version to upgrade to.
- pre-backup: prepare local module data before the selected modules are backed
  up. The backup name is passed as the first argument.
- post-restore: finalize local module data after volumes and environment files
  have been restored. The backup name is passed as the first argument.
- clearcache: clear local caches for the given module when requested with
  "genoring.pl clearcache".
- start: called just before GenoRing dockers are started.
- stop: called just after GenoRing dockers are stopped.
- state: output the state of a module (ie. "created", "running", "restarting",
  "paused", "dead", "exited").

Hook reports: when reports are collected (see StartHookReports(), ie. during
updates), the environment variable GENORING_REPORT_FILE contains the path of a
file where the hook can append feedback lines with the format
"<type>: <message>". Supported types:
- status: the hook result. For "update-check" hooks: "available" (updates are
  available), "unchanged" (nothing to update), "partial" (only some updates
  can be applied) or "unresolvable" (updates are available but can not be
  applied, ie. dependency conflicts: the module is not updated and the admin is
  notified). For "update" hooks:
  "updated" (all updates applied), "unchanged" (nothing to update), "partial"
  (some updates could not be applied but the system works) or "failed".
- available: an available update (ie. "drupal/core 11.1.0 => 11.1.2").
- updated: an applied update.
- info, warning, error: messages to include in the report.
The same mechanism is available for container hooks (see
ApplyContainerHooks()). A hook that fails must still exit with a non-zero code:
report lines are only used for feedback.

B<ArgsCount>: 1-3

=over 4

=item $hook_name: (string) (R)

The hook name.

=item $module: (string|array ref) (U)

Restrict hooks to this module or list of modules.

=item $args: (string) (O)

Additional arguments to transmit to the hook script in command line.

=back

B<Return>: (hash ref)
A reference to a hash which keys are module name and values are error messages
of each hook execution if a failure occurred. The hash is empty if no error
occurred.

=cut

sub ApplyLocalHooks {
  my ($hook_name, $module, $args) = @_;
  $args ||= '';
  my $errors = {};

  if (!$hook_name) {
    die "ERROR: ApplyLocalHooks: Missing hook name!\n";
  }

  my $modules;
  if ('ARRAY' eq ref($module)) {
    $modules = $module;
  }
  elsif ($module) {
    # Only work on specified module.
    $modules = [$module];
  }
  else {
    # Get all enabled modules.
    $modules = GetModules(1);
  }

  foreach $module (@$modules) {
    if (-e "$Genoring::MODULES_DIR/$module/hooks/$hook_name.pl") {
      if ($g_debug) {
        print "DEBUG: Applying '$module' local hook '$Genoring::MODULES_DIR/$module/hooks/$hook_name.pl'...\n";
      }
      print "  Processing $module module hook $hook_name...";
      my $hook_script = File::Spec->catfile($Genoring::MODULES_DIR, $module, 'hooks', "$hook_name.pl");
      # Get module environment variables.
      my @env_files = GetEnvironmentFiles($module);
      my %module_env = (
        'COMPOSE_FILE' => $ENV{COMPOSE_FILE},
        'COMPOSE_PROJECT_NAME' => $ENV{COMPOSE_PROJECT_NAME},
        'COMPOSE_PROFILES' => $ENV{COMPOSE_PROFILES},
        'GENORING_HOST' => $ENV{GENORING_HOST},
        'GENORING_PORT' => $ENV{GENORING_PORT},
        'GENORING_DIR' => $ENV{GENORING_DIR},
        'GENORING_VOLUMES_DIR' => $ENV{GENORING_VOLUMES_DIR},
        'GENORING_NO_EXPOSED_VOLUMES' => $ENV{GENORING_NO_EXPOSED_VOLUMES},
      );
      foreach my $env_file (@env_files) {
        if (open(my $fh, '<', $env_file)) {
          while (my $line = <$fh>) {
            chomp $line;
            next if $line =~ /^\s*#/;
            next if $line =~ /^\s*$/;
            my ($key, $value) = split /=/, $line, 2;
            $key =~ s/^\s+|\s+$//g;
            if (($key =~ m/^\w+$/) && defined($value)) {
              # Trim.
              $value =~ s/^\s+|\s+$//g;
              # Substitute environment variables.
              $value =~ s/\$\{(\w+)\}/$ENV{$1}/g;
              $module_env{$key} = $value;
            }
          }
          close($fh);
        }
        else {
          warn "WARNING: Failed to process $module module environment file '$env_file'.\n$!\n";
        }
      }

      # Report file used by the hook to give a structured feedback.
      my $report_file;
      if ($_g_hook_reports) {
        my $report_fh;
        ($report_fh, $report_file) = tempfile('genoring_report_XXXXXX', 'TMPDIR' => 1, 'UNLINK' => 1);
        close($report_fh);
        $module_env{'GENORING_REPORT_FILE'} = $report_file;
      }

      my $output = '';
      eval {
        # Temporarily add module environment variables to the current ones
        # (module values take precedence).
        local %ENV = (%ENV, %module_env);
        if ($g_debug) {
          print "DEBUG: Using environment variables:\n" . Dumper([\%ENV]);
        }
        $output = Run(
          "perl " . _ShellQuote($hook_script) . " $args",
          "Failed to process $module module hook $hook_name!",
          1,
          $g_debug || $g_flags->{'verbose'}
        );
      };
      my $hook_error = $@;
      if ($report_file) {
        if (open(my $report_fh, '<:utf8', $report_file)) {
          local $/;
          _CollectHookReport($module, $hook_name, '', <$report_fh>);
          close($report_fh);
        }
        unlink($report_file);
      }
      if ($hook_error) {
        $errors->{$module} = $hook_error;
        print "  Failed.\n$hook_error\n";
      }
      else {
        print "  OK.\n";
        if ($g_debug || $g_flags->{'verbose'}) {
          print "  $module module hook $hook_name output:\n--------------------------------------------------------------------------------\n$output\n--------------------------------------------------------------------------------\n";
        }
      }
    }
  }
  if (%$errors) {
    warn "ERROR: ApplyLocalHooks:\n" . join("\n", values(%$errors)) . "\n";
  }
  return $errors;
}


=pod

=head2 ApplyContainerHooks

B<Description>: Find and run the given container hook scripts into related
containers.
IMPORTANT: Hooks will only be processed in *running* containers. Warnings will
be issued for enabled services that are not running.

Container hooks are shell scripts run into a genoring container corresponding to
a given service which appears in the hook script name. Hook script name
structure: "<hook_name>_<service_name>.sh"

Note: the "service_name" is a docker name.

Example: "enable_toto.sh" will run the "enable_toto.sh" on the
"toto" container when either the module holding that hook is enabled or the
"toto" service is enabled (while the module holding that hook is already
enabled).

To run scripts in the container, the "modules/" directory is copied into the
container directory "/genoring". In previous example, if "enable_toto.sh" is a
hook of the "mymodule" module, when the "mymodule" module is enabled, all the
directory "./modules/" is copied in the "toto" docker in the "/genoring/"
directory and the hook script is started from
"/genoring/modules/mymodule/hooks/enable_toto.sh". Since the developer of the
hook script knows the container that will run the script, the script should be
adapted to that container (ie. choose between "#!/bin/bash" or "#!/bin/sh" for
instance).

List of supported container hooks:
- enable: called for a module on services when one of them is enabled.
- disable: called for a module on services when one of them is disabled.
- uninstall: called for a module on services when it is uninstalled.
  Note: "disable" and "uninstall" hooks are only run on services that remain
  enabled (ie. a hook of a disabled module targeting the "genoring" service).
  Services of the disabled or uninstalled module are not available anymore:
  their cleanup must be performed by the module local hooks ("disable.pl" and
  "uninstall.pl").
- offline: called when GenoRing is set offline.
- online: called when GenoRing is set online.
- backend: called when GenoRing is set in backend mode.
- update-check: tells if updates are available for the module in the service
  (see hook reports in ApplyLocalHooks()). Called while GenoRing is running.
- update: called for a module on services when one of them is updated.
- upgrade: upgrade module data in its services. First argument is current
  version and second argument is the new version to upgrade to.
- pre-backup: called in module services to prepare data before a backup. The
  backup name is passed as the first argument.
- post-restore: called in module services to finalize data after restoration.
  The backup name is passed as the first argument.
- clearcache: clear caches in module services when requested with
  "genoring.pl clearcache".

Hook reports: when reports are collected, the environment variable
GENORING_REPORT_FILE contains the path of a file (in the container, writable by
any user) where the hook can append feedback lines. See ApplyLocalHooks() for
the format.

B<ArgsCount>: 1-5

=over 4

=item $hook_name: (string) (R)

The hook name.

=item $spec_module: (string|array ref) (U)

Restrict hooks to the specified module or list of modules and their services.
When $related is set to 1, related hooks targeting any selected module's
services are processed too.

=item $related: (bool) (U)

Will also run hook scripts of other modules targeting services of
$spec_module.

=item $args: (string) (O)

Additional arguments to transmit to the hook script in command line.

=item $service_filter: (array ref) (O)

Restrict the hooks to the listed services.

=back

B<Return>: (hash ref)
A reference to a hash which keys are hook names and values are error messages
of each hook execution if a failure occurred. The hash is empty if no error
occurred.

=cut

sub ApplyContainerHooks {
  my ($hook_name, $spec_module, $related, $args, $service_filter) = @_;
  $args ||= '';
  my $errors = {};

  if (!$hook_name) {
    die "ERROR: ApplyContainerHooks: Missing hook name!\n";
  }
  if (defined($service_filter) && ('ARRAY' ne ref($service_filter))) {
    die "ERROR: ApplyContainerHooks: Service filter must be an array reference!\n";
  }
  my %service_filter = defined($service_filter) ? map { $_ => 1 } @$service_filter : ();

  # Get enabled modules.
  my $selected_module_list = ('ARRAY' eq ref($spec_module)) ? $spec_module : ($spec_module ? [$spec_module] : undef);
  my $modules;
  if (!$selected_module_list || $related) {
    $modules = GetModules(1);
    if ($selected_module_list) {
      my %listed_modules = map { $_ => 1 } @$modules;
      foreach my $selected_module (@$selected_module_list) {
        if (!$listed_modules{$selected_module}) {
          push(@$modules, $selected_module);
        }
      }
    }
  }
  else {
    $modules = $selected_module_list;
  }
  my %selected_module_set = $selected_module_list ? map { $_ => 1 } @$selected_module_list : ();

  # Get enabled services.
  my $services = GetServices();

  # Process enabled modules.
  my %initialized_containers;
APPLYCONTAINERHOOKS_MODULES:
  foreach my $module (@$modules) {
    if ($g_debug) {
      print "DEBUG: Processing '$module' container '$hook_name' hooks...\n";
    }
    if (-d "$Genoring::MODULES_DIR/$module/hooks/") {
      # Read directory and filter on services.
      opendir(my $dh, "$Genoring::MODULES_DIR/$module/hooks")
        or die "ERROR: ApplyContainerHooks: Failed to list '$Genoring::MODULES_DIR/$module/hooks' directory!\n$!";
      my @hooks = (grep { $_ =~ m/^${hook_name}_.+\.sh$/ && -r "$Genoring::MODULES_DIR/$module/hooks/$_" } readdir($dh));
      # Process all module hooks that can be run.
APPLYCONTAINERHOOKS_HOOKS:
      foreach my $hook (@hooks) {
        # Warn about hooks targeting a service of a disabled or uninstalled
        # module as they can not be run (see function documentation).
        my ($hook_service) = ($hook =~ m/^${hook_name}_(.+)\.sh$/);
        if (($hook_name =~ m/^(?:disable|uninstall)$/)
            && $selected_module_set{$module}
            && defined($hook_service)
            && !exists($services->{$hook_service})
            && (grep { $_ eq $hook_service } @{GetModuleServices($module, 'all')})
        ) {
          warn "WARNING: Container hook '$module/hooks/$hook' ignored: services of a disabled module are not available anymore. Use the '$hook_name.pl' local hook instead.\n";
          next APPLYCONTAINERHOOKS_HOOKS;
        }
        if (($hook =~ m/^${hook_name}_(.+)\.sh$/) && exists($services->{$1})) {
          my $service = $1;
          if (defined($service_filter) && !$service_filter{$service}) {
            next APPLYCONTAINERHOOKS_HOOKS;
          }
          # Check if a module has been specified and only process its hooks.
          # ie. process any hook of current module or any hook of another module
          # that targets a service of the specified module, and skip others.
          # Note: other modules hooks are not processed if $related was not TRUE
          # as $modules would only contain the given module.
          if ($selected_module_list && !$selected_module_set{$module}
            && (!$related || !$selected_module_set{$services->{$service}})
          ) {
            if ($g_debug) {
              print "DEBUG: non-matching container hook '$Genoring::MODULES_DIR/$module/hooks/$hook' for '$service' container.\n";
            }
            # Skip non-matching hooks.
            next APPLYCONTAINERHOOKS_HOOKS;
          }
          if ($g_debug) {
            print "DEBUG: Applying container hook '$Genoring::MODULES_DIR/$module/hooks/$hook' in '$service' container.\n";
          }
          else {
            print "  Processing $module module hook $hook_name in '$service' container...";
          }
          # Check if container is running.
          my $service_name = GetContainerName($service);
          my ($id, $state, $name, $image) = IsContainerRunning($service_name);
          if (!$state || ($state !~ m/running/)) {
            $state ||= 'not running';
            warn "WARNING: Failed to run $module module hook in $service (hook $hook): $service_name is $state.";
            next APPLYCONTAINERHOOKS_HOOKS;
          }
          # Provide module files to container if not done already.
          if (!exists($initialized_containers{$service})) {
            # Remove previous copy of GenoRing module files.
            Run(
              "$Genoring::DOCKER_COMMAND exec -u 0 $service_name sh -c \"mkdir -p /genoring && rm -rf /genoring/modules\"",
              "Failed to prepare module file copy in $service_name ($module $hook hook)",
              0,
              $g_debug || $g_flags->{'verbose'}
            );
            # Copy GenoRing module files as root.
            Run(
              "$Genoring::DOCKER_COMMAND cp " . _ShellQuote("$Genoring::MODULES_DIR/") . " $service_name:/genoring/modules",
              "Failed to copy module files in $service_name ($module $hook hook)",
              0,
              $g_debug || $g_flags->{'verbose'}
            );
            $initialized_containers{$service} = 1;
          }
          # Make sure script is executable and run as root.
          # Note: we trust hook scripts as they are stored outside GenoRing
          # Docker containers.
          my $env_data = join('', map { ' --env-file ' . _ShellQuote($_) } (GetEnvironmentFiles($services->{$service}), GetEnvironmentFiles($module)));
          $env_data .= ' -e ' . _ShellQuote('COMPOSE_PROJECT_NAME=' . ($ENV{'COMPOSE_PROJECT_NAME'} // ''))
            . ' -e ' . _ShellQuote('GENORING_HOST=' . ($ENV{'GENORING_HOST'} // ''))
            . ' -e ' . _ShellQuote('GENORING_PORT=' . ($ENV{'GENORING_PORT'} // '')) . ' ';
          if ($ENV{'GENORING_REVERSE_PROXY_ADDRESSES'}) {
            $env_data .= '-e ' . _ShellQuote('GENORING_REVERSE_PROXY_ADDRESSES=' . $ENV{'GENORING_REVERSE_PROXY_ADDRESSES'}) . ' ';
          }
          # Report file used by the hook to give a structured feedback. It must
          # be writable by non-root users as hooks may switch user.
          my ($report_file, $prepare_report) = ('', '');
          if ($_g_hook_reports) {
            $report_file = "/tmp/genoring-report-$module-$hook_name-$service.txt";
            $env_data .= '-e ' . _ShellQuote("GENORING_REPORT_FILE=$report_file") . ' ';
            $prepare_report = "rm -f $report_file && touch $report_file && chmod 666 $report_file && ";
          }
          my $output = Run(
            "$Genoring::DOCKER_COMMAND exec " . $env_data . "-u 0 $service_name sh -c \"${prepare_report}chmod uog+x /genoring/modules/$module/hooks/$hook && /genoring/modules/$module/hooks/$hook $args\"",
            "Failed to run hook of $module in $service_name (hook $hook)",
            0,
            $g_debug || $g_flags->{'verbose'}
          );
          my $hook_status = $?;
          if ($report_file) {
            my $report = Run(
              "$Genoring::DOCKER_COMMAND exec -u 0 $service_name sh -c \"cat $report_file 2>/dev/null; rm -f $report_file\"",
              "Failed to read hook report in $service_name (hook $hook)",
              0,
              0
            );
            _CollectHookReport($module, $hook_name, $service, $report);
          }
          $? = $hook_status;
          if ($?) {
            print "  Failed.\n$output\n";
            $errors->{"$module/$hook"} = $output;
          }
          else {
            print "  OK.\n";
          }
        }
      }
    }
    if ($g_debug) {
      print "DEBUG: ...OK.\n";
    }
  }
  if (%$errors) {
    warn "ERROR: ApplyContainerHooks:\n" . join("\n", values(%$errors)) . "\n";
  }
  return $errors;
}


=pod

=head2 Build

B<Description>: Builds a given container. Two arguments are always passed to
the builder: GENORING_UID and GENORING_GID that correspond to their respective
environment variables set by GenoRing. An alternate image name can be supplied
when building an intermediate image in an override chain.

B<ArgsCount>: 1-3

=over 4

=item $module: (string) (R)

Module machine name.

=item $service: (string) (U)

Service name. If not set, the module must have a single service source
directory, which is then used.

=item $image_name: (string) (O)

Image name to build. Defaults to the service name.

=back

B<Return>: (nothing)

=cut

sub Build {
  my ($module, $service, $image_name) = @_;
  my $custom_image_name = defined($image_name);

  if (!$module) {
    die "ERROR: Build: Missing module name!";
  }
  elsif (!-d "$Genoring::MODULES_DIR/$module") {
    die "ERROR: Build: The given module ($module) was not found in the module directory!";
  }

  if (!$service) {
    if (!-d "$Genoring::MODULES_DIR/$module/src") {
      die "ERROR: Build: The given module ($module) does not have sources!";
    }
    # Try to get default service.
    opendir(my $dh, "$Genoring::MODULES_DIR/$module/src")
      or die "ERROR: Build: Failed to access '$Genoring::MODULES_DIR/$module/src' directory!";
    my @services = (grep { $_ ne '.' && $_ ne '..' && -d "$Genoring::MODULES_DIR/$module/src/$_" } readdir($dh));
    if (1 == scalar(@services)) {
      $service = shift(@services);
    }
    else {
      die "ERROR: Build: Missing service name!";
    }
  }
  $image_name ||= $service;

  my $service_src_path = File::Spec->catfile($Genoring::MODULES_DIR, $module, 'src', $service);
  if (!-d $service_src_path) {
    my $services = GetServices();
    my $active_service = exists($services->{$service}) && ($services->{$service} eq $module);
    my $plans = $active_service
      ? _GetServiceOverridePlans({$service => $module}, $service)
      : {};
    my $stored_override = (GetConfig()->{'service_overrides'} || {})->{$service};
    if (!$active_service
      || (!$plans->{$service} && !$stored_override)
    ) {
      die "ERROR: Build: The given service (${module}[$service]) does not have sources!";
    }
    print "Applying service overrides for ${module}[$service]...\n";
    ApplyServiceOverrides($service, 0);
    return;
  }

  _EnsureDockerBuildx();

  # Get service sub-directory for sources (take into account ARM support).
  if ((!-r "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile")
    && (!-r "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default")
  ) {
    die "ERROR: Build: Unable to access the Dockerfile of the given service (${module}[$service])!";
  }

  # Other platform support.
  if ($g_flags->{'platform'} && ($g_flags->{'platform'} !~ m~^$Genoring::DEFAULT_ARCHITECTURE$~)) {
    my $platform_arch = $g_flags->{'platform'};

    # Make sure we got a linux/amd64 version.
    if (!-e "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default") {
      # No linux/amd64 version, assume current one is.
      if (!rename("$Genoring::MODULES_DIR/$module/src/$service/Dockerfile", "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default")) {
        die "ERROR: Cannot rename '$Genoring::MODULES_DIR/$module/src/$service/Dockerfile'.\n$!";
      }
    }
    # Here we got a 'Dockerfile.default'.

    # Now generate a new platform version.
    if (-e "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile") {
      # Remove current 'Dockerfile'.
      unlink("$Genoring::MODULES_DIR/$module/src/$service/Dockerfile");
    }
    # Replace "FROM xxx:yyy" by "FROM --platform=*** xxx:yyy".
    my $dockerfile_fh;
    if (open($dockerfile_fh, '<:utf8', "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default")) {
      my $docker_source = do { local $/; <$dockerfile_fh> };
      close($dockerfile_fh);
      $docker_source =~ s~^([ \t]*)FROM[ \t]+(?:--platform=\S+[ \t]+)?(\S+)~$1FROM --platform=$platform_arch $2~mg;
      if (open($dockerfile_fh, '>:utf8', "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile")) {
        print {$dockerfile_fh} $docker_source;
        close($dockerfile_fh);
      }
    }
  }
  elsif (-e "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default"
    || !-e "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile"
  ) {
    # Compiling for linux/amd64, make sure we got a 'Dockerfile' in linux/amd64
    # version.
    # Note: only get here if either we got a 'Dockerfile.default' which means a
    # '-arm' or '--platform' build flag were used before and may have changed
    # the 'Dockerfile' or because we don't have any 'Dockerfile' at all but we
    # got a 'Dockerfile.default'.
    if (-e "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile") {
      # Remove current 'Dockerfile'.
      unlink("$Genoring::MODULES_DIR/$module/src/$service/Dockerfile");
    }
    # Copy linux/amd64 Dockerfile.
    if (!copy("$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default", "$Genoring::MODULES_DIR/$module/src/$service/Dockerfile")) {
      die "ERROR: Cannot copy '$Genoring::MODULES_DIR/$module/src/$service/Dockerfile.default'.\n$!";
    }
  }
  print "Compiling service ${module}[$service]...\n";

  # Check if container is running and stop it unless it is not running the same
  # image.
  # @todo The following code does not take into account non-genoring project
  # names (ie. my $service_name = GetContainerName($service)). Since multiple
  # projects may run with the same image, each should be checked.
  my ($id, $state, $name, $image) = IsContainerRunning($service);
  if ($id) {
    if ($image && !_IsServiceImage($service, $image)) {
      die "ERROR: Build: A container with the same name ($service) but a different image ($image) is currently running. Please stop it before compiling.";
    }
    Run(
      "$Genoring::DOCKER_COMMAND stop $id",
      "Failed to stop container '$service' (image $image)!",
      0,
      $g_debug || $g_flags->{'verbose'}
    );
    Run(
      "$Genoring::DOCKER_COMMAND container prune -f",
      "Failed to prune containers!",
      0,
      $g_debug || $g_flags->{'verbose'}
    );
  }

  my $existing_image = Run(
    "$Genoring::DOCKER_COMMAND images -q " . _ShellQuote($image_name) . " 2>&1"
  );
  if ($existing_image) {
    Run(
      "$Genoring::DOCKER_COMMAND image rm -f " . _ShellQuote($image_name),
      "Failed to remove previous image (service ${module}[$service])!",
      1,
      $g_debug || $g_flags->{'verbose'}
    );
  }
  my $no_cache = '';
  if ($g_flags->{'no-cache'}) {
    $no_cache = '--no-cache';
  }
  Run(
    "$Genoring::DOCKER_BUILD_COMMAND $no_cache --build-arg GENORING_UID=$ENV{GENORING_UID} --build-arg GENORING_GID=$ENV{GENORING_GID} -t "
      . _ShellQuote($image_name) . ' ' . _ShellQuote($service_src_path),
    "Failed to build container (service ${module}[$service])",
    1,
    1
  );
  if (!$custom_image_name) {
    my $services = GetServices();
    if (exists($services->{$service}) && ($services->{$service} eq $module)) {
      ApplyServiceOverrides($service, 1);
    }
  }
}


=pod

=head2 _EnsureDockerBuildx

B<Description>: Checks that the Docker buildx (BuildKit) plugin is available
and enabled, and proposes to enable it otherwise. If buildx is not available,
not enabled or the user declined to enable it, removes it from
$Genoring::DOCKER_BUILD_COMMAND so that container images are built without
buildx. Does nothing if the "skip-checks" flag is set.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub _EnsureDockerBuildx {
  return if $g_flags->{'skip-checks'};
  my $disable_buildx = 0;
  eval {
    my $output = Run("$Genoring::DOCKER_COMMAND buildx ls 2>&1", '', 1);
    if ($output =~ /\buse\b/) {
      if (Confirm("WARNING: Docker buildx (BuildKit plugin) is not enabled. It may be a problem if running ARM architectures. Do you want to enable it?")) {
        eval {
          $output = Run("$Genoring::DOCKER_COMMAND buildx create --use 2>&1", '', 1);
        };
        if ($@) {
          warn "WARNING: Failed to enable Docker buildx:\n$@\nGenoRing will try building the container image without buildx.\n";
          $disable_buildx = 1;
        }
      }
      else {
        $disable_buildx = 1;
      }
    }
  };
  if ($@) {
    warn "WARNING: '$Genoring::DOCKER_COMMAND buildx' command not available! It is recommended to install Docker buildx (multi-platform build, see https://docs.docker.com/build/building/multi-platform/). GenoRing will try building the container image without buildx.\n";
    warn $@ if $g_debug;
    $disable_buildx = 1;
  }
  if ($disable_buildx) {
    $Genoring::DOCKER_BUILD_COMMAND =~ s/ buildx//;
  }
}


=pod

=head2 _ShellQuote

B<Description>: Quotes the given value for shell usage: with double quotes on
Windows/DOS systems, and with single quotes (and escaped inner single quotes)
otherwise.

B<ArgsCount>: 1

=over 4

=item $value: (string) (R)

The value to quote.

=back

B<Return>: (string)

The quoted value.

=cut

sub _ShellQuote {
  my ($value) = @_;
  if (('Win32' eq GetOs()) || ($Genoring::COMPATIBILITY =~ /\bdos\b/)) {
    $value =~ s/"/\\"/g;
    return "\"$value\"";
  }
  $value =~ s/'/'\\''/g;
  return "'$value'";
}


=pod

=head2 _BuildServiceOverride

B<Description>: Builds one service override stage: rewrites "FROM"
instructions of the given override Dockerfile that use the base image to use
the previous stage image instead, adds the platform option if needed, then
builds the resulting image in a temporary Dockerfile. Dies if the Dockerfile
can not be read or written, or if it does not use the base image in a "FROM"
instruction. Removes any previous image with the same name before building.

B<ArgsCount>: 5-6

=over 4

=item $dockerfile: (string) (R)

The override Dockerfile path.

=item $module: (string) (R)

The module name declaring the override.

=item $base_image: (string) (R)

The base image the override is applied to.

=item $previous_image: (string) (R)

The image to chain the override on (i.e. base image or previous override stage
image).

=item $output_image: (string) (R)

The name of the Docker image to generate.

=item $labels: (hash ref) (O)

Docker labels to set on the generated image.

=back

B<Return>: (nothing)

=cut

sub _BuildServiceOverride {
  my ($dockerfile, $module, $base_image, $previous_image, $output_image, $labels) = @_;
  my $dockerfile_fh;
  open($dockerfile_fh, '<:utf8', $dockerfile)
    or die "ERROR: Unable to read service override Dockerfile '$dockerfile': $!\n";
  my $docker_source = do { local $/; <$dockerfile_fh> };
  close($dockerfile_fh);

  my $replaced = 0;
  $docker_source =~ s{
    ^([ \t]*FROM[ \t]+(?:--platform=\S+[ \t]+)?)
    (\S+)
    (.*)$
  }{
    my ($prefix, $image, $suffix) = ($1, $2, $3);
    if ($image eq $base_image) {
      $replaced++;
      $prefix . $previous_image . $suffix;
    }
    else {
      $&;
    }
  }gimex;
  if (!$replaced) {
    die "ERROR: Override Dockerfile '$dockerfile' does not use the base image '$base_image' in a FROM instruction.\n";
  }

  if ($g_flags->{'platform'} && ($g_flags->{'platform'} ne $Genoring::DEFAULT_ARCHITECTURE)) {
    my $platform = $g_flags->{'platform'};
    $docker_source =~ s/^([ \t]*FROM[ \t]+)(?!--platform=)/$1--platform=$platform /mg;
  }

  _EnsureDockerBuildx();
  my ($temp_fh, $temp_path) = tempfile('genoring-override-XXXXXX', SUFFIX => '.dockerfile', UNLINK => 1);
  print {$temp_fh} $docker_source
    or die "ERROR: Unable to write temporary override Dockerfile for module '$module': $!\n";
  close($temp_fh)
    or die "ERROR: Unable to close temporary override Dockerfile for module '$module': $!\n";

  if (_GetDockerImageId($output_image)) {
    Run(
      "$Genoring::DOCKER_COMMAND image rm -f " . _ShellQuote($output_image),
      "Failed to remove previous override image '$output_image'.",
      1,
      $g_debug || $g_flags->{'verbose'}
    );
  }
  my $no_cache = $g_flags->{'no-cache'} ? '--no-cache' : '';
  my $label_args = '';
  foreach my $label (sort keys(%{$labels || {}})) {
    $label_args .= '--label ' . _ShellQuote("$label=" . ($labels->{$label} // '')) . ' ';
  }
  my $context = File::Basename::dirname($dockerfile);
  Run(
    "$Genoring::DOCKER_BUILD_COMMAND $no_cache $label_args--build-arg GENORING_UID=$ENV{GENORING_UID} --build-arg GENORING_GID=$ENV{GENORING_GID} -f "
      . _ShellQuote($temp_path) . ' -t ' . _ShellQuote($output_image) . ' ' . _ShellQuote($context),
    "Failed to build service override from module '$module'.",
    1,
    1
  );
}


=pod

=head2 BuildMissingContainers

B<Description>: Builds all missing containers from which sources are
available.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub BuildMissingContainers {

  # Get module services.
  my $services = GetServices();

  my $service_overrides = GetConfig()->{'service_overrides'} || {};

  # Check missing containers.
  foreach my $service (keys(%$services)) {
    my $module = $services->{$service};
    my $image_id = Run("$Genoring::DOCKER_COMMAND images -q $service:latest 2>&1");
    if (!$image_id) {
      # Check if we got sources
      if (-d "$Genoring::MODULES_DIR/$module/src/$service") {
        # Got sources, build (overrides are applied as well).
        print "Build missing service $module:$service.\n";
        Build($module, $service);
        next;
      }
    }
    # Check missing override images (they may have been removed or built by
    # another instance on another host).
    my $override_image = ($service_overrides->{$service} || {})->{'image'};
    if ($override_image && !_GetDockerImageId($override_image)) {
      print "Build missing override image of service $module:$service.\n";
      ApplyServiceOverrides($service, 0);
    }
  }
}


=pod

=head2 DeleteAllContainers

B<Description>: Remove all containers to rebuild or reload them.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub DeleteAllContainers {

  # Get module services.
  my %services;
  my $modules = GetModules();
  foreach my $module (@$modules) {
    foreach my $service (@{GetModuleServices($module)}) {
      $services{$service} = $module;
    }
  }


  # Check missing containers.
  foreach my $service (keys(%services)) {
    my $image_id = Run("$Genoring::DOCKER_COMMAND images -q $service:latest 2>&1");
    if ($image_id) {
      print "  - Removing container '$service'...\n";
      # Check if container is running and stop it unless it is not running the
      # same image.
      # @todo The following code does not take into account non-genoring project
      # names (ie. my $service_name = GetContainerName($service)). Since multiple
      # projects may run with the same image, each should be checked.
      my ($id, $state, $name, $image) = IsContainerRunning($service);
      if ($id) {
        if ($image && !_IsServiceImage($service, $image)) {
          die "ERROR: DeleteAllContainers: A container with the same name ($service) but a different image ($image) is currently running. Please stop it manually.";
        }
        Run(
          "$Genoring::DOCKER_COMMAND stop $id",
          "Failed to stop container '$service' (image $image)!",
          0,
          $g_debug || $g_flags->{'verbose'}
        );
        Run(
          "$Genoring::DOCKER_COMMAND container prune -f",
          "Failed to prune containers!",
          0,
          $g_debug || $g_flags->{'verbose'}
        );
      }
      my $module = $services{$service};
      Run(
        "$Genoring::DOCKER_COMMAND image rm -f $service",
        "Failed to remove image (service ${module}[$service])!",
        1,
        $g_debug || $g_flags->{'verbose'}
      );
      print "    ...OK.\n";
    }
  }
}


=pod

=head2 GetConfig

B<Description>: Returns GenoRing config.

B<ArgsCount>: 0

B<Return>: (hash ref)

The GenoRing config.

=cut

sub GetConfig {
  # Load config if not set or if just the project name is set.
  if (!$_g_config
      || !%$_g_config
      || ((1 == %$_g_config) && exists($_g_config->{'project'}))
  ) {
    # Load config.
    if (-f $Genoring::CONFIG_FILE) {
      my $yaml = ReadYaml($Genoring::CONFIG_FILE);
      $_g_config = $yaml->[0];
    }
    else {
      $_g_config = {};
    }
  }
  return $_g_config;
}


=pod

=head2 SaveConfig

B<Description>: Saves GenoRing config.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub SaveConfig {
  if (!$_g_modules || !$_g_modules->{'config'}) {
    # Initialize module cache.
    GetModulesConfig();
  }
  if (!$_g_config) {
    # Initialize config cache.
    GetConfig();
  }
  my $service_overrides = $_g_config->{'service_overrides'} || {};
  foreach my $module_config (values(%{$_g_modules->{'config'}})) {
    next if ('HASH' ne ref($module_config) || 'HASH' ne ref($module_config->{'services'}));
    delete($module_config->{'services'}->{$_})
      foreach grep { /\.(?:merge|override)\z/ } keys(%{$module_config->{'services'}});
  }
  my $config = {
    'project' => GetProjectName(),
    'version' => $Genoring::GENORING_VERSION,
    'no_exposed_volumes' => $g_flags->{'no-exposed-volumes'} || '',
    'modules' => $_g_modules->{'config'},
    'volume_mapping' => $_g_config->{'volume_mapping'} // {},
  };
  $config->{'service_overrides'} = $service_overrides if %$service_overrides;
  $config->{'networks'} = $_g_config->{'networks'}
    if (('HASH' eq ref($_g_config->{'networks'})) && %{$_g_config->{'networks'}});
  $config->{'no_exposed_ports'} = 1 if ($_g_config->{'no_exposed_ports'});
  $config->{'managed_instances'} = $_g_config->{'managed_instances'}
    if (('HASH' eq ref($_g_config->{'managed_instances'})) && %{$_g_config->{'managed_instances'}});
  WriteYaml($Genoring::CONFIG_FILE, $config, "# GenoRing config file\n");
}


=pod

=head2 GetModulesConfig

B<Description>: Returns GenoRing module config.

B<ArgsCount>: 0

B<Return>: (hash ref)

The modules config. Keys are module names and values are module config hashes.

=cut

sub GetModulesConfig {
  my $module_fh;
  # Get module config.
  if (!$_g_modules->{'config'}) {
    my $config = GetConfig();
    $_g_modules->{'config'} = $config->{'modules'} // {};
  }
  return $_g_modules->{'config'};
}


=pod

=head2 GetModules

B<Description>: Returns a list of GenoRing modules.

B<ArgsCount>: 0-1

=over 4

=item $module_mode: (integer) (O)

If 1, only returns enabled modules, if 0 only returns disabled available modules
and if not set, returns all available modules.

=back

B<Return>: (array ref)

The list of modules.

=cut

sub GetModules {
  my ($module_mode) = @_;
  my $modules;

  if (defined($module_mode) && ($module_mode !~ m/^\d+$/)) {
    if ($module_mode eq 'enabled') {
      $module_mode = 1;
    }
    elsif ($module_mode eq 'disabled') {
      $module_mode = 0;
    }
    else {
      $module_mode = undef;
    }
  }

  if (!defined($module_mode)) {
    if (!exists($_g_modules->{'all'})) {
      # Get all available modules.
      opendir(my $dh, "$Genoring::MODULES_DIR")
        or die "ERROR: GetModules: Failed to list '$Genoring::MODULES_DIR' directory!\n$!";
      $_g_modules->{'all'} = [ sort grep { $_ =~ m/^$Genoring::MODULE_NAME_REGEX$/ && -d "$Genoring::MODULES_DIR/$_" } readdir($dh) ];
    }
    $modules = $_g_modules->{'all'};
  }
  elsif ((0 == $module_mode) && exists($_g_modules->{'disabled'})) {
    $modules = $_g_modules->{'disabled'};
  }
  elsif ((1 == $module_mode) && exists($_g_modules->{'enabled'})) {
    $modules = $_g_modules->{'enabled'};
  }
  else {
    # No cache.
    my %modules;
    # Get module config.
    GetModulesConfig();

    if (0 == $module_mode) {
      if ($_g_modules->{'config'}) {
        foreach my $module (keys(%{$_g_modules->{'config'}})) {
          if ('enabled' ne $_g_modules->{'config'}->{$module}->{'status'}) {
            $modules{$module} = $module;
          }
        }
        $_g_modules->{'disabled'} = [ sort values(%modules) ];
      }
      $modules = $_g_modules->{'disabled'} || [];
    }
    elsif (1 == $module_mode) {
      if ($_g_modules->{'config'}) {
        foreach my $module (keys(%{$_g_modules->{'config'}})) {
          if ('enabled' eq $_g_modules->{'config'}->{$module}->{'status'}) {
            $modules{$module} = $module;
          }
        }
        $_g_modules->{'enabled'} = [ sort values(%modules) ];
      }
      $modules = $_g_modules->{'enabled'} || [];
    }
  }

  # Filter ALL CAPS example modules. Valid names only contain alpha-numeric
  # characters and underscores, don't start by a number and must contain at
  # least one lower case letter.
  $modules = [grep(m/^(?:[a-z]\w*|[A-Z]\w*[a-z]\w*)$/, @$modules)];
  return $modules;
}


=pod

=head2 GetServices

B<Description>: Returns the list of GenoRing services (of enabled modules).

B<ArgsCount>: 0

B<Return>: (hash ref)

The list of services. Keys are service names and values are modules they belong
to.

=cut

sub GetServices {
  if (!defined($_g_services) || !%$_g_services) {
    my %services;
    my $modules = GetModules(1);
    foreach my $module (@$modules) {
      foreach my $service (@{GetModuleServices($module)}) {
        $services{$service} = $module;
      }
    }
    $_g_services = \%services;
  }

  return $_g_services;
}


=pod

=head2 GetContainerName

B<Description>: Returns the container service name of a given service.

B<ArgsCount>: 1

=over 4

=item $service: (string) (R)

Service name.

=back

B<Return>: (string)

The container service name.

=cut

sub GetContainerName {
  my ($service) = @_;

  if (!defined($service)) {
    die "ERROR: GetContainerName: No service provided!";
  }

  my $service_name = $service;
  $service_name =~ s/^genoring/$ENV{'COMPOSE_PROJECT_NAME'}/;
  return $service_name;
}


=pod

=head2 GetVolumeName

B<Description>: Returns the Docker volume name of a given volume.

B<ArgsCount>: 1

=over 4

=item $volume: (string) (R)

Volume name.

=back

B<Return>: (string)

The Docker volume name.

=cut

sub GetVolumeName {
  my ($volume) = @_;

  if (!defined($volume)) {
    die "ERROR: GetVolumeName: No volume provided!";
  }

  my $volume_name = $volume;
  if ($Genoring::COMPATIBILITY !~ /\bdc1\b/) {
    $volume_name =~ s/^genoring-/$ENV{'COMPOSE_PROJECT_NAME'}-/;
  }
  return $volume_name;
}


=pod

=head2 GetModuleServices

B<Description>: Returns a list of services provided by the given module.

B<ArgsCount>: 1-3

=over 4

=item $module: (string) (R)

Module name.

=item $include: (string) (O)

If left empty or set to 'enabled', only includes enabled services. If set to
'disabled', only provide 'disabled' services, if set to 'alt', provides
alternative services (enabled or not) and if set to all, provides all the above.

=item $alternative_override: (string|undef) (O)

Alternative to use instead of the currently configured one. An explicit
undefined value selects the default services.

=back

B<Return>: (array ref)

The list of services.

=cut

sub GetModuleServices {
  my ($module, $include, $alternative_override) = @_;

  if (!defined($module)) {
    die "ERROR: GetModuleServices: No module name provided!";
  }

  my $module_config = GetModuleConf($module);
  my $external_services = $module_config->{'external_services'} || {};
  my $active_alternative = @_ >= 3 ? $alternative_override : $module_config->{'alternative'};
  my $service_statuses = $module_config->{'services'} || {};
  my $services_dir = File::Spec->catdir($Genoring::MODULES_DIR, $module, 'services');
  my $alt_dir = File::Spec->catdir($services_dir, 'alt');
  my %services;
  my @services_list;

  my $is_service_disabled = sub {
    my ($service_name) = @_;
    my $status = $service_statuses->{$service_name}->{'status'} || 'enabled';
    return ('disabled' eq $status);
  };

  if (-d $services_dir) {
    if (opendir(my $dh, $services_dir)) {
      my @service_files = grep {
        $_ =~ m/^[^\.].*\.yml$/
          && $_ !~ m/\.(?:merge|override)\.yml$/
          && -r File::Spec->catfile($services_dir, $_)
      } readdir($dh);
      foreach my $service_yml (@service_files) {
        my $service = substr($service_yml, 0, -4);
        if (($service_statuses->{$service} && ('disabled' eq ($service_statuses->{$service}->{'status'} || 'enabled')))
          || $is_service_disabled->($service)
        ) {
          next;
        }
        $services{$service} = $service;
      }
      closedir($dh);
    }
    else {
      warn "WARNING: GetModuleServices: Failed to list '$services_dir' directory!\n$!";
    }
  }

  if ($active_alternative) {
    my $alternatives = GetModuleAlternatives($module);
    my $alternative = $alternatives->{$active_alternative};
    if ($alternative) {
      my $changes = _GetAlternativeChanges($alternative);
      foreach my $old_service (keys(%{$changes->{'substitute'}}), @{$changes->{'remove'}}) {
        delete($services{$old_service});
      }
      foreach my $new_service (values(%{$changes->{'substitute'}}), @{$changes->{'add'}}) {
        if (-r File::Spec->catfile($alt_dir, "$new_service.yml")) {
          $services{$new_service} = $new_service;
        }
      }
    }
  }

  foreach my $external_service (keys(%$external_services)) {
    delete($services{$external_service});
  }

  if (!$include || ('enabled' eq $include) || ('all' eq $include)) {
    @services_list = sort keys(%services);
  }

  if ($include) {
    if (('disabled' eq $include) || ('all' eq $include)) {
      foreach my $service (sort keys(%$service_statuses)) {
        next if $service =~ /\.(?:merge|override)$/;
        if ('disabled' eq ($service_statuses->{$service}->{'status'} || 'enabled')) {
          push(@services_list, $service);
        }
      }
      foreach my $external_service (keys(%$external_services)) {
        push(@services_list, $external_service);
      }
    }
    if (('alt' eq $include) || ('all' eq $include)) {
      if (-d $alt_dir) {
        opendir(my $dh, $alt_dir) || die "ERROR: GetModuleServices: Failed to list '$alt_dir' directory!\n$!";
        foreach my $alt_yml (grep {
          $_ =~ m/^[^\.].*\.yml$/
            && $_ !~ m/\.(?:merge|override)\.yml$/
            && -r File::Spec->catfile($alt_dir, $_)
        } readdir($dh)) {
          my $service = substr($alt_yml, 0, -4);
          push(@services_list, $service);
        }
        closedir($dh);
      }
    }
  }

  my %seen = map { $_ => $_ } @services_list;
  @services_list = sort values(%seen);

  return \@services_list;
}


=pod

=head2 GetModuleAlternatives

B<Description>: Returns a list of available alternatives for a module.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module name.

=back

B<Return>: (hash ref)

The list of alternatives keyed by names.

=cut

sub GetModuleAlternatives {
  my ($module) = @_;

  if (!defined($module)) {
    die "ERROR: GetModuleAlternatives: No module name provided!";
  }

  # Get all available alternatives.
  my $alternatives = {};
  my $info = GetModuleInfo($module);
  if (exists($info->{'alternatives'})) {
    $alternatives = $info->{'alternatives'};
  }

  return $alternatives;
}


=pod

=head2 GetModuleInfo

B<Description>: Returns details of a given available module.
WARNNG: The version may be different from what is installed if the module has
not been upgraded.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module name.

=back

B<Return>: (hash ref)

The module details or an empty hash if the module is not available.
Ex.:
  {
    'name' => 'Gigwa',
    'version' => '1.0',
    'volumes' => {
      'genoring-volume-gigwa-config' => {
        'mapping' => 'volumes/gigwa/config',
        'type' => 'exposed',
        'name' => 'Gigwa config files',
        'description' => 'Contains Gigwa Tomcat config files.',
      },
    },
    'dependencies' => {
      'volumes' => [
        'requires genoring genoring-data-volume',
        'requires genoring genoring-backups-volume',
      ],
      'services' => [
        'genoring-gigwa BEFORE genoring genoring-proxy',
        'genoring-gigwa AFTER gigwa genoring-mongodb',
      ],
    },
    'description' => 'A tool to explore large amounts of genotyping data by filtering it.',
    'genoring_script_version' => '1.0-alpha1',
    'services' => {
      'genoring-gigwa' => {
        'name' => 'Gigwa Tomcat',
        'description' => 'The Gigwa web application part.',
        'version' => '1.0',
      },
    },
  };

=cut

sub GetModuleInfo {
  my ($module) = @_;

  if (!defined($module)) {
    die "ERROR: GetModuleInfo: No module name provided!";
  }

  if (!$_g_modules_info->{$module}) {
    $_g_modules_info->{$module} = {};
    if (-f "$Genoring::MODULES_DIR/$module/$module.yml") {
      my $yaml = ReadYaml("$Genoring::MODULES_DIR/$module/$module.yml");
      $_g_modules_info->{$module} = $yaml->[0];
    }
  }
  return $_g_modules_info->{$module};
}


=pod

=head2 GetVolumes

B<Description>: Returns the list of GenoRing volumes (of enabled modules).

B<ArgsCount>: 0

B<Return>: (hash ref)

The list of volumes. Keys are volume names and values are array of modules using
them.

=cut

sub GetVolumes {
  if (!defined($_g_volumes) || !%$_g_volumes) {
    my %volumes;
    my $modules = GetModules(1);
    foreach my $module (@$modules) {
      # @todo We currently don't have modules using shared volumes.
      foreach my $volume (@{GetModuleVolumes($module, 'all')}) {
        $volumes{$volume} ||= [];
        push(@{$volumes{$volume}}, $module);
      }
    }
    $_g_volumes = \%volumes;
  }

  return $_g_volumes;
}


=pod

=head2 GetModuleVolumes

B<Description>: Returns a list of shared volumes defined by the given module.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

Module name.

=item $type: (string) (O)

Type of volume. One of 'defined', 'shared', 'exposed', 'used', 'all'.
Default to 'defined'.
Note: 'defined' and 'shared' should return the same list: 'defined' gets shared
volumes from their definitions in the module "volumes" directory while 'shared'
gets its volume list from the "volumes" key in the module info YAML.

=back

B<Return>: (array ref)

The list of volumes.

=cut

sub GetModuleVolumes {
  my ($module, $type) = @_;

  if (!defined($module)) {
    die "ERROR: GetModuleVolumes: No module name provided!";
  }
  my @volumes;
  if (!$type || ('defined' eq $type)) {
    # Get all defined volumes.
    if (-d "$Genoring::MODULES_DIR/$module/volumes") {
      if (opendir(my $dh, "$Genoring::MODULES_DIR/$module/volumes")) {
        @volumes = sort map { s/\.yml$//; $_ } (grep { $_ =~ m/^[^\.].*\.yml$/ && -r "$Genoring::MODULES_DIR/$module/volumes/$_" } readdir($dh));
      }
      else {
        warn "WARNING: GetModuleVolumes: Failed to list '$Genoring::MODULES_DIR/$module/volumes' directory!\n$!";
      }
    }
  }
  else {
    # Other cases.
    my $module_info = GetModuleInfo($module);
    if (('used' eq $type) || ('all' eq $type)) {
      foreach my $volume_dep (@{$module_info->{'dependencies'}->{'volumes'}}) {
        my $dependencies = ParseDependencies($volume_dep);
        foreach my $dependency (@{$dependencies->{'dependencies'}}) {
          if ($dependency->{'element'}) {
            push(@volumes, $dependency->{'element'});
          }
          else {
            my $dep_module_info = GetModuleInfo($dependency->{'module'});
            foreach my $dep_volume (keys(%{$dep_module_info->{'volumes'} || {}})) {
              if ('shared' eq $dep_module_info->{'volumes'}->{$dep_volume}->{'type'}) {
                push(@volumes, $dep_volume);
              }
            }
          }
        }
      }
    }
    if (('shared' eq $type) || ('exposed' eq $type) || ('all' eq $type)) {
      foreach my $volume (keys(%{$module_info->{'volumes'}})) {
        if (('all' eq $type)
            || ($type eq $module_info->{'volumes'}->{$volume}->{'type'})
        ) {
          push(@volumes, $volume);
        }
      }
    }
  }
  return [sort @volumes];
}


=pod

=head2 GetEnvVariable

B<Description>: Gets the value of an environment variable in a given env file.

B<ArgsCount>: 2

=over 4

=item $env_file: (string) (R)

The environment file path.

=item $variable: (string) (R)

The setting variable name.

=back

B<Return>: (string)

The variable value if found or undef otherwise.

=cut

sub GetEnvVariable {
  my ($env_file, $variable) = @_;
  my $value;
  if (! $env_file) {
    die "ERROR: GetEnvVariable: No environment file provided!";
  }
  if (! -r $env_file) {
    die "ERROR: GetEnvVariable: Cannot access environment file '$env_file'!";
  }
  if (! $variable) {
    die "ERROR: GetEnvVariable: No environment variable name provided!";
  }

  my $env_fh;
  if (open($env_fh, '<:utf8', $env_file)) {
    while (my $line = <$env_fh>) {
      if ($line =~ m/^\s*$variable\s*[=:]\s*(.*)$/) {
        $value = $1;
      }
    }
    close($env_fh);
  }
  else {
    die "ERROR: failed to open environment file '$env_file':\n$!\n";
  }

  return $value;
}


=pod

=head2 SetEnvVariable

B<Description>: Sets the value of an environment variable in a given env file.

B<ArgsCount>: 3

=over 4

=item $env_file: (string) (R)

The environment file path.

=item $variable: (string) (R)

The setting variable name.

=item $value: (string) (R)

The new setting variable value.

=back

B<Return>: (nothing)

=cut

sub SetEnvVariable {
  my ($env_file, $variable, $value) = @_;

  if (! $env_file) {
    die "ERROR: SetEnvVariable: No environment file provided!";
  }
  if (! -r $env_file) {
    die "ERROR: SetEnvVariable: Cannot access environment file '$env_file'!";
  }
  if (! $variable) {
    die "ERROR: SetEnvVariable: No environment variable name provided!";
  }

  $value //= '';

  my $env_fh;
  my $new_content = '';
  my $got_value = 0;
  if (open($env_fh, '<:utf8', $env_file)) {
    while (my $line = <$env_fh>) {
      if ($line =~ m/^\s*$variable\s*[=:]/) {
        if ($got_value) {
          # Remove duplicates.
          $line = '';
        }
        else {
          $line = "$variable=$value\n";
          $got_value = 1;
        }
      }
      $new_content .= $line;
    }
    close($env_fh);
    if (!$got_value) {
      # Add new value.
      $new_content .= "\n$variable=$value\n";
    }
    if (open($env_fh, '>:utf8', $env_file)) {
      print {$env_fh} $new_content;
      close($env_fh);
    }
    else {
      die "ERROR: Failed to update environment file '$env_file':\n$!\n";
    }
  }
  else {
    die "ERROR: Failed to open environment file '$env_file':\n$!\n";
  }
}


=pod

=head2 RemoveDependencyFiles

B<Description>: Remove all dependency files from the given service or from all
services.

B<ArgsCount>: 0-1

=over 4

=item $service: (string) (O)

A specific service.

=back


B<Return>: (nothing)

=cut

sub RemoveDependencyFiles {
  my ($service) = @_;
  if (-d 'dependencies') {
    # Remove all dependency files.
    if (opendir(my $dh, 'dependencies')) {
      my @dependency_files = (grep { $_ =~ m/^[\w\-\_]+\.\w+.*\.yml$/ && -r "dependencies/$_" } readdir($dh));
      closedir($dh);
      foreach my $dependency_file (@dependency_files) {
        if (!$service) {
          unlink "dependencies/$dependency_file";
        }
        elsif ($dependency_file =~ m/^$service\.\w+\.yml$/) {
          unlink "dependencies/$dependency_file";
        }
      }
    }
    else {
      warn "WARNING: Failed to access 'dependencies' directory!\n$!";
    }
  }
}


=pod

=head2 RemoveEnvFiles

B<Description>: Remove all environment files from the given module or from all
modules.

B<ArgsCount>: 0-1

=over 4

=item $module: (string) (O)

A specific module.

=back


B<Return>: (nothing)

=cut

sub RemoveEnvFiles {
  my ($module) = @_;
  if ($module) {
    # Remove module environment files.
    if (-d "$Genoring::MODULES_DIR/$module/env") {
      # List module env files.
      if (opendir(my $dh, "$Genoring::MODULES_DIR/$module/env")) {
        my @env_files = (grep { $_ =~ m/^[^\.].*\.env$/ && -r "$Genoring::MODULES_DIR/$module/env/$_" } readdir($dh));
        closedir($dh);
        foreach my $env_file (@env_files) {
          # Check if environment file exist.
          if (-e "env/${module}_$env_file") {
            unlink "env/${module}_$env_file";
          }
        }
      }
      else {
        warn "WARNING: Failed to access '$Genoring::MODULES_DIR/$module/env' directory!\n$!";
      }
    }
  }
  elsif (-d 'env') {
    # Remove all environment files.
    if (opendir(my $dh, 'env')) {
      my @env_files = (grep { $_ =~ m/^[^\.].*\.env$/ && -r "env/$_" } readdir($dh));
      closedir($dh);
      foreach my $env_file (@env_files) {
        unlink "env/$env_file";
      }
    }
    else {
      warn "WARNING: Failed to access 'env' directory!\n$!";
    }
  }
}


=pod

=head2 GetEnvironmentFiles

B<Description>: Returns the list of environment files configured for a given
module or all modules.

B<ArgsCount>: 0-1

=over 4

=item $module: (string) (O)

A specific module.

=back

B<Return>: (list)

A list of environment file paths for a given module if specified or for all
modules if not.

=cut

sub GetEnvironmentFiles {
  my @env_files;
  my ($module) = @_;
  if ($module) {
    if (-d "$Genoring::MODULES_DIR/$module/env") {
      # List module env files.
      if (opendir(my $dh, "$Genoring::MODULES_DIR/$module/env")) {
        my @module_env_files = (grep { $_ =~ m/^[^\.].*\.env$/ && -f "$Genoring::MODULES_DIR/$module/env/$_" } readdir($dh));
        closedir($dh);
        foreach my $env_file (@module_env_files) {
          # Check if environment file exist.
          if (-r "./env/${module}_$env_file") {
            push(@env_files, "./env/${module}_$env_file");
          }
        }
      }
      else {
        warn "WARNING: Failed to access '$Genoring::MODULES_DIR/$module/env' directory!\n$!";
      }
    }
  }
  elsif (-d 'env') {
    # Get all environment files.
    if (opendir(my $dh, 'env')) {
      @env_files = map { './env/' . $_ } (grep { $_ =~ m/^[^\.].*\.env$/ && -r "./env/$_" } readdir($dh));
      closedir($dh);
    }
    else {
      warn "WARNING: Failed to access 'env' directory!\n$!";
    }
  }
  return @env_files;
}


=pod

=head2 GetProjectName

B<Description>: Returns current project name.

B<ArgsCount>: 0

B<Return>: (string)

The project name.

=cut

sub GetProjectName {
  if (!$_g_config || !$_g_config->{'project'}) {
    $_g_config ||= {};
    # Try to get project name from config first.
    my $config = GetConfig();
    if (!exists($config->{'project'}) || !$config->{'project'}) {
      # If not in config, try from docker compose file.
      my $dc_fh;
      if (open($dc_fh, '<:utf8', $Genoring::DOCKER_COMPOSE_FILE)) {
        # Get project name from docker compose file if available.
        while (my $line = <$dc_fh>) {
          if ($line =~ /#\s*COMPOSE_PROJECT_NAME=(\S+)/) {
            $_g_config->{'project'} = $1;
            last;
          }
        }
      }
      elsif (exists($ENV{'COMPOSE_PROJECT_NAME'})
          && defined($ENV{'COMPOSE_PROJECT_NAME'})
          && ($ENV{'COMPOSE_PROJECT_NAME'} =~ m/\w/)
      ) {
        # Otherwise, try to get it form environment variable.
        $_g_config->{'project'} = $ENV{'COMPOSE_PROJECT_NAME'};
      }
    }
  }
  return $_g_config->{'project'} || 'genoring';
}


=pod

=head2 GetProfile

B<Description>: Returns current site environment type (dev/staging/prod).

B<ArgsCount>: 0

B<Return>: (string)

The site environment type. Must be one of 'dev', 'staging', 'prod' or 'backend'.

=cut

sub GetProfile {
  my $site_env = 'dev';
  if (-r 'env/genoring_genoring.env') {
    $site_env =
      GetEnvVariable('env/genoring_genoring.env', 'GENORING_ENVIRONMENT')
      || 'dev';
  }
  $site_env =~ s/^\s*["']\s*|\s*['"]\s*$//g;
  if ($site_env !~ m/^(?:dev|staging|prod|backend)$/) {
    die "ERROR: GetProfile: Invalid site environment : '$site_env' in '$Genoring::MODULES_DIR/genoring/env/genoring.env'! Valid profile should be one of 'dev', 'staging', 'prod' or 'backend'.\n";
  }
  return $site_env;
}


=pod

=head2 GetModuleConf

B<Description>: Retrieves a module config from the modules config file.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module name.

=back

B<Return>: (hash)

A module config hash or an empty hash if the module is not installed.

=cut

sub GetModuleConf {
  my ($module) = @_;
  GetModulesConfig();
  my $module_config = $_g_modules->{'config'}->{$module} || {};
  return $module_config;
}


=pod

=head2 SetModuleConf

B<Description>: Adds a module to module config file.

B<ArgsCount>: 1-2

=over 4

=item $module: (string) (R)

The module name.

=item $module_conf: (hash ref) (O)

The module configuration.

=back

B<Return>: (nothing)

=cut

sub SetModuleConf {
  my ($module, $module_conf) = @_;
  GetModulesConfig();
  $_g_modules->{'config'}->{$module} ||= {};

  my $module_info = GetModuleInfo($module);
  $module_conf ||= {
    'status' => 'enabled',
    'version' => $module_info->{'version'} || '',
  };
  $_g_modules->{'config'}->{$module} = $module_conf;
  SaveConfig();

  # Clear cache.
  delete($_g_modules->{'disabled'});
  delete($_g_modules->{'enabled'});
  delete($_g_modules->{'all'});
  $_g_services = {};
  $_g_volumes = {};
}


=pod

=head2 RemoveModuleConf

B<Description>: Removes a module from module config file.

B<ArgsCount>: 1

=over 4

=item $module: (string) (R)

The module name.

=back

B<Return>: (nothing)

=cut

sub RemoveModuleConf {
  my ($module) = @_;
  GetModulesConfig();
  $_g_modules->{'config'}->{$module} ||= {};

  if ($_g_modules->{'config'}->{$module}) {
    delete($_g_modules->{'config'}->{$module});
    SaveConfig();
    $_g_services = {};
    $_g_volumes = {};
  }
}


=pod

=head2 ExpandYamlArrays

B<Description>: Expands arrays not supported by CPAN::Meta::YAML.

B<ArgsCount>: 1

=over 4

=item $yaml: (mixed) (R)

YAML data (or sub-data).

=back

B<Return>: (mixed)

The YAML data with all array extended.

=cut

sub ExpandYamlArrays {
  my ($yaml) = @_;
  return $yaml if !defined($yaml);

  if ('HASH' eq ref($yaml)) {
    keys %$yaml;
    while(my($key, $subyaml) = each %$yaml) {
      $subyaml = ExpandYamlArrays($subyaml);
      $yaml->{$key} = $subyaml;
    }
  }
  elsif (ref($yaml)) {
    my $new_array = [];
    foreach my $subyaml (@$yaml) {
      $subyaml = ExpandYamlArrays($subyaml);
      push(@$new_array, $subyaml);
    }
    $yaml = $new_array;
  }
  elsif ($yaml =~ m/^\[\s*".*"\s*\]$/) {
    $yaml =~ s/^\[\s*"|"\s*\]$//g;
    $yaml = [split(/"\s*,\s*"/, $yaml)];
  }
  return $yaml;
}


=pod

=head2 ReadYaml

B<Description>: Read a YAML file into a PERL array.

B<ArgsCount>: 1-2

=over 4

=item $yaml_file: (string) (R)

YAML file path.

=item $env_files: (array ref) (O)

Optional reference to an array of path to environment files to use for
substitution.

=back

B<Return>: (array)

The YAML data into a structured array.

=cut

sub ReadYaml {
  my ($yaml_file, $env_files) = @_;
  my $y_fh;
  open($y_fh, '<:utf8', $yaml_file)
    or die "ERROR: ReadYaml: Failed to access '$yaml_file'!\n$!";
  my $yaml_text = do { local $/; <$y_fh> };
  close($y_fh);

  # Remove comments (starting only) to check if YAML is empty.
  $yaml_text =~ s/^\s*#.*\n//gm;
  if ($yaml_text !~ m/\w/) {
    # Empty YAML.
    return [];
  }
  my %environment_variables;
  if ($env_files && (ref($env_files) eq 'ARRAY')) {
    foreach my $env_file (@$env_files) {
      next unless -f $env_file;
      open(my $env_fh, '<', $env_file)
        or die "ERROR: ReadYaml: Failed to access env file '$env_file'!\n$!";
      while (my $line = <$env_fh>) {
        chomp $line;
        next if $line =~ /^\s*#/;
        next unless $line =~ /^([^=]+)=(.*)$/;
        my ($key, $value) = ($1, $2);
        $environment_variables{$key} = $value;
      }
      close($env_fh);
    }
    # Remove special environment variables.
    delete($environment_variables{'COMPOSE_PROJECT_NAME'});
    delete($environment_variables{'GENORING_HOST'});
    delete($environment_variables{'GENORING_PORT'});
    # Remplacer les variables d'environnement dans $yaml_text
    foreach my $env_var (keys(%environment_variables)) {
      $yaml_text =~ s/\$\{$env_var\}|\$$env_var\b/$environment_variables{$env_var}/g;
    }
  }

  my $yaml = [];
  eval {
    $yaml = CPAN::Meta::YAML->read_string($yaml_text)
      or die
        "ERROR: failed to load YAML file '$yaml_file':\n"
        . CPAN::Meta::YAML->errstr;
    $yaml = ExpandYamlArrays($yaml);
  };
  if ($@) {
    die "ERROR: failed to load YAML file '$yaml_file':\n$@";
  };
  return $yaml;
}


=pod

=head2 WriteYaml

B<Description>: Write YAML content to a YAML file.

B<ArgsCount>: 2-3

=over 4

=item $yaml_file: (string) (R)

YAML file path.

=item $yaml_data: (array) (R)

YAML data structure.

=item $header: (string) (O)

An optional header to add at the begining of the YAML file.
By default, the initial "---\n" is removed. If it is needed, set the $header
to "---\n". The $header can also be used to add comments. Don't forget to add
new lines at the end of comments.

=back

B<Return>: (nothing)

=cut

sub WriteYaml {
  my ($yaml_file, $yaml_data, $header) = @_;
  $header //= '';
  my $yaml_text = '';
  eval {
    my $yaml_object = CPAN::Meta::YAML->new($yaml_data);
    $yaml_text = $yaml_object->write_string()
      or die "ERROR: failed to generate YAML data for file '$yaml_file'!\n"
      . CPAN::Meta::YAML->errstr;
    # Remove optional dash header.
    $yaml_text =~ s/^---\n//;
    # Put first element of lists on the first list line.
    $yaml_text =~ s/^(\s*)-\s*\n\1  (?=\S)/$1- /gm;
  };
  if ($@) {
    die "ERROR: failed to generate YAML data for file '$yaml_file'!\n$@";
  };

  my $y_fh;
  open($y_fh, '>:utf8', $yaml_file)
    or die "ERROR: WriteYaml: Failed to write YAML file '$yaml_file'!\n$!";
  print {$y_fh} $header . $yaml_text;
  close($y_fh);
}


=pod

=head2 DeepCopy

B<Description>: Create a copy of data stucture.

B<ArgsCount>: 1

=over 4

=item $data: (mixed) (R)

The original structure.

=back

B<Return>: (mixed)

The structure clone.

=cut

sub DeepCopy {
  my ($data) = @_;

  return $data unless ref($data);

  if (ref($data) eq 'HASH') {
    my %copy;
    foreach my $key (keys(%$data)) {
      $copy{$key} = DeepCopy($data->{$key});
    }
    return \%copy;
  }

  if (ref($data) eq 'ARRAY') {
    my @copy;
    foreach my $i (0..$#$data) {
      $copy[$i] = DeepCopy($data->[$i]);
    }
    return \@copy;
  }

  return $data;
}


=pod

=head2 OverrideData

B<Description>: Overrides a data structure with a given data stucture.

B<ArgsCount>: 2

=over 4

=item $data_source: (mixed) (R)

The original structure.

=item $data_override: (mixed) (R)

The overriding structure.

=back

B<Return>: (mixed)

The overrided structure.

=cut

sub OverrideData {
  my ($data_source, $data_override) = @_;

  # No source, use override data.
  unless (defined($data_source)) {
    return DeepCopy($data_override);
  }

  # Nothing to override, remove source data.
  unless (defined($data_override)) {
    return undef;
  }

  # Source data is a scalar, override with override data.
  unless (ref($data_source)) {
    return ref($data_override)
      ? DeepCopy($data_override)
      : $data_override;
  }

  # Override data is a scalar while source data is not, override source data ref by
  # override scalar.
  unless (ref($data_override)) {
    return $data_override;
  }

  # Both are hashes, add new keys and override existings.
  if ((ref($data_source) eq 'HASH')
      && (ref($data_override) eq 'HASH')
  ) {
    my $merged_hash = DeepCopy($data_source);
    foreach my $key (keys(%$data_override)) {
      if (exists($merged_hash->{$key})) {
        my $override_value = OverrideData($merged_hash->{$key}, $data_override->{$key});
        if (defined($override_value)) {
          $merged_hash->{$key} = $override_value;
        }
        else {
          delete($merged_hash->{$key});
        }
      }
      else {
        $merged_hash->{$key} = DeepCopy($data_override->{$key});
      }
    }
    return $merged_hash;
  }

  # Both are arrays or not the same references, override all values.
  return DeepCopy($data_override);
}


=pod

=head2 MergeData

B<Description>: Merges 2 data structures.

B<ArgsCount>: 2

=over 4

=item $data_source: (mixed) (R)

The original structure.

=item $data_merge: (mixed) (R)

The structure to merge.

=back

B<Return>: (mixed)

The merged structure.

=cut

sub MergeData {
  my ($data_source, $data_merge) = @_;

  # No source, use merge data.
  unless (defined($data_source)) {
    return DeepCopy($data_merge);
  }

  # Nothing to merge, use source data.
  unless (defined($data_merge)) {
    return DeepCopy($data_source);
  }

  # Source data is a scalar, override with merge data.
  unless (ref($data_source)) {
    return ref($data_merge)
      ? DeepCopy($data_merge)
      : $data_merge;
  }

  # Merge data is a scalar while source data is not, override source data ref by
  # merge scalar.
  unless (ref($data_merge)) {
    return $data_merge;
  }

  # Both are hashes, add new keys and merge existings.
  if ((ref($data_source) eq 'HASH')
      && (ref($data_merge) eq 'HASH')
  ) {
    my $merged_hash = DeepCopy($data_source);
    foreach my $key (keys(%$data_merge)) {
      if (exists($merged_hash->{$key})) {
        $merged_hash->{$key} = MergeData($merged_hash->{$key}, $data_merge->{$key});
      }
      else {
        $merged_hash->{$key} = DeepCopy($data_merge->{$key});
      }
    }
    return $merged_hash;
  }

  # Both are arrays, merge values.
  if ((ref($data_source) eq 'ARRAY')
      && (ref($data_merge) eq 'ARRAY')
  ) {
    my $merged_array = DeepCopy($data_source);
    push(@$merged_array, @{DeepCopy($data_merge)});
    return $merged_array;
  }

  # Not the same references, override with merge data.
  return DeepCopy($data_merge);
}


=pod

=head2 ParseDependencies

B<Description>: Parses a dependency line to extract dependencies. See
$Genoring::CONSTRAINT_TYPE_REGEX and $Genoring::DEPENDENCY_REGEX.

B<ArgsCount>: 1

=over 4

=item $dependencies: (string) (R)

A dependency string of the following format:
  [PROFILE:][SERVICE] <"REQUIRES"|"CONFLICTS"|"BEFORE"|"AFTER"> CONSTRAINT [or CONSTRAINT] ...
Ex.:
  # Volume examples:
  'REQUIRES genoring >= 1.0 genoring-backups-volume'
  'REQUIRES genoring genoring-backups-volume'
  # Service examples:
  'genoring-gigwa BEFORE genoring genoring-proxy'

=back

B<Return>: (hash ref)

A dependency hash of the form:
  {
    'constraint' => <constraint>,
    'dependencies' => [
      {
        'module' => <module_name>,
        'version_constraint' => <version_constraint>,
        'major_version' => <string>,
        'minor_version' => <string>,
        'element' => <service_or_volume_name>,
      },
      {
        'module' => <module_name>,
        'version_constraint' => <version_constraint>,
        'major_version' => <string>,
        'minor_version' => <string>,
        'element' => <service_or_volume_name>,
      },
      ...
    ],
  }

=cut

sub ParseDependencies {
  my ($dependencies) = @_;

  my ($profiles, $service, $constraint) = $dependencies =~ m/^$Genoring::PROFILE_CONSTRAINT_REGEX\s*$Genoring::SERVICE_CONSTRAINT_REGEX\s*$Genoring::CONSTRAINT_TYPE_REGEX/;
  if (!$constraint) {
    return {};
  }
  # Remove what has been matched already.
  $dependencies =~ s/^$Genoring::PROFILE_CONSTRAINT_REGEX\s*$Genoring::SERVICE_CONSTRAINT_REGEX\s*$Genoring::CONSTRAINT_TYPE_REGEX\s+//;
  my @module_dependencies;
  my @module_dependencies_to_parse = split(/\s+[oO][rR]\s+/, $dependencies);
  my $dep;
  while (($dep = shift(@module_dependencies_to_parse))
    && ($dep =~ m/$Genoring::DEPENDENCY_REGEX/g)
  ) {
    push(
      @module_dependencies,
      {
        'module' => $1,
        'version_constraint' => $2 || '=',
        'major_version' => $3,
        'minor_version' => $4,
        'stability' => $5,
        'element' => $6,
      }
    );
  }
  if (@module_dependencies_to_parse) {
    die "ERROR: Failed to parse module dependency line:\n  $dependencies\n";
  }
  return {
    'profiles' => [split(/\s*,\s*/, $profiles || '')],
    'service' => $service,
    'constraint' => uc($constraint),
    'dependencies' => \@module_dependencies,
  };
}


=pod

=head2 ClearInternalCache

B<Description>: Clears cache data.

B<ArgsCount>: 0-1

=over 4

=item $category: (string) (O)

Only clear the given category of cache. Could be one of: 'modules',
'services' or 'volumes'.

=back

B<Return>: (nothing)

=cut

sub ClearInternalCache {
  my ($category) = @_;
  if (!$category) {
    $_g_config = undef;
    $_g_modules = {};
    $_g_services = {};
    $_g_volumes = {};
    $_g_modules_info = {};
  }
  elsif ($category eq 'modules') {
    $_g_modules = {};
    $_g_modules_info = {};
  }
  elsif ($category eq 'services') {
    $_g_services = {};
  }
  elsif ($category eq 'volumes') {
    $_g_volumes = {};
  }
  else {
    print "WARNING: Unknown cache category: '$category'\n";
  }
}


=pod

=head2 Confirm

B<Description>: Ask a question and get user confirmation. Unless
$ignore_flags is set, the "-yes" and "-no" flags automatically answer the
question.

B<ArgsCount>: 1-2

=over 4

=item $message: (string) (R)

Confirmation message. The message does not need to have "(y/n)" in the end as it
is automatically added.

=item $ignore_flags: (boolean) (O)

If 1 (TRUE), the "-yes" and "-no" flags are ignored and the user is always
asked.

=back

B<Return>: (bool)

1 if confirmed (yes) and 0 otherwise.

=cut

sub Confirm {
  my ($message, $ignore_flags) = @_;

  if (!$ignore_flags) {
    if ($g_flags->{'yes'}) {
      return 1;
    }
    elsif ($g_flags->{'no'}) {
      return 0;
    }
  }

  print "$message (y/n) ";
  my $user_input = <STDIN>;
  if ($user_input !~ m/^y/i) {
    return 0;
  }
  return 1;
}


=pod

=head2 GetOs

B<Description>: Returns the OS architecture (simplified).

B<ArgsCount>: 0

B<Return>: (string)

The OS architecture. One of: 'Mac', 'Unix', 'Win32' or 'unsup'.
See %Genoring::OS.

=cut

sub GetOs {
  my $oskey = lc $^O;
  return $Genoring::OS{$oskey} || $Genoring::OS{''};
}


=pod

=head2 CanUseExposedVolumes

B<Description>: Tells if the Docker version should support properly file
system exposition (1) or if will rais problems (2) (very slow, unsupported
permission transfer, ...).

B<ArgsCount>: 0

B<Return>: (bool)

1 if exposed volumes should be used, 0 otherwise.

=cut

sub CanUseExposedVolumes {
  my $os = GetOs();
  return 1 if $os eq 'Unix';
  return 0;
}


=pod

=head2 RestrictPermissions

B<Description>: Restricts the access permissions of a file or a directory to
its owner (ie. removes group and other permissions) if it is not already the
case. It relies on Perl portable stat() and chmod() functions. Nothing is done
with a native Windows Perl as Windows permissions (ACL) can not be managed that
way. On file systems that do not support Unix permissions (ie. NTFS or FAT file
systems mounted on a Unix system), the change has no effect and 0 is returned.
When root manages the instance on behalf of the GenoRing user (see
CheckGenoringUser()), the path owner is also set to that user.

B<ArgsCount>: 2

=over 4

=item $path: (string) (R)

Path of the file or directory.

=item $mode: (integer) (R)

Permissions to set when the current ones are not restricted (ie.
$Genoring::PRIVATE_DIR_MODE or $Genoring::PRIVATE_FILE_MODE).

=back

B<Return>: (bool)

1 if the path is missing, restricted to its owner or if permissions can not be
managed (Windows), 0 otherwise.

=cut

sub RestrictPermissions {
  my ($path, $mode) = @_;

  return 1 if 'Win32' eq GetOs();
  my @stats = stat($path);
  return 1 if !@stats;
  # When root manages the instance on behalf of the GenoRing user (see
  # CheckGenoringUser()), make sure that user remains the owner, otherwise it
  # could not read restricted files.
  if ((0 == $>)
      && ($g_exec_prefix =~ m/^sudo --user=#(\d+)/)
      && ($stats[4] != $1)
  ) {
    chown($1, -1, $path)
      or warn "WARNING: Unable to change the owner of '$path': $!\n";
  }
  # Already restricted.
  return 1 if !($stats[2] & 077);
  if (!chmod($mode, $path)) {
    warn "WARNING: Unable to restrict permissions of '$path': $!\n";
    return 0;
  }
  # Check the file system took the change into account.
  @stats = stat($path);
  return (@stats && !($stats[2] & 077)) ? 1 : 0;
}


=pod

=head2 SecureInstanceFiles

B<Description>: Makes sure the current instance files and directories that may
contain sensitive data (passwords, database dumps, ...) are only accessible by
their owner: the "env" directory and its files, the GenoRing backup directory
($Genoring::SYSBACKUPS_DIR) and the generated Docker Compose file (it may
contain environment values). Permissions are only changed when they are not
restricted. A warning is issued for paths that could not be restricted.

B<ArgsCount>: 0

B<Return>: (bool)

1 if all the paths are restricted (or can not be managed), 0 otherwise.

=cut

sub SecureInstanceFiles {
  my @unrestricted;

  if (-d 'env') {
    push(@unrestricted, 'env')
      if !RestrictPermissions('env', $Genoring::PRIVATE_DIR_MODE);
    if (opendir(my $env_dh, 'env')) {
      foreach my $env_file (sort grep { -f "env/$_" } readdir($env_dh)) {
        push(@unrestricted, "env/$env_file")
          if !RestrictPermissions("env/$env_file", $Genoring::PRIVATE_FILE_MODE);
      }
      closedir($env_dh);
    }
  }
  push(@unrestricted, $Genoring::SYSBACKUPS_DIR)
    if !RestrictPermissions($Genoring::SYSBACKUPS_DIR, $Genoring::PRIVATE_DIR_MODE);
  push(@unrestricted, $Genoring::REPORTS_DIR)
    if !RestrictPermissions($Genoring::REPORTS_DIR, $Genoring::PRIVATE_DIR_MODE);
  push(@unrestricted, $Genoring::DOCKER_COMPOSE_FILE)
    if !RestrictPermissions($Genoring::DOCKER_COMPOSE_FILE, $Genoring::PRIVATE_FILE_MODE);

  if (@unrestricted) {
    warn "WARNING: The access to the following GenoRing files, that may contain sensitive data, could not be restricted to their owner (the file system may not support Unix permissions). Make sure they are protected by other means:\n  "
      . join("\n  ", @unrestricted)
      . "\n";
    return 0;
  }
  return 1;
}


=pod

=head2 GetVolumeMapping

B<Description>: Returns the current volume mapping.

B<ArgsCount>: 0

B<Return>: (hash ref)

The volume mapping where keys are Docker volume names and values are the
corresponding local path in the GenoRing volume directory.

=cut

sub GetVolumeMapping {
  my $config = GetConfig();
  if (exists($config->{'volume_mapping'})
      && ('HASH' eq ref($config->{'volume_mapping'}))
  ) {
    return $config->{'volume_mapping'};
  }
  return {};
}


=pod

=head2 GetPathVolume

B<Description>: Returns the volume and sub-path corresponding to the given path.

B<ArgsCount>: 1

=over 4

=item $path: (string) (R)

The absolute path.

=back

B<Return>: (list)

The volume name (string) followed by the subdirectory or an empty string if
there is no subdirectory. An empty list if no volume was found.

=cut

sub GetPathVolume {
  my ($path) = @_;
  # Replace expanded volume dir by its variable name.
  my $absolute_volume_dir = abs_path($Genoring::VOLUMES_DIR) || $Genoring::VOLUMES_DIR;
  $path =~ s~^(?:\Q$Genoring::VOLUMES_DIR\E|\Q$absolute_volume_dir\E)~\${GENORING_VOLUMES_DIR}~;
  my @volumesub = ();

  my $volume_mapping = GetVolumeMapping();
  if (%$volume_mapping) {
    my $match = '';
    foreach my $volume (keys(%$volume_mapping)) {
      my $volume_path = $volume_mapping->{$volume};
      if ($path =~ m~^\Q$volume_path\E(|/.*)$~) {
        # Got a match, keep the longuest.
        if (!@volumesub
          || (length($volumesub[1]) > length($1))
        ) {
          @volumesub = (GetVolumeName($volume), $1);
        }
      }
    }
  }
  return @volumesub;
}


=pod

=head2 HandleShellExecutionError

B<Description>: Displays an error message if the last shell command failed. It
will adapt the message according to the error type. If no error occurred,
nothing is displayed. This function should be called after each shell command.

B<ArgsCount>: 0

B<Return>: (boolean)

1 if the last shell command succeeded, 0 otherwise.

B<Example>:

    HandleShellExecutionError() or exit(1);

=cut

sub HandleShellExecutionError
{
  if ($?) {
    my $error_message = "ERROR\n";
    if ($? == -1) {
      $error_message = "ERROR $?:\n$!\n";
    }
    elsif ($? & 127) {
      $error_message = sprintf(
        "ERROR: Child died with signal %d, %s coredump\n",
        ($? & 127), ($? & 128) ? 'with' : 'without'
      );
    }
    else {
      $error_message = sprintf("ERROR %d\n", $? >> 8);
    }
    warn($error_message);
    return 0;
  }
  return 1;
}


=pod

=head2 CreateVolumeDirectory

B<Description>: Recursive function to create directories in Genoring "volumes".

B<ArgsCount>: 1

=over 4

=item $subpath: (string) (R)

The sub-path in the GenoRing "volumes" directory with or without a trailing
slash.

=back

B<Return>: (nothing)

B<Example>:

    my $subpath = 'proxy/nginx';
    CreateVolumeDirectory($subpath);

=cut

sub CreateVolumeDirectory {
  my ($subpath) = @_;
  return if (!$subpath);

  # Trim leading and trailing slashes.
  $subpath =~ s~[\\/:]+$~~g;
  make_path("$ENV{'GENORING_VOLUMES_DIR'}/$subpath");

  # Code left in case we want ot make extra checks.
  # my @subpaths = split(m~[\\/:]+~, $subpath);
  # my $current_path = $ENV{'GENORING_VOLUMES_DIR'};
  # while (@subpaths) {
  #   $subpath = shift(@subpaths);
  #   $subpath =~ s~^\s+|\s+$~~;
  #   if ($subpath && ($subpath !~ m/^\.+$/)) {
  #     if (!-e "$current_path/$subpath") {
  #       if (!mkdir "$current_path/$subpath") {
  #         warn "WARNING: Failed to create directory '$current_path/$subpath'!\n$!\n";
  #         return;
  #       }
  #       $current_path = "$current_path/$subpath";
  #     }
  #   }
  # }
}


=pod

=head2 CopyDirectory

B<Description>: Recursive function to copy directories. The target directory may
not exist and will be created, however the target parent directory structure
must exist.
A warning will be issued for each files or sub-directories that could not be
copied.

B<ArgsCount>: 2

=over 4

=item $source_dir: (string) (R)

The source directory path.

=item $target_dir: (string) (R)

The target directory path.

=back

B<Return>: (bool)

1 if all was copied without errors.

B<Example>:

    CopyDirectory($source_dir, $target_dir);

=cut

sub CopyDirectory {
  my ($source_dir, $target_dir) = @_;
  my $success = 1;
  if (opendir(my $dh, $source_dir)) {
    if (!-e $target_dir) {
      if (!mkdir $target_dir) {
        warn "WARNING: Failed to create target directory '$target_dir'!\n$!\n";
        $success = 0;
      }
    }
    elsif (!-d $target_dir) {
      warn "WARNING: Target '$target_dir' is not a directory!\n$!\n";
      $success = 0;
    }
    foreach my $item (readdir($dh)) {
      # Skip "." and "..".
      next if $item eq '.' || $item eq '..';
      my $source_file = File::Spec->catfile($source_dir, $item);
      my $target_file = File::Spec->catfile($target_dir, $item);
      if (-d $source_file) {
        # Sub-directory.
        if (!-e $target_file) {
          if (!mkdir $target_file) {
            warn "WARNING: Failed to create directory '$target_dir/$item'!\n$!\n";
            $success = 0;
          }
        }
        if (!CopyDirectory($source_file, $target_file)) {
          $success = 0;
        }
      }
      else {
        # File.
        if (!copy($source_file, $target_file)) {
          warn "WARNING: Failed to copy '$source_dir/$item'.\n$!\n";
          $success = 0;
        }
      }
    }
    closedir($dh);
  }
  else {
    warn "WARNING: Failed to access '$source_dir' directory!\n$!";
    $success = 0;
  }
  return $success;
}


=pod

=head2 CopyFiles

B<Description>: Copy files between directories.

B<ArgsCount>: 1-5

=over 4

=item $files: (string | hash ref) (R)

Sub-path to the file to copy from a path without leading slash.
If $files is a hash ref, then each hash key is a sub-path to a file to copy
from the GenoRing "volumes" and each corresponding key is a sub-path to the
corresponding file to add to the GenoRing "volumes". In that case,
$single_target parameter should not be set.

=item $single_target: (string) (U)

Sub-path to the file to add to a path without leading slash.
This parameter is only used for single file copy.

=item $source_base: (string) (U)

Base source path without leading or trailing slashes.

=item $target_base: (string) (U)

Base target path without leading or trailing slashes.

=item $replace_existing: (bool) (O)

If TRUE, replace existing target file(s). Default: FALSE.

=back

B<Return>: (nothing)

B<Example>:

    $source = $Genoring::MODULES_DIR . '/brapimapper/res/nginx/brapimapper.conf';
    $target = $Genoring::VOLUMES_DIR . '/proxy/nginx/includes/brapimapper.conf';
    CopyFiles($source, $target);

=cut

sub CopyFiles
{
  my ($files, $single_target, $source_base, $target_base, $replace_existing) = @_;
  return if (!$files);
  $source_base ||= '';
  $target_base ||= '';
  $source_base =~ s~[\s\\/:]+$~~g;
  $target_base =~ s~[\s\\/:]+$~~g;
  if ($source_base) {
    $source_base = $source_base . '/';
  }
  if ($target_base) {
    $target_base = $target_base . '/';
  }
  if (!ref($files)) {
    # Single file.
    $files =~ s~^\s+|\s+$~~g;
    $single_target ||= '';
    $single_target =~ s~^\s+|\s+$~~g;
    if (!$single_target) {
      warn "WARNING: Invalid parameters for Genoring::CopyFiles()! Missing target.\n";
      return;
    }
    if (($files =~ m~\.\.~) || ($single_target =~ m~\.\.~)) {
      warn "WARNING: Invalid parameters for Genoring::CopyFiles()! Relative paths are not allowed ($files => $single_target).\n";
      return;
    }
    my $target_path = $target_base . $single_target;
    if (!-r $source_base . $files) {
      warn "WARNING: Genoring::CopyFiles(): Missing source file '$source_base$files'.\n";
    }
    elsif ((!-e $target_path) || $replace_existing) {
      _CopyFileToVolume($source_base . $files, $target_path, 'CopyFiles()');
    }
  }
  elsif ('HASH' eq ref($files)) {
    # Multiple files.
    if ($single_target) {
      warn "WARNING: Invalid parameters for Genoring::CopyFiles()! Multiple targets are specified as hash values. The target parameter should not be set.\n";
      return;
    }
    keys %$files; # Reset the internal iterator.
    while (my ($source, $target) = each(%$files)) {
      $source =~ s~^\s+|\s+$~~g;
      $target =~ s~^\s+|\s+$~~g;
      if (($source =~ m~\.\.~) || ($target =~ m~\.\.~)) {
        warn "WARNING: Invalid parameters for Genoring::CopyFiles(%)! Relative paths are not allowed ($source => $target).\n";
        next;
      }
      if (!-r $source_base . $source) {
        warn "WARNING: Genoring::CopyFiles(%): Missing source file '$source_base$source'.\n";
        next;
      }
      elsif ((!-e $target_base . $target) || $replace_existing) {
        _CopyFileToVolume($source_base . $source, $target_base . $target, 'CopyFiles(%)');
      }
    }
  }
  else {
    warn "WARNING: Invalid parameters (" . ref($files) . ") for Genoring::CopyFiles()!\n";
    return;
  }
}



=pod

=head2 _CopyFileToVolume

B<Description>: Copies a file to the given target path. If GenoRing volumes
are not exposed and the target path is in the GenoRing "volumes" directory, the
file is copied into the corresponding Docker volume. If no corresponding volume
is found, the file is copied to the host target path if its directory exists,
with a warning as the file will not be available in the expected volume.

B<ArgsCount>: 3

=over 4

=item $source_path: (string) (R)

Path of the file to copy.

=item $target_path: (string) (R)

Target path of the file.

=item $caller: (string) (R)

Name of the calling function used in warning messages.

=back

B<Return>: (nothing)

=cut

sub _CopyFileToVolume {
  my ($source_path, $target_path, $caller) = @_;
  my $config = GetConfig();
  if ($config->{'no_exposed_volumes'}
     && ($target_path =~ m/^\Q$Genoring::VOLUMES_DIR\E/)
  ) {
    # Identify corresponding volume and get absolute path.
    my ($volume, $subdirectory) = GetPathVolume($target_path);
    my $abs_source = abs_path($source_path);
    if ($volume && $abs_source) {
      # Use docker alpine to copy files.
      Run(
        "$Genoring::DOCKER_COMMAND run --rm -v $volume:/volume -v $abs_source:/source alpine sh -c \"cp -rfT /source /volume$subdirectory\"",
        "Failed to copy file '$abs_source' into Docker volume '$volume:$subdirectory'.",
        0,
        0
      );
    }
    elsif (-d dirname($target_path)) {
      # No corresponding volume: copy to host.
      if (copy($source_path, $target_path)) {
        warn "WARNING: Genoring::$caller: Could not copy file '$source_path' to non-exposed volume ("
          . ($volume ? "'$volume:$subdirectory'" : 'volume not found')
          . "). It has been copied to the corresponding host directory instead ('$target_path'), which may lead to unexpected behaviors as the file may not be available where it is expected.\n";
      }
      else {
        warn "WARNING: Genoring::$caller: Failed to copy file '$source_path' to '$target_path'.\n$!\n";
      }
    }
    else {
      warn "WARNING: Genoring::$caller: Cannot copy file '$source_path' to non-exposed volume ("
        . ($volume ? "'$volume:$subdirectory'" : 'volume not found')
        . ") nor to host directory (missing '" . dirname($target_path) . "').\n";
    }
  }
  elsif (!copy($source_path, $target_path)) {
    warn "WARNING: Genoring::$caller: Failed to copy file '$source_path' to '$target_path'.\n$!\n";
  }
}

=pod

=head2 CopyVolumeFiles

B<Description>: Copy a file from the GenoRing "modules" directory to the
"volumes" directory.

B<ArgsCount>: 1-3

=over 4

=item $files: (string | hash ref) (R)

Sub-path to the file to copy from the GenoRing "volumes" without leading slash.
If $files is a hash ref, then each hash key is a sub-path to a file to copy
from the GenoRing "volumes" and each corresponding key is a sub-path to the
corresponding file to add to the GenoRing "volumes". In that case,
$single_target parameter should not be set.

=item $single_target: (string) (U)

Sub-path to the file to add to the GenoRing "volumes" without leading slash.
This parameter is only used for single file copy.

=item $replace_existing: (bool) (O)

If TRUE, replace existing target file(s). Default: FALSE.

=back

B<Return>: (nothing)

B<Example>:

    $source = 'proxy/nginx/includes/brapimapper.conf';
    $target = 'proxy/nginx/includes/other_service.conf';
    CopyVolumeFiles($source, $target);

=cut

sub CopyVolumeFiles
{
  my ($files, $single_target, $replace_existing) = @_;
  CopyFiles($files, $single_target, $Genoring::VOLUMES_DIR, $Genoring::VOLUMES_DIR, $replace_existing);
}


=pod

=head2 CopyModuleFiles

B<Description>: Copy one or more files from the GenoRing "modules" directory to
the "volumes" directory.

B<ArgsCount>: 1-3

=over 4

=item $files: (string | hash ref) (R)

Sub-path to the file to copy from the GenoRing "modules" without leading slash.
If $files is a hash ref, then each hash key is a sub-path to a file to copy
from the GenoRing "modules" and each corresponding key is a sub-path to the
corresponding file to add to the GenoRing "volumes". In that case,
$single_target parameter should not be set.

=item $single_target: (string) (U)

Sub-path to the file to add to the GenoRing "volumes" without leading slash.
This parameter is only used for single file copy.

=item $replace_existing: (bool) (O)

If TRUE, replace existing target file(s). Default: FALSE.

=back

B<Return>: (nothing)

B<Example>:

    $source = 'brapimapper/res/nginx/brapimapper.conf';
    $target = 'proxy/nginx/includes/brapimapper.conf';
    CopyModuleFiles($source, $target);

=cut

sub CopyModuleFiles
{
  my ($files, $single_target, $replace_existing) = @_;
  CopyFiles($files, $single_target, $Genoring::MODULES_DIR, $Genoring::VOLUMES_DIR, $replace_existing);
}


=pod

=head2 RemoveVolumeDirectories

B<Description>: Remove directory (recursively) from the GenoRing "volumes"
directory.

B<ArgsCount>: 1

=over 4

=item $subpaths: (string|array ref) (R)

Sub-path to the directories to remove in the GenoRing "volumes" without leading
slash. A list of directory should be passed as an array ref while a single
directory can be passed as a string.

=back

B<Return>: (boolean)

1 (true) if an error occurred, 0 (false) otherwise.

B<Example>:

    $subpath = 'jbrowse';
    RemoveVolumeDirectories($subpath);

=cut

sub RemoveVolumeDirectories
{
  my ($subpaths) = @_;
  return 0 if (!$subpaths);
  my $config = GetConfig();
  my $error = 0;
  if ('ARRAY' ne ref($subpaths)) {
    $subpaths = [$subpaths];
  }
  foreach my $subpath (@$subpaths) {
    # Try to remove local directory if it exists.
    if (-d $ENV{'GENORING_VOLUMES_DIR'} . "/$subpath") {
      remove_tree($ENV{'GENORING_VOLUMES_DIR'} . "/$subpath", {'error' => \my $remove_errors});
      if ($remove_errors && @$remove_errors) {
        warn "WARNING: Genoring::RemoveVolumeDirectories(): Failed to remove directory '$subpath'.\n";
        $error = 1;
      }
    }
    # Try to remove file on no exposed volumes.
    if ($config->{'no_exposed_volumes'}) {
      my ($volume, $subdirectory) = GetPathVolume("\${GENORING_VOLUMES_DIR}/$subpath");
      if ($volume) {
        # Use docker alpine to remove directory.
        Run(
          "$Genoring::DOCKER_COMMAND run --rm -v $volume:/volume alpine sh -c \"rm -rf /volume$subdirectory\"",
          "Failed to remove directory '$subpath' from Docker volume '$volume'.",
          0,
          0
        );
        $error = 1 if $?;
      }
      else {
        warn "WARNING: Genoring::RemoveVolumeDirectories(): Cannot remove directory '$subpath' from non-exposed volume (" . ($volume ? "'$volume:$subdirectory'" : 'volume not found') . ").\n";
        $error = 1;
      }
    }
  }
  return $error;
}


=pod

=head2 RemoveVolumeFiles

B<Description>: Remove files from the GenoRing "volumes" directory.

B<ArgsCount>: 1

=over 4

=item $file_subpaths: (string|array ref) (R)

Sub-path to the files to remove in the GenoRing "volumes" without leading slash.
A list of files should be passed as an array ref while a single file can be
passed as a string.

=back

B<Return>: (nothing)

B<Example>:

    $file_subpath = 'proxy/nginx/includes/brapimapper.conf';
    RemoveVolumeFiles($file_subpath);

=cut

sub RemoveVolumeFiles
{
  my ($file_subpaths) = @_;
  return if (!$file_subpaths);
  my $config = GetConfig();
  if ('ARRAY' ne ref($file_subpaths)) {
    $file_subpaths = [$file_subpaths];
  }

  foreach my $file_subpath (@$file_subpaths) {
    # Try to remove local file if it exists.
    if (-e $ENV{'GENORING_VOLUMES_DIR'} . "/$file_subpath") {
      unlink $ENV{'GENORING_VOLUMES_DIR'} . "/$file_subpath";
    }
    # Try to remove file on no exposed volumes.
    if ($config->{'no_exposed_volumes'}) {
      my ($volume, $subdirectory) = GetPathVolume("\${GENORING_VOLUMES_DIR}/$file_subpath");
      if ($volume) {
        # Use docker alpine to remove file.
        Run(
          "$Genoring::DOCKER_COMMAND run --rm -v $volume:/volume alpine sh -c \"rm -f /volume$subdirectory\"",
          "Failed to remove file '$file_subpath' from Docker volume '$volume'.",
          0,
          0
        );
      }
      else {
        warn "WARNING: Genoring::RemoveVolumeFiles(): Cannot remove file '$file_subpath' from non-exposed volume (" . ($volume ? "'$volume:$subdirectory'" : 'volume not found') . ").\n";
      }
    }
  }
}


=pod

=head2 ExportVolume

B<Description>: Exports a Docker named volume to a tar.gz file.

B<ArgsCount>: 1-2

=over 4

=item $volume: (string) (R)

  The name of the Docker volume to export.

=item $backup_name: (string) (O)

  The name of the tar.gz file to create in the GenoRing volumes directory.
  Default: "<volume>_<YYYYmmddTHHMM>.tar.gz".

=back

B<Return>: (nothing)

=cut

sub ExportVolume
{
  my ($volume, $backup_name) = @_;
  my $available_volumes = GetVolumes();
  if ($volume && exists($available_volumes->{$volume})) {
    $backup_name ||= localtime->strftime($volume . '_%Y%m%dT%H%M.tar.gz');
    print "Exporting volume '$volume' to '$ENV{'GENORING_VOLUMES_DIR'}/$backup_name'. Please wait, it may take some time...\n";
    my $real_volume = GetVolumeName($volume);
    # Note: we double-quote docker container sh command for DOS compatibility.
    Run(
      # "$Genoring::DOCKER_COMMAND run --rm -v $volume:/volume -v $ENV{'GENORING_VOLUMES_DIR'}:/backup alpine sh -c \"tar -czvf /backup/$backup_name -C /volume/ . && chown \\$(stat -c '%u:%g' /backup) /backup/$backup_name\"",
      "$Genoring::DOCKER_COMMAND run --rm -v $real_volume:/volume -v $ENV{'GENORING_VOLUMES_DIR'}:/backup alpine sh -c \"tar -czvf /backup/$backup_name -C /volume/ .\"",
      "Failed to export Docker volume '$volume'.",
      1,
      0
    );
    # @todo For Linux systems, adjust file permissions.
    print "Volume '$volume' exported to '$ENV{'GENORING_VOLUMES_DIR'}/$backup_name'.\n";
  }
  else {
    die "ERROR: ExportVolume: Unknown volume '$volume'!\n";
  }
}


=pod

=head2 ImportIntoVolume

B<Description>: Import a tar.gz file or a directory to a Docker named volume.

B<ArgsCount>: 2

=over 4

=item $volume: (string) (R)

  The name of the Docker volume.

=item $source: (string) (R)

  The name of the tar.gz file or the directory to import in the volume.

=back

B<Return>: (nothing)

=cut

sub ImportIntoVolume
{
  my ($volume, $source) = @_;
  if (!$source) {
    die "ERROR: ImportIntoVolume: Missing source!\n";
  }
  elsif (!-r $source) {
    die "ERROR: ImportIntoVolume: Source '$source' is not readable!\n";
  }
  elsif (!(-f $source || -d $source)) {
    die "ERROR: ImportIntoVolume: Invalid source '$source' (not a file or a directory)!\n";
  }

  my $available_volumes = GetVolumes();
  if ($volume && exists($available_volumes->{$volume})) {
    print "Importing '$source' into volume '$volume'. Please wait, it may take some time...\n";
    my $real_volume = GetVolumeName($volume);
    # Docker requires absolute path for file system mounting.
    if (my $abs_source = abs_path($source)) {
      # Note: we double-quote docker container sh command for DOS compatibility.
      if (-d $source) {
        # Directory.
        Run(
          "$Genoring::DOCKER_COMMAND run --rm -v $real_volume:/volume -v $abs_source:/import alpine sh -c \"cp -rfT /import/ /volume/\"",
          "Failed to import directory '$source' into Docker volume '$volume'.",
          1,
          0
        );
      }
      else {
        # Archive file.
        Run(
          "$Genoring::DOCKER_COMMAND run --rm -v $real_volume:/volume -v $abs_source:/import/backup.tar.gz alpine sh -c \"tar -xzvf /import/backup.tar.gz -C /volume/\"",
          "Failed to import archive '$source' into Docker volume '$volume'.",
          1,
          0
        );
      }
    }
    else {
      die "ERROR: ImportIntoVolume: Unable to determine '$source' absolute path!\n";
    }
    print "Imported successfully.\n";
  }
  else {
    die "ERROR: ImportIntoVolume: Unknown volume '$volume'!\n";
  }
}


=pod

=head2 CheckFreeSpace

B<Description>: Check if there is currently enough disk space to run GenoRing.
If there is less than 100M or 2% free space, it will ask to continue or stop.

B<ArgsCount>: 0

B<Return>: (nothing)

=cut

sub CheckFreeSpace
{
  my $df_output = '';
  my $os = GetOs();
  if ('Unix' eq $os) {
    $df_output = Run("df --output=avail,pcent -BM . 2>/dev/null");
  }
  elsif ('Mac' eq $os) {
    # Try Mac fallback.
    $df_output = Run("df -m 2>/dev/null | awk 'NR==1; NR>1 {print \$4, \$5}'");
  }
  elsif ('Win32' eq $os) {
    my $drive = `cd`;
    chomp $drive;
    $drive =~ s/\\.*//;
    my $out = `wmic logicaldisk where "Name='$drive'" get FreeSpace,Size /value 2>NUL`;
    my ($free) = $out =~ /FreeSpace=(\d+)/;
    my ($size) = $out =~ /Size=(\d+)/;
    if (defined $free && defined $size && $size > 0) {
      my $free_mb = int($free / (1024 * 1024));
      my $used_pct = int(100 - ($free * 100 / $size));
      $df_output = sprintf("%dM %3d%%", $free_mb, $used_pct);
    }
  }
  if (($? == 0)
      && ($df_output =~ m/(\d+)(?:Mb?)?\s+(\d+)%/)
  ) {
    my ($available, $percent_used) = ($1, $2);
    # Less than 100M or more than 99% used.
    if ((($available < 100) || ($percent_used >= 99))
      && (!Confirm('The disk space is very low (~' . $available . 'Mb)! GenoRing may not work properly. Do you want to continue anyway?'))
    ) {
      die "Execution aborted!\n";
    }
  }
  else {
    warn "Warning: Unable to check free disk space.\n";
  }
}




=pod

=head1 AUTHORS

Valentin GUIGNON (The Alliance Bioversity - CIAT), v.guignon@cgiar.org

=head1 VERSION

Version 1.0

Date 27/10/2025

=head1 SEE ALSO

GenoRing documentation.

=cut

return 1; # package return
