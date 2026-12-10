#!/usr/bin/env perl

=pod

=head1 NAME

genoring.pl - Manages GenoRing platform.

=head1 USAGE

=head2 Syntax

  perl genoring.pl help [COMMAND | FLAG] | man
  | start | stop | online | offline | backend | logs [-f] | status
  | modules | services | volumes | alternatives <MODULE>
  | moduledetails <MODULE>
  | setup [-default | -minimal] [-reset]
  | reset [-f] [-delete-containers] [-preserve-env]
  | enable <MODULE>... | disable <MODULE> | uninstall <MODULE> [-preserve-env]
  | enablealt <MODULE> <SERVICE> | disablealt <MODULE> <SERVICE>
  | toexternal <SERVICE> <IP|host> | togenoring <SERVICE> [ALTERNATIVE]
  | attach <DIRECTORY> | detach <PROJECT> | instances
  | update [MODULE...] [-f] | upgrade [MODULE]
  | backup [BKNAME] | restore [BKNAME] | clearcache | build <MODULE> <SERVICE> [-no-cache]
  | shell [SERVICE] [-cmd=<COMMAND>] [-local]
  | exportvolume <VOLUME> [ARCHIVE.tar.gz]
  | importvolume <VOLUME> <ARCHIVE.tar.gz | DIRECTORY>
  | version [MODULE] [-all | -latest]
  | diag | localhooks <HOOK> [MODULE] | containerhooks <HOOK> [MODULE]
  [-debug] [-no-exposed-volumes | -exposed-volumes] [-no-backup]
  [-port=<HTTP_PORT>] [-arm[=ARCH] | -platform=<ARCH>] [-health-timeout[=DELAYSEC]]
  [-network=<NETWORK_NAME>[:[SERVICE_LIST]]]...
  [-no-exposed-ports | -exposed-ports] [-path=<BASE_PATH>] [-managed]
  [-yes|-no] [-verbose] [-quiet-build] [-skip-checks]

=head2 Example

  ./genoring.pl start
  ./genoring.pl stop

Multi-instances:
  - Linux/Mac:

    COMPOSE_PROJECT_NAME=instance_name ./genoring.pl start -port 8888

  - Windows:

    set COMPOSE_PROJECT_NAME=instance_name
    perl genoring.pl start -port 8888

Use "man" for more details.

=head1 REQUIRES

Perl5

=head1 DESCRIPTION

Manages GenoRing platform. This script can be used to start, update, stop,
reinstall GenoRing, get informations on current GenoRing instance and build
GenoRing module containers.

=cut

require 5.010;
use strict;
use warnings;
use utf8;

use Cwd qw();
use File::Basename;
use File::Spec;
use FindBin;
use Pod::Usage;
use Time::Piece;
# Local libraries.
$ENV{'GENORING_RUNNING'} = 1;
use lib "$FindBin::Bin/perllib";
use Genoring;

++$|; #no buffering




# Script options
#################

=pod

=head1 OPTIONS

=head2 COMMANDS


=head3 help

=head4 Syntax

  perl genoring.pl help [COMMAND | FLAG]

=head4 Description

Display help and exits. If a command or a flag (with its leading dash) is
given, only displays the help of that command or flag.


=head3 man

=head4 Syntax

  perl genoring.pl man

=head4 Description

Prints the manual page and exits.


=head3 start

=head4 Syntax

  perl genoring.pl start

=head4 Description

Starts GenoRing. For the first start, GenoRing is installed and initialized.
The "-network" flag can be used to manage the Docker networks of the instance
and the "-no-exposed-ports" and "-exposed-ports" flags to manage port
exposition.


=head3 stop

=head4 Syntax

  perl genoring.pl stop

=head4 Description

Stops GenoRing.


=head3 online

=head4 Syntax

  perl genoring.pl online

=head4 Description

Alias for "start". Starts GenoRing in "online" mode in opposit to "offline" or
"backend" modes. "Online" mode is the regular mode in which GenoRing should be
runned.


=head3 offline

=head4 Syntax

  perl genoring.pl offline

=head4 Description

Starts GenoRing in "offline" mode, meaning that the web site displays a
maintenance message and returns a 503 HTTP status code (Service Unavailable).
The administration interface is *not* accessible and *no* web services are
available. It is suitable when you want to temporarily disable the site for any
reasons (technical maintainence, security issues).


=head3 backend

=head4 Syntax

  perl genoring.pl backend

=head4 Description

Starts GenoRing in "backend" mode, meaning that the site *is accessible* but
displays a maintenance page and *no services* are available. The admin users can
still login and access the administration interface. It is suitable when admins
need to access the user interface to perform management tasks while regular
users should not access the site to avoid issues.


=head3 logs

=head4 Syntax

  perl genoring.pl logs [-f]

=head4 Description

Display container logs. If the "-f" flag is used, logs are displayed in "follow"
mode (updated live until the GenoRing script is stopped).


=head3 status

=head4 Syntax

  perl genoring.pl status

=head4 Description

Display current GenoRing status (ie. "running", "not running", "offline mode",
...).


=head3 modules

=head4 Syntax

  perl genoring.pl modules [0|1]

=head4 Description

Displays all available modules by default. If 0 is used, only disabled modules
are listed and if 1 is used, only enabled modules are listed.


=head3 services

=head4 Syntax

  perl genoring.pl services

=head4 Description

Displays the list of GenoRing services with their corresponding (enabled)
modules.


=head3 volumes

=head4 Syntax

  perl genoring.pl volumes

=head4 Description

Displays the list of GenoRing volumes with their corresponding (enabled)
modules.


=head3 alternatives

=head4 Syntax

  perl genoring.pl alternatives <MODULE>

=head4 Description

Displays the list of service alternatives for a given module.


=head3 moduledetails

=head4 Syntax

  perl genoring.pl moduledetails <MODULE>

=head4 Description

Displays information on the given module.


=head3 setup

=head4 Syntax

  perl genoring.pl setup [-default | -minimal] [-reset]

=head4 Description

Setups GenoRing environment and regenerates Docker Compose file.
If '-default' flag is used, all current or default settings are used (nb. the
"-yes" flag does not validate defaults.). If '-minimal' flag is used, only
non-optional environment values will be asked. If '-reset' flag is used, current
environment files are removed and need to be fully regenerated.
The "-network" flag can be used to manage the Docker networks of the instance
and the "-no-exposed-ports" and "-exposed-ports" flags to manage port
exposition.


=head3 reset

=head4 Syntax

  perl genoring.pl reset [-f] [-delete-containers] [-preserve-env]

=head4 Description

Reinitializes GenoRing system and removes everything (except GenoRing backups
stored in "sysbackups/") to restart GenoRing from scratch. If the '-f' flag is used, no confirmation is asked. If
the '-delete-containers' flag is used, build containers are also removed.
If '-preserve-env' is used, current environment files are kept.


=head3 enable

=head4 Syntax

  perl genoring.pl enable <MODULE>...

=head4 Description

Installs and enables the given GenoRing module and any required modules that
are available. Confirmation is requested before additional modules are enabled.


=head3 disable

=head4 Syntax

  perl genoring.pl disable <MODULE>

=head4 Description

Disables the given GenoRing module.


=head3 uninstall

=head4 Syntax

  perl genoring.pl uninstall <MODULE> [-preserve-env]

=head4 Description

Uninstalls the given GenoRing module. If -preserve-env flag is used, settings
are not removed.


=head3 enablealt

=head4 Syntax

  perl genoring.pl enablealt <MODULE> <SERVICE>

=head4 Description

Enables the given GenoRing module service alternative.


=head3 disablealt

=head4 Syntax

  perl genoring.pl disablealt <MODULE> <SERVICE>

=head4 Description

Disables the given GenoRing module service alternative and put back the default
service.


=head3 toexternal

=head4 Syntax

  perl genoring.pl toexternal <SERVICE> <IP | host | host-gateway>

=head4 Description

Turns a Docker service SERVICE into a local service provided by the given IP.
The keywords "host", "host-gateway" or "localhost" can be used instead of an
IP to use a service running on the Docker host itself: Docker will then resolve
the service name to the host IP (on its "docker0" bridge) in the other
containers. Loopback IPs (127.x.x.x, ::1) are treated the same way since they
would otherwise designate each container itself.
Note: the host service must listen on that interface (and not only on
127.0.0.1).


=head3 togenoring

=head4 Syntax

  perl genoring.pl togenoring <SERVICE> [ALTERNATIVE]

=head4 Description

Puts back the given Docker service that was replaced by a local service. If
ALTERNATIVE is specified, the given service alternative will be used.


=head3 attach

=head4 Syntax

  perl genoring.pl attach <DIRECTORY>

=head4 Description

Serves another GenoRing instance (managed instance) through the proxy of current
(master) instance. DIRECTORY is the managed instance directory. It must be an
initialized GenoRing instance directory (with a "volumes" sub-directory, a
"config.yml" file and an "env" directory): the managed instance must have been
started at least once. The managed instance project name (COMPOSE_PROJECT_NAME,
used by "detach"), host name (GENORING_HOST) and base path (GENORING_BASE_PATH,
see "-path" flag) are read from that directory:

=over 4

=item * without base path, the managed instance is served with its own virtual
host: its host name must differ from current instance one (ie.
"https://itc.example.org/");

=item * with a base path, the managed instance is served under that path of
current instance virtual host: its host name must be current instance one (ie.
"https://example.org/itc/"). SECURITY WARNING: the managed instance then shares
the web origin of current site (same cookies domain, no browser isolation): an
administrator, a module or a security issue of the managed instance may affect
current site and its users. Using such a configuration means this risk is
accepted. Other GenoRing modules (ie. Gigwa, JBrowse) are not adapted to base
paths yet.

=back

The directory also allows current instance to start, stop or get the status of
its managed instances (see "-managed" flag). The managed instance should be
started with the "-no-exposed-ports" flag and both instances must share a
Docker network (see "-network" flag). If the "ssl" module is enabled on current
instance, HTTPS is also configured for managed instances with their own virtual
host (a self-signed certificate is generated for their host if missing), while
managed instances served under a base path use current site HTTPS settings.
Running the command again updates the managed instance configuration (ie. after
changing its host name or base path).

Ex.:
  # Managed instance with its own host (GENORING_HOST=itc.example.org):
  cd /srv/genoring/instances/itc
  COMPOSE_PROJECT_NAME=itc perl /opt/genoring/genoring.pl start -network genoring-hub -no-exposed-ports
  # Managed instance under a base path (GENORING_HOST=example.org):
  cd /srv/genoring/instances/abc
  COMPOSE_PROJECT_NAME=abc perl /opt/genoring/genoring.pl start -network genoring-hub -no-exposed-ports -path=/abc
  # On the master instance (GENORING_HOST=example.org):
  perl genoring.pl start -network genoring-hub
  perl genoring.pl attach /srv/genoring/instances/itc
  perl genoring.pl attach /srv/genoring/instances/abc


=head3 detach

=head4 Syntax

  perl genoring.pl detach <PROJECT>

=head4 Description

Stops serving the given managed instance through the proxy of current instance.


=head3 instances

=head4 Syntax

  perl genoring.pl instances

=head4 Description

Lists the instances managed by current instance with their URL, state and
directory.


=head3 backup

=head4 Syntax

  perl genoring.pl backup [BACKUP_NAME [MODULE[,MODULE...]]]

=head4 Description

Performs a general backup of the GenoRing system into a backup directory
(sysbackups/[BACKUP_NAME]/), or backs up the Docker volumes and environment
files of one or more modules into the same archive.
Note: the "sysbackups" directory is not accessible from containers, contrary to
the "volumes/backups" directory which is only used by containers for their own
internal backups (ie. CMS or database backups).


=head3 restore

=head4 Syntax

  perl genoring.pl restore [BACKUP_NAME [MODULE[,MODULE...]]]

=head4 Description

Restores a general GenoRing backup from the backup directory
(sysbackups/[BACKUP_NAME]/), or restores the Docker volumes and environment
files of one or more modules from that archive.


=head3 clearcache

=head4 Syntax

  perl genoring.pl clearcache

=head4 Description

Clears caches managed by enabled modules by running their local and container
clearcache hooks. Container hooks are run only in running services.


=head3 update

=head4 Syntax

  perl genoring.pl update [MODULE...] [-f]

=head4 Description

Updates GenoRing or the given GenoRing modules. "Update" will update the
software and the data managed by GenoRing or the given modules. "update" deals
with what is managed by the GenoRing module itself while "upgrade" deals with
the version of the GenoRing module: for instance, "updating" GenoRing core will
update Drupal core and extensions while upgrading will change the version of
GenoRing used which may bring new features or a different behavior of the
GenoRing platform. The GenoRing framework itself is not updated.

The update process is designed to be run unattended (ie. by a cron job):

=over 4

=item * modules are first asked if updates are available ("update-check"
hooks): if nothing needs to be updated, GenoRing is not stopped;

=item * GenoRing is backed up, updated in backend mode and its services are
verified in their previous running mode;

=item * on failure, GenoRing is restored from the backup. If the restoration
fails, the backup is kept and further updates are blocked until the file
"reports/update-blocked.txt" is removed by an admin;

=item * a report is saved in the "reports" directory and the admin can be
notified (see the "notifications" section of the instance "config.yml" file and
README.md).

=back

The "-f" flag forces updates even if no update was reported as available and
ignores the update blocker file.

Exit codes: 0 when the update succeeded (even partially) or when there was
nothing to update, 1 when the update failed and GenoRing was restored, 2 when
GenoRing could not be restored or updates are blocked, and 75 when another
GenoRing operation is already running on the instance.

Cron example (daily at 3:30):

  30 3 * * * cd /path/to/genoring && perl genoring.pl update -yes >>reports/cron.log 2>&1


=head3 upgrade

=head4 Syntax

  perl genoring.pl upgrade

=head4 Description

Upgrade GenoRing or a given GenoRing module. "Upgrade" will upgrade
GenoRing core and its modules or the given GenoRing module to a newer version.
Upgrading will also update the software and the data. "update" deals with what
is managed by the GenoRing module itself while "upgrade" deals with the version
of the GenoRing module: for instance, "updating" GenoRing core will update
Drupal modules while upgrading will change the version of GenoRing used which
may bring new features or a different behavior of the GenoRing platform.


=head3 build

=head4 Syntax

  perl genoring.pl build <MODULE> <SERVICE> [-arm[=ARCH]] [-no-cache]

=head4 Description

Builds the Docker container corresponding to the given module service if
sources are available. For ARM systems, you must use the "-arm" flag. It is also
possible to provide a specific ARM architecture (ARCH). If a source
"Dockerfile.arm" is provided, it will be used (regardless the specified ARCH
parameter) and if not, it will be generated (either using the ARCH architecture
or the default 'linux/arm64' architecture).
If "-no-cache" flag is set, Docker cache is not used to build image and a
complete (re)build is done instead.


=head3 shell

=head4 Syntax

  perl genoring.pl shell [SERVICE] [-cmd=<COMMAND>] [-local]

=head4 Description

Launches a bash shell in the main GenoRing container (the CMS container). If
SERVICE is specified, the corresponding service container will be used instead.
If COMMAND is specified, that command will be used instead of "bash".
If the "-local" flag is used, the shell (or COMMAND) is run on the local host
with the GenoRing environment variables instead of a container.


=head3 diag

=head4 Syntax

  perl genoring.pl diag

=head4 Description

Displays diagnostic information: Docker and Docker Compose versions, running
containers, Docker volumes, instance config file, Docker Compose file and
GenoRing setup logs.


=head3 localhooks

=head4 Syntax

  perl genoring.pl localhooks <HOOK> [MODULE]

=head4 Description

Runs the given local hook (ie. "init", "update", "clearcache") of all enabled
modules implementing it, or only of the given MODULE. Development and debugging
command.


=head3 containerhooks

=head4 Syntax

  perl genoring.pl containerhooks <HOOK> [MODULE]

=head4 Description

Runs the given container hook (ie. "enable", "update", "clearcache") in the
running containers of all enabled modules implementing it, or only of the given
MODULE. Development and debugging command.


=head3 exportvolume

=head4 Syntax

  perl genoring.pl exportvolume <VOLUME> [ARCHIVE.tar.gz]

=head4 Description

Exports the given Docker named volume to a tar.gz file in the GenoRing "volumes"
directory. An optional archive name can be provided by ARCHIVE.tar.gz,
otherwise a new name is generated (using "[volume name]_[date].tar.gz").


=head3 importvolume

=head4 Syntax

  perl genoring.pl importvolume <VOLUME> [ARCHIVE.tar.gz | DIRECTORY]

=head4 Description

Imports the given tar.gz archive file or directory into the given Docker named
volume.


=head3 version

=head4 Syntax

  perl genoring.pl version [MODULE] [-all | -latest]

=head4 Description

Displays current GenorRing version. If MODULE is specified, displays the current
module version. If "-latest" flag is used, displays the most recent available
version. If "-all" flag is used, displays all avaiable versions.



=head2 GLOBAL FLAGS

=head3 -arm

=head4 Syntax

  ... -arm[=ARCH] ...

=head4 Description

Use ARM versions for Docker compilation when available or run on ARM
architectures. You may specify an architecture, for example: "-arm=linux/arm64".
Default architecture is "linux/arm64". Using this flag excludes the "-platform"
flag.


=head3 -skip-checks

=head4 Syntax

  ... -skip-checks ...

=head4 Description

Bypasses Docker version checks.


=head3 -debug

=head4 Syntax

  ... -debug ...

=head4 Description

Enables debug mode (displays debug information).


=head3 -exposed-volumes

=head4 Syntax

  ... -exposed-volumes ...

=head4 Description

Forces Docker to use exposed named (shared) volumes. Must be used at
installation time to be stored in config and used every time.


=head3 -exposed-ports

=head4 Syntax

  ... -exposed-ports ...

=head4 Description

Exposes service ports on the host again (default behavior) when they have been
disabled using "-no-exposed-ports". Only supported by "start" and "setup"
commands.


=head3 -quiet-build

=head4 Syntax

  ... -quiet-build ...

=head4 Description

Use this flag to hide missing container compilation details.


=head3 -local

=head4 Syntax

  ... -local ...

=head4 Description

Only used by the "shell" command: runs the shell (or the command given by
"-cmd") on the local host with the GenoRing environment variables instead of
running it in a container.


=head3 -man

=head4 Syntax

  ... -man ...

=head4 Description

Prints the manual page and exits, like the "man" command. The command is not
run.


=head3 -managed

=head4 Syntax

  ... -managed ...

=head4 Description

Also applies the command to all the instances managed by current (master)
instance (see "attach" command). Supported by "start", "online", "offline",
"backend", "stop" and "status" commands. Managed instances are started (or
their status displayed) after current instance and stopped before it. The
"-yes", "-no", "-verbose", "-debug", "-quiet-build", "-skip-checks" and
"-health-timeout" flags are passed to managed instance commands. A failure on a
managed instance does not prevent processing the other ones but the command
exits with an error.

Ex.:
  perl genoring.pl start -managed
  perl genoring.pl status -managed
  perl genoring.pl stop -managed


=head3 -network

=head4 Syntax

  ... -network=<NETWORK_NAME>[:[SERVICE_LIST]] ...

=head4 Description

Adds some GenoRing services to the given additional Docker network (in addition
to the instance default network) or removes the network from the instance. This
flag is only supported by the "start" and "setup" commands. The network settings
are saved in the instance config ("config.yml") and used every time the Docker
Compose file is generated. Missing Docker networks are automatically created as
they are managed as external networks. Removed networks are not deleted from
Docker as they may still be used by other GenoRing instances.

=over 4

=item -network=<NETWORK_NAME>

Adds the services flagged with "network: auto" in their module definition
(currently "genoring-proxy" or its "genoring-proxy-httpd" alternative) to the
given network. Services of modules enabled later are also added if they are
flagged that way.

=item -network=<NETWORK_NAME>:<SERVICE_LIST>

Only adds the given comma-separated list of services to the given network (ex.:
"-network=genoring-hub:genoring-proxy,genoring").

=item -network=<NETWORK_NAME>:

Removes the given network from the instance config.

=back

This flag can be used multiple times on the same command line to manage several
networks. If GenoRing is already running, network changes will only be applied
once GenoRing is restarted.


=head3 -no

=head4 Syntax

  ... -no ...

=head4 Description

Automatically answers confirmations with 'no'. '-no' and '-yes' are mutually
exclusive flags.
The validation of environment settings ("setup") is not answered by this flag:
the user is asked (see "-default").


=head3 -no-backup

=head4 Syntax

  ... -no-backup ...

=head4 Description

Disables the use of automatic backups when performing site operations such as
modifying modules.


=head3 -no-exposed-ports

=head4 Syntax

  ... -no-exposed-ports ...

=head4 Description

Removes service ports exposed on the host (including the proxy HTTP and HTTPS
ports). The setting is saved in the instance config. The instance can then only
be reached through the proxy of a master GenoRing instance (see "attach"
command) and Drupal is configured to trust that reverse proxy. Only supported
by "start" and "setup" commands.


=head3 -no-exposed-volumes

=head4 Syntax

  ... -no-exposed-volumes ...

=head4 Description

Disables Docker exposed named (shared) volumes. Must be used at installation
time to be stored in config and used every time.


=head3 -path

=head4 Syntax

  ... -path=<BASE_PATH> ...

=head4 Description

Sets the base path under which current instance is served (ie. "/itc" for
"https://example.org/itc/") when it is managed by a master instance using the
same host name (see "attach" command). The value is saved in the instance
environment (GENORING_BASE_PATH) and an empty value ("-path=") serves the
instance at the root of its host. Only supported by "start" and "setup"
commands. The master instance must run "attach" again after a change.
SECURITY WARNING: an instance served under a base path of a master instance
shares the web origin of the master site and may introduce security issues on
the master site (see "attach" command).


=head3 -platform

=head4 Syntax

  ... -platform=<ARCH> ...

=head4 Description

Use the given architecture for Docker compilation and execution. This flag can
not be used in conjunction with the "-arm" flag.


=head3 -port

=head4 Syntax

  ... -port=<HTTP_PORT> ...

=head4 Description

Specifies the HTTP port to use. Default: 8080.


=head3 -verbose

=head4 Syntax

  ... -verbose ...

=head4 Description

Enables verbose mode (more text output with details).


=head3 -health-timeout

=head4 Syntax

  ... -health-timeout[=DELAYSEC] ...

=head4 Description

Maximum waiting time in seconds to wait for system to be ready. If the system is
not ready during this time, genoring.pl script will just stop and let know the
system might be still loading, which is ok. Default to 300 (seconds = 5minutes).
Some systems may require more than 5 minutes to be started, especially when
installing or enabling modules or during updates, so that delay may need to be
increased according to the machine running GenoRing. It can be set high but
sometimes, some docker services are never ready because of an error and the
given delay ensure GenoRing ends gracefully and gives back the hand to the admin
in such cases in reasonable time.


=head3 -yes

=head4 Syntax

  ... -yes ...

=head4 Description

Automatically answers confirmations with 'yes'. '-no' and '-yes' are mutually
exclusive flags.
Environment settings values ("setup") are still asked to the user; only their
final validation is automatically accepted (see "-default").

=cut

# Get configuration.
my $config = GetConfig();

print "GenoRing script $Genoring::GENORING_VERSION (project instance: " . GetProjectName() . ")\n\n";

# Options processing.
my ($man, $help) = (0, 0);

my @argv = @ARGV;
my $command = shift(@argv);
if (!$command || ($command =~ m/^-?-?help$|^[-\/]-?\?$/i)) {
  $help = shift(@argv) || 1;
}
elsif ($command =~ m/^-?-?man$/i) {
  $man = 1;
}
elsif ($command =~ m/^-?-?v(?:ersion)?$/i) {
  $command = 'version';
}

my @arguments;
my $arg = shift(@argv);
while (defined($arg)) {
  if ($arg =~ m/^--?([\w\-]+)(?:=(.*))?$/i) {
    my $flag = $1;
    # Check flag exists.
    if ($flag !~ m/^(?:all|arm|skip-checks|cmd|debug|default|delete-containers|exposed-ports|exposed-volumes|f|help|quiet-build|latest|local|man|managed|minimal|network|no|no-backups?|no-cache|no-exposed-ports|no-exposed-volumes|path|platform|port|preserve-env|reset|verbose|health-timeout|yes)$/) {
      warn "ERROR: Invalid flag '-$flag'.\n\n";
      pod2usage('-verbose' => 0, '-exitval' => 1);
    }
    # "-network" can be used multiple times: keep previous values.
    my @previous_networks = ('network' eq $flag) ? @{$g_flags->{'network'} || []} : ();
    $g_flags->{$flag} = defined($2) ? $2 : 1;
    # Check flags that require a value. Flags with an optional value ("-arm" and
    # "-health-timeout") only support the "-flag=value" syntax.
    if (!defined($2)
      && ($flag =~ m/^(?:cmd|path|platform|port|network)$/i)
    ) {
      # If no value was provided using the "=" syntax, try to use next argument.
      if (scalar(@argv) && ($argv[0] !~ m/^--?[a-z]/i)) {
        $g_flags->{$flag} = shift(@argv);
      }
      else {
        warn "ERROR: Invalid flag syntax for flag '-$flag'.\n\n";
        pod2usage('-verbose' => 0, '-exitval' => 1);
      }
    }
    elsif (!defined($2) && ('health-timeout' eq $flag)) {
      # No value provided: use default delay.
      $g_flags->{$flag} = '';
    }
    if ('network' eq $flag) {
      $g_flags->{'network'} = [@previous_networks, $g_flags->{'network'}];
    }
  }
  else {
    push(@arguments, $arg);
  }
  $arg = shift(@argv);
}

if (exists($g_flags->{'help'})) {
  $help = $command;
}

if (exists($g_flags->{'man'})) {
  $man = 1;
}

if (exists($g_flags->{'verbose'})) {
  $g_flags->{'verbose'} = 1;
}

if ($help) {
  if ('1' eq $help) {
    # Display main help.
    pod2usage('-verbose' => 0, '-exitval' => 0);
  }
  else {
    # Display command-specific help.
    pod2usage(
      '-verbose' => 99,
      '-sections' => [
        "OPTIONS/COMMANDS/$help",
        "OPTIONS/GLOBAL FLAGS/$help",
      ],
      '-exitval' => 0,
    );
  }
}
if ($man) {pod2usage('-verbose' => 2, '-noperldoc' => 1, '-exitval' => 0);}

if (exists($g_flags->{'yes'}) && exists($g_flags->{'no'})) {
  die "ERROR: '-yes' and '-no' flags are mutually exclusive!\n";
}

# Test license agreement.
if (!-e "$Genoring::GENORING_DIR/agreed.txt") {
  my $message = "License Agreement\n=================\nGenoRing is under *MIT License*. It is free and open-source software that will *always remain free to use*. Please read the provided LICENSE file for details.\nDo you agree with those conditions?";
  if (Confirm($message)) {
    my $agreed_fh;
    if (open($agreed_fh, '>:utf8', "$Genoring::GENORING_DIR/agreed.txt")) {
      print {$agreed_fh} "License agreed on the " . localtime->strftime('%Y-%m-%d') . "\n";
      close($agreed_fh);
    }
    else {
      print "WARNING: Unable to create 'agreed.txt' file.\n$!\n";
    }
    print "\n";
  }
  else {
    die "You must agree to the MIT License conditions to use GenoRing.\n";
  }
}

# Prevent concurrent operations on the instance (ie. an automatic update
# launched by a cron job while an admin is enabling a module).
if ($command && ($command =~ m/^(?:start|online|offline|backend|stop|reset|reinit(?:ialize)?|update|upgrade|setup|enable|disable|uninstall|backup|restore|clearcache|build|compile|en(?:able)?alt(?:ernative)?|dis(?:able)?alt(?:ernative)?|toexternal|tolocal|togenoring|todocker|attach|detach|localhooks|containerhooks|exportvolume|importvolume)$/i)) {
  my ($locked, $holder) = AcquireInstanceLock(join(' ', $command, @arguments));
  if (!$locked) {
    $holder ||= "unknown\n";
    $holder =~ s/^/  /mg;
    warn "ERROR: Another GenoRing operation is already running on this instance:\n${holder}Please wait for it to complete and try again.\n";
    exit(75);
  }
}

# Change debug mode if requested/forced.
$g_debug ||= exists($g_flags->{'debug'}) ? $g_flags->{'debug'} : 0;

# Allow alternative syntax for no-backups without "s".
if ($g_flags->{'no-backups'}) {
  $g_flags->{'no-backup'} = $g_flags->{'no-backups'};
}

# Check Docker requirements.
if (!$g_flags->{'skip-checks'}
    && ($Genoring::COMPATIBILITY !~ /\bdc1\b/)
) {
  # Docker command availability.
  my $output = qx($Genoring::DOCKER_COMMAND 2>&1) || '';
  if ($?) {
    die "ERROR: '$Genoring::DOCKER_COMMAND' command not found!\n$output\n";
  }
  # Docker version.
  my $docker_compose_version = qx($Genoring::DOCKER_COMPOSE_COMMAND version 2>&1);
  if ($?) {
    die "ERROR: '$Genoring::DOCKER_COMPOSE_COMMAND' command not available!\n";
  }
  elsif ($docker_compose_version !~ m/docker[ \-]compose.*\s+v?(?:[2-9]|\d{2,})\./i) {
    $docker_compose_version =~ m/\sv?([\d\.]+)/;
    die "ERROR: '$Genoring::DOCKER_COMPOSE_COMMAND' does not meet minimal version requirement (" . ($1 || 'unknown version') . " < v2)!\n";
  }
  # Docker command permission.
  $output = qx($Genoring::DOCKER_COMMAND ps 2>&1);
  if ($?) {
    die "ERROR: Current user not allowed to manage containers with '$Genoring::DOCKER_COMMAND' command!\n$output\n";
  }
}

# Init host name.
my ($hostname, $port);
if (-r "env/genoring_genoring.env") {
  $hostname = GetEnvVariable('env/genoring_genoring.env', 'GENORING_HOST');
  $port = GetEnvVariable('env/genoring_genoring.env', 'GENORING_PORT');
}
if ($hostname) {
  $ENV{'GENORING_HOST'} = $hostname;
}

# Check for HTTP port.
if ($g_flags->{'port'} && ($g_flags->{'port'} =~ m/^\d{2,}$/)) {
  # Port forced in parameters, ignore environment.
  $ENV{'GENORING_PORT'} = $g_flags->{'port'};
  if ((-r "env/genoring_genoring.env")
      && (!$port || ($g_flags->{'port'} != $port))
  ) {
    SetEnvVariable('env/genoring_genoring.env', 'GENORING_PORT', $g_flags->{'port'});
  }
}
elsif ($port) {
  # Port set in environment config, ignore global environment.
  $ENV{'GENORING_PORT'} = $port;
}
elsif ((-r "env/genoring_genoring.env") && $ENV{'GENORING_PORT'}) {
  # Port not set in environment config, use global environment.
  SetEnvVariable('env/genoring_genoring.env', 'GENORING_PORT', $ENV{'GENORING_PORT'});
}

# Check for a specific platform architecture.
if (exists($g_flags->{'arm'})) {
  # Use a default ARM platform if needed.
  if ((!$g_flags->{'arm'}) || ('1' eq $g_flags->{'arm'})) {
    $g_flags->{'arm'} = $Genoring::DEFAULT_ARM_ARCHITECTURE;
  }
  # Set platform to ARM.
  $g_flags->{'platform'} = $g_flags->{'arm'};
}
elsif (exists($g_flags->{'platform'}) && ('1' eq $g_flags->{'platform'})) {
  # If the platform flag is used without specifying a platform, clear it.
  delete($g_flags->{'platform'});
}
# Only set default platform if needed.
# Disabled as it does not work as expected.
# if ($g_flags->{'platform'}) {
#   $ENV{'DOCKER_DEFAULT_PLATFORM'} = $g_flags->{'platform'};
# }

# Check for exposed file system: forces what is set in config.
if ($config->{'no_exposed_volumes'}) {
  $g_flags->{'no-exposed-volumes'} = $config->{'no_exposed_volumes'};
  delete($g_flags->{'exposed-volumes'});
}
# For Windows FS, we can't use exposed shared FS as it crashes so we force set
# the appropriate flag.
# With Mac, Docker Desktop runs in a VM and FS permissions are not managed as
# expected and cause issues.
# Note: exposed volumes on those platforms can be forced using the flag
# "-exposed-volumes" and commands "exportvolume" and "importvolume" can be used to
# manage volume contents.
if (!CanUseExposedVolumes()
    && (!exists($g_flags->{'no-exposed-volumes'}))
    && (!$g_flags->{'exposed-volumes'})
) {
  print "NOTE: Exposed named (shared) volumes are disabled in your system to avoid issues.\n";
  $g_flags->{'no-exposed-volumes'} = 1;
}
# Synchronize variables.
$g_flags->{'no-exposed-volumes'} =
$ENV{'GENORING_NO_EXPOSED_VOLUMES'} =
  ($g_flags->{'no-exposed-volumes'} || $ENV{'GENORING_NO_EXPOSED_VOLUMES'});

# Make sure there is enough disk space.
CheckFreeSpace();

# Set default GenoRing user and group.
InitGenoringUser();
CheckGenoringUser();

# Restrict access to instance sensitive files (env, backups, ...) if needed.
SecureInstanceFiles();

# Set waiting time.
if (!$g_flags->{'health-timeout'} || ($g_flags->{'health-timeout'} !~ m/^\d+$/)) {
  $g_flags->{'health-timeout'} = $Genoring::STATE_MAX_TRIES;
}

# Update instance Docker networks, port exposition and base path.
# Base path to set once the environment is set up (first start).
my $pending_base_path;
if ($g_flags->{'network'}
  || exists($g_flags->{'no-exposed-ports'})
  || exists($g_flags->{'exposed-ports'})
  || exists($g_flags->{'path'})
) {
  if ($command !~ m/^(?:start|online|offline|backend|setup)$/i) {
    warn "WARNING: The '-network', '-no-exposed-ports', '-exposed-ports' and '-path' flags are only supported by 'start' and 'setup' commands. Ignored.\n";
  }
  else {
    if (exists($g_flags->{'no-exposed-ports'}) && exists($g_flags->{'exposed-ports'})) {
      die "ERROR: '-no-exposed-ports' and '-exposed-ports' flags are mutually exclusive!\n";
    }
    my $changed = 0;
    if (exists($g_flags->{'no-exposed-ports'}) || exists($g_flags->{'exposed-ports'})) {
      $changed = SetExposedPorts(exists($g_flags->{'exposed-ports'}));
    }
    if ($g_flags->{'network'}) {
      $changed = SetNetworks(@{$g_flags->{'network'}}) || $changed;
    }
    if (exists($g_flags->{'path'})) {
      my $base_path = Genoring::_NormalizeBasePath($g_flags->{'path'});
      if (-r 'env/genoring_genoring.env') {
        $changed = SetBasePath($base_path) || $changed;
      }
      else {
        $pending_base_path = $base_path;
      }
    }
    if ($changed && IsInstalled() && ($command !~ m/^setup$/i)) {
      # The "setup" command and the first start regenerate the Docker Compose
      # file anyway.
      print "Updating Docker Compose file...\n";
      GenerateDockerComposeFile();
      my (undef, $state) = IsContainerRunning($ENV{'COMPOSE_PROJECT_NAME'});
      if ($state && ($state =~ m/running/)) {
        print "NOTE: GenoRing is already running. Changes will only be applied once GenoRing is restarted (stop and start).\n";
      }
    }
  }
}

# Command exit code.
my $exit_code = 0;

# Managed instances processing.
my $managed_failures = 0;
my @managed_flags;
if (exists($g_flags->{'managed'})) {
  if ($command !~ m/^(?:start|online|offline|backend|stop|status)$/i) {
    warn "WARNING: The '-managed' flag is only supported by 'start', 'online', 'offline', 'backend', 'stop' and 'status' commands. Ignored.\n";
    delete($g_flags->{'managed'});
  }
  else {
    # Flags passed to managed instances.
    foreach my $flag ('yes', 'no', 'verbose', 'debug', 'quiet-build', 'skip-checks') {
      push(@managed_flags, "-$flag") if (exists($g_flags->{$flag}));
    }
    push(@managed_flags, '-health-timeout=' . $g_flags->{'health-timeout'});
    if ($command =~ m/^stop$/i) {
      # Stop managed instances before current instance.
      $managed_failures = RunManagedInstances('stop', @managed_flags);
      print "\n=== Current instance ===\n";
    }
  }
}

if ($command =~ m/^(?:start|online|offline|backend)$/i) {
  if (!-d $Genoring::VOLUMES_DIR) {
    if (Confirm("GenoRing was not started in that directory before. Do you want to initialize current directory (" . $ENV{'PWD'} . ") as a GenoRing instance directory?")) {
      mkdir($Genoring::VOLUMES_DIR);
    }
    else {
      die("No \"volumes\" directory. Stopping here.");
    }
  }

  if (!exists($g_flags->{'quiet-build'})) {
    # Build missing containers with sources.
    BuildMissingContainers();
  }

  # Check if setup needs to be run first.
  if (!IsInstalled()) {
    # Needs first-time initialization.
    print "GenoRing needs to be setup...\n";
    SetupGenoring();
    if (defined($pending_base_path)) {
      # Applied by the next (online) start.
      SetBasePath($pending_base_path);
    }
  }
  # Add requested mode.
  if ($command !~ m/^start$/i) {
    unshift(@arguments, lc($command));
  }
  print "Starting GenoRing...\n";
  StartGenoring(@arguments);
  print "...GenoRing started.\n";

  print "Ensuring services are ready...\n";
  # Get enabled modules.
  my $modules = GetModules(1);
  eval {
    WaitModulesReady(@$modules);
  };
  if ($@) {
    die $@ . "\nIt might be possible GenoRing needs more time to get ready. You may check GenoRing logs using 'perl genoring.pl logs -f' to watch for errors.";
  }
  print "...GenoRing is ready to accept client connections.\n";
  if (GetConfig()->{'no_exposed_ports'}) {
    print "\n  --> No port exposed: this instance is only reachable through the proxy of a master GenoRing instance (see 'attach' command) using the host '" . $ENV{'GENORING_HOST'} . "'.\n";
  }
  else {
    print "\n  --> http://" . $ENV{'GENORING_HOST'} . ":" . $ENV{'GENORING_PORT'} . "/\n";
    if (GetConfig()->{'managed_instances'}) {
      ListManagedInstances();
    }
  }
}
elsif ($command =~ m/^stop$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  print "Stopping GenoRing...\n";
  StopGenoring(@arguments);
  print "...GenoRing stopped.\n";
}
elsif ($command =~ m/^logs?$/i) {
  GetLogs(@arguments);
}
elsif ($command =~ m/^status$/i) {
  GetStatus(@arguments);
}
elsif ($command =~ m/^(?:reset|reinit(?:ialize)?)$/i) {
  Reinitialize(@arguments);
}
elsif ($command =~ m/^update$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  my $report = Update(@arguments);
  my %exit_codes = (
    'failed' => 1,
    'critical' => 2,
    'blocked' => 2,
  );
  $exit_code = $exit_codes{$report->{'status'}} || 0;
}
elsif ($command =~ m/^upgrade$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  Upgrade(@arguments);
}
elsif ($command =~ m/^setup$/i) {
  # (Re)run environment setup and docker-compose.yml generation.
  SetupGenoringEnvironment($g_flags->{'reset'}, @arguments);
  if (defined($pending_base_path)) {
    SetBasePath($pending_base_path);
  }
  GenerateDockerComposeFile();
}
elsif ($command =~ m/^enable$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  InstallModule(@arguments);
}
elsif ($command =~ m/^disable$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  DisableModule(@arguments);
}
elsif ($command =~ m/^uninstall$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  UninstallModule(@arguments);
}
elsif ($command =~ m/^backup$/i) {
  Backup(@arguments);
}
elsif ($command =~ m/^restore$/i) {
  Restore(@arguments);
}
elsif ($command =~ m/^clearcache$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  ClearModuleCaches();
}
elsif ($command =~ m/^(?:build|compile)$/i) {
  Build(@arguments);
}
elsif ($command =~ m/^modules$/i) {
  print join(', ', @{GetModules(@arguments)}) . "\n";
}
elsif ($command =~ m/^(?:moduledetails|moduleinfo)$/i) {
  my ($module) = @arguments;
  if (!$module) {
    die "ERROR: ModuleDetails: Missing module name!\n";
  }
  my $module_info = GetModuleInfo($module);
  if (!$module_info || !%$module_info) {
    die "ERROR: ModuleDetails: Unknown module '$module'!\n";
  }
  print "Module: " . ($module_info->{'name'} || '!NAME MISSING!') . "\n";
  print "Machine name: $module\n";
  my $description = $module_info->{'description'} || '';
  # @todo Also split too long lines according to terminal line length.
  $description =~ s/\n/\n    /g;
  print "Description: " . $description . "\n";
  print "Version: " . ($module_info->{'version'} || 'n/a') . "\n";
  print "Tags: " . join(', ', @{$module_info->{'tags'} || []}) . "\n";
  print "Services: " . join(', ', keys(%{$module_info->{'services'}})) . "\n";
  print "Volumes: " . join(', ', keys(%{$module_info->{'volumes'}})) . "\n";
  # @todo Add alternatives and dependencies.
}
elsif ($command =~ m/^volumes$/i) {
  my $volumes = GetVolumes(@arguments);
  foreach my $volume (sort keys(%$volumes)) {
    print "$volume (" . join(', ', @{$volumes->{$volume}}) . ")\n";
  }
}
elsif ($command =~ m/^services$/i) {
  my $services = GetServices(@arguments);
  foreach my $service (sort keys(%$services)) {
    print "$service (" . $services->{$service} . ")\n";
  }
}
elsif ($command =~ m/^alt(?:ernatives?)?$/i) {
  ListAlternatives(@arguments);
}
elsif ($command =~ m/^en(?:able)?alt(?:ernative)?$/i) {
  EnableAlternative(@arguments);
}
elsif ($command =~ m/^dis(?:able)?alt(?:ernative)?$/i) {
  DisableAlternative(@arguments);
}
elsif ($command =~ m/^(?:toexternal|tolocal)$/i) {
  ToExternalService(@arguments);
}
elsif ($command =~ m/^(?:togenoring|todocker)$/i) {
  ToGenoringService(@arguments);
}
elsif ($command =~ m/^attach$/i) {
  # Check if installed.
  if (!IsInstalled()) {
    warn "GenoRing needs to be setup first.\n";
    exit(1);
  }
  AttachInstance(@arguments);
}
elsif ($command =~ m/^detach$/i) {
  DetachInstance(@arguments);
}
elsif ($command =~ m/^instances$/i) {
  ListManagedInstances();
}
elsif ($command =~ m/^shell$/i) {
  RunShell(@arguments);
}
elsif ($command =~ m/^diag$/i) {
  GetDiagosticLogs(@arguments);
}
elsif ($command =~ m/^localhooks$/i) {
  ApplyLocalHooks(@arguments);
}
elsif ($command =~ m/^containerhooks$/i) {
  ApplyContainerHooks(@arguments);
}
elsif ($command =~ m/^exportvolume$/i) {
  ExportVolume(@arguments);
}
elsif ($command =~ m/^importvolume$/i) {
  ImportIntoVolume(@arguments);
}
elsif ($command =~ m/^version$/i) {
  my ($module) = (@arguments);
  if ($module && ($g_flags->{'all'} || $g_flags->{'latest'})) {
    die "ERROR: '-all' and '-latest' flags are not supported for modules yet.\n";
  }
  if ($module) {
    my $info = GetModuleInfo($module);
    if (exists($info->{'version'})) {
     print "$module: $info->{'version'}\n";
    }
    else {
     print "No version information available for module '$module'\n";
    }
  }
  else {
    print "$Genoring::GENORING_VERSION\n";
  }
  if ($g_flags->{'all'}) {
    my @versions = GetAvailableVersions(@arguments);
    if (!@versions) {
     print "Available versions: n/a\n";
    }
    else {
      print "Available versions:\n* " . join("\n* ", @versions) . "\n";
    }
  }
  elsif ($g_flags->{'latest'}) {
    my ($version) = GetAvailableVersions(@arguments);
    $version ||= 'n/a';
    print "Latest version: $version\n";
  }
}
else {
  warn "ERROR: Invalid command '$command'.\n\n" if $command;
  pod2usage('-verbose' => 0, '-exitval' => 1);
}

# Start managed instances or get their status after current instance.
if (exists($g_flags->{'managed'}) && ($command !~ m/^stop$/i)) {
  $managed_failures = RunManagedInstances(lc($command), @managed_flags);
}
if ($managed_failures) {
  warn "ERROR: Command '$command' failed on $managed_failures managed instance(s).\n";
  exit(1);
}

exit($exit_code);

__END__
# CODE END
###########

=pod

=head1 AUTHORS

Valentin GUIGNON (Bioversity), v.guignon@cgiar.org

=head1 VERSION

Version 1.0

Date 27/10/2025

=head1 SEE ALSO

GenoRing documentation (README.md).

=cut
