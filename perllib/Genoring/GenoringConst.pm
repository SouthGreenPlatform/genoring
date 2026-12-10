=pod

=head1 NAME

GenoRingConst - Contains GenoRing Perl constants.

=head1 SYNOPSIS

use GenoringConst;

=head1 REQUIRES

Perl5

=head1 DESCRIPTION

This module contains GenoRing global constants.

=cut

require 5.010;
use strict;
use warnings;
use utf8;
use Cwd qw(abs_path cwd);
use File::Basename qw(basename dirname);
use File::Spec;
use FindBin;




# Package constants
####################

=pod

=head1 CONSTANTS

B<$COMPATIBILITY>: (string)

Compatibility mode. If set, behavior and executed commands (Run() function) are
adapted for the given compatibility.
Multiple compatibility should be separated by spaces.
Set to '' for regular execution.

Supported compatibilities:

=over 4

=item 'dc1'

For Docker Compose v1 compatibility.

=item 'dos'

For MS-DOS compatibility (Windows).

=back

B<@RESERVED_BASE_PATHS>: (list of strings)

First path segments used by a GenoRing site that can not be used as base path
of managed instances served under that site (see AttachInstance()).

B<$CONSTRAINT_TYPE_REGEX>: (string)

Regular expression used to match a dependency constraint. One of "REQUIRES",
"CONFLICTS", "BEFORE" and "AFTER" (case insensitive).

B<$DEBUG>: (boolean)

Enables/disables local debug mode.

B<$DEFAULT_ARCHITECTURE>: (string)

Default architecture to use.

B<$DEFAULT_ARM_ARCHITECTURE>: (string)

Default ARM architecture to use.

B<$DEPENDENCY_REGEX>: (string)

Regular expression used to match a dependency. Match order:
$1: module name
$2: optional version constraint (=, <, <=, >, >=)
$3: optional major version (always set if $3 is set)
$4: optional minor version
$5: optional stability
$6: optional service or volume name

B<$DOCKER_COMMAND>: (string)

Docker command (executable name with or without path).

B<$DOCKER_COMPOSE_COMMAND>: (string)

Docker compose command (including "docker" command).

B<$DOCKER_BUILD_COMMAND>: (string)

Docker build command (including "docker" command).

B<$DOCKER_COMPOSE_FILE>: (string)

Name of the Docker Compose file.

B<$DOCKER_COMPOSE_OVERRIDE_FILE>: (string)

Name of the override file for Docker Compose.

B<$EXTRA_HOSTS>: (string)

Name of the extra hosts config file that contains service names replaced by
local hosts (IPs).

B<$GENORING_DEFAULT_PORT>: (integer)

Default HTTP port of GenoRing.

B<$GENORING_DIR>: (string)

Installation directory of GenoRing.

B<$GENORING_REPOSITORY>: (string)

Git repository where GenoRing is.

B<$GENORING_TAGS_URL>: (string)

URL to fetch available tags in JSON format. The returned JSON must be an array
of objects, and each object must have a key "name" with the version as value.

B<$GENORING_VERSION>: (string)

Current GenoRing script version.

B<$IS_CGI>: (boolean)

Tells if GenoRing is currently running from CGI (true) or command line (false).

B<$IS_MOD_PERL>: (boolean)

Tells if GenoRing is currently running as Apache Perl mod (true).

B<$MODULES_DIR>: (string)

Name of the modules directory.

B<$CONFIG_FILE>: (string)

Name of the config file.

B<$LOCK_FILE>: (string)

Name of the instance lock file (relative to the instance directory). It is used
to prevent concurrent GenoRing operations (ie. an automatic update launched by a
cron job while an admin is enabling a module) on a same instance.

B<$MODULE_NAME_REGEX>: (string)

Regular expression used to match valid module names.

B<$NOTIFICATION_EVENTS>: (array ref)

Default list of update report statuses that trigger an admin notification when
notifications are enabled in the instance config (see Notify()).

B<$NULL>: (string)

The null output (/dev/null on Linux and nul on Windows).

B<%OS>: (hash)

Hash associating an OS name ($^O) to a normalized OS architecture.

B<$OVERRIDE_KEY_LENGTH>: (integer)

Number of hexadecimal characters of the key used to tag service override
images (see "genoring-override-<service>:<key>" images).

B<$OVERRIDE_LABEL_PREFIX>: (string)

Prefix of the Docker labels set on service override images to track their
content signature and the base image they were built from.

B<$PRIVATE_DIR_MODE>: (integer)

Permissions of directories containing sensitive data (ie. "env" and
"sysbackups"): only accessible by their owner.

B<$PRIVATE_FILE_MODE>: (integer)

Permissions of files containing sensitive data (ie. environment files and
generated Docker Compose file): only readable and writable by their owner.

B<$PROFILE_CONSTRAINT_REGEX>: (string)

Regular expression used to match Docker execution profiles supported by
GenoRing.

B<$REPORTS_DIR>: (string)

Name of the directory (relative to the instance directory) containing operation
reports (ie. update reports).

B<$SERVICE_CONSTRAINT_REGEX>: (string)

Regular expression used to match service constraints in module config files.

B<$SERVICE_NAME_REGEX>: (string)

Regular expression used to match valid service names.

B<$STATE_MAX_TRIES>: (integer)

Maximum number of seconds to wait for a service to be ready (running).

B<$SYSBACKUPS_DIR>: (string)

Name of the directory (relative to the instance directory) containing GenoRing
framework backups (performed by "genoring.pl backup"). It is not a Docker
volume and it is not shared with containers: containers internal backups are
stored in the "backups" Docker volume ("volumes/backups").

B<$UPDATE_BLOCKER_FILE>: (string)

Name of the file (in $REPORTS_DIR) created when an update failed and the
instance could not be restored. While it exists, updates are refused (unless
forced) so that automatic updates do not worsen the situation. It must be
removed by an admin once the instance has been repaired.

B<$VOLUMES_DIR>: (string)

Name of the shared docker volume directory.

B<$VOLUME_NAME_REGEX>: (string)

Regular expression used to match valid volume names.

=cut

our $COMPATIBILITY = '';
# First path segments used by a GenoRing site that can not be used as base path
# of managed instances served under current site.
our @RESERVED_BASE_PATHS = qw(
  admin batch brapi cas contextual core filter genoring gigwa jbrowse jsonapi
  libraries media modules node profiles rest search sites system taxonomy
  themes user vendor
);
our $CONSTRAINT_TYPE_REGEX = '((?i:REQUIRES|CONFLICTS|BEFORE|AFTER))';
our $DEBUG = 0;
our $DEFAULT_ARCHITECTURE = 'linux/amd64';
our $DEFAULT_ARM_ARCHITECTURE = 'linux/arm64';
our $DOCKER_COMMAND = 'docker';
our $DOCKER_COMPOSE_COMMAND = $DOCKER_COMMAND . ' compose';
our $DOCKER_BUILD_COMMAND = $DOCKER_COMMAND . ' buildx build';
our $DOCKER_COMPOSE_FILE = 'docker-compose.yml';
our $DOCKER_COMPOSE_OVERRIDE_FILE = 'docker-compose.override.yml';
our $EXTRA_HOSTS = 'extra-hosts.yml';
our $GENORING_DEFAULT_PORT = 8080;
our $GENORING_DIR = $ENV{'GENORING_DIR'} || abs_path(File::Spec->catdir(dirname(__FILE__), '..', '..'));
our $GENORING_REPOSITORY = 'https://github.com/SouthGreenPlatform/genoring.git';
our $GENORING_TAGS_URL = 'https://api.github.com/repos/SouthGreenPlatform/genoring/tags';
our $GENORING_VERSION = '1.0-alpha9';
our $IS_MOD_PERL = exists($ENV{'MOD_PERL'});
our $CONFIG_FILE = 'config.yml';
our $LOCK_FILE = '.genoring.lock';
our $MODULE_NAME_REGEX = '[a-z][a-z0-9_]*';
our $NOTIFICATION_EVENTS = ['updated', 'partial', 'failed', 'critical', 'blocked'];
our $NULL = '/dev/null';
# See https://perldoc.perl.org/perlport
our %OS = (
  ''         => 'Unix',
  'aix'      => 'Unix',
  'bsdos'    => 'Unix',
  'cygwin'   => 'Unix',
  'dec_osf'  => 'Unix',
  'dgux'     => 'Unix',
  'dynixptx' => 'Unix',
  'freebsd'  => 'Unix',
  'hpux'     => 'Unix',
  'irix'     => 'Unix',
  'linux'    => 'Unix',
  'netbsd'   => 'Unix',
  'openbsd'  => 'Unix',
  'sco_sv'   => 'Unix',
  'sco3'     => 'Unix',
  'solaris'  => 'Unix',
  'sunos'    => 'Unix',
  'svr4'     => 'Unix',
  'ultrix'   => 'Unix',
  'unicos'   => 'Unix',
  'unicosmk' => 'Unix',
  'darwin'   => 'Mac',
  'macos'    => 'Mac',
  'rhapsody' => 'Mac',
  'dos'      => 'Win32',
  'mswin32'  => 'Win32',
  'netware'  => 'Win32',
  'os2'      => 'Win32',
  'symbian'  => 'Win32',
  'amigaos'  => 'unsup',
  'beos'     => 'unsup',
  'haiku'    => 'unsup',
  'machten'  => 'unsup',
  'mpeix'    => 'unsup',
  'next'     => 'unsup',
  'os390'    => 'unsup',
  'riscos'   => 'unsup',
  'vmesa'    => 'unsup',
  'vms'      => 'unsup',
  'vos'      => 'unsup',
);
our $OVERRIDE_KEY_LENGTH = 12;
our $OVERRIDE_LABEL_PREFIX = 'org.genoring.override';
our $PRIVATE_DIR_MODE = 0700;
our $PRIVATE_FILE_MODE = 0600;
our $PROFILE_CONSTRAINT_REGEX = '(?:((?:dev|staging|prod|backend|offline)(?:\s*,\s*(?:dev|staging|prod|backend|offline))*):)?';
our $REPORTS_DIR = 'reports';
our $SERVICE_CONSTRAINT_REGEX = '(?:([a-z0-9\-\_]+)\s)?';
our $SERVICE_NAME_REGEX = '[a-z][a-z0-9\-]*';
our $STATE_MAX_TRIES = 300;
our $SYSBACKUPS_DIR = 'sysbackups';
our $UPDATE_BLOCKER_FILE = 'update-blocked.txt';
our $VOLUMES_DIR = $ENV{'GENORING_VOLUMES_DIR'} || File::Spec->catfile(cwd(), 'volumes');
our $VOLUME_NAME_REGEX = '[a-z][a-z0-9\-]*';
# Constants that depends on others.
our $DEPENDENCY_REGEX = "($MODULE_NAME_REGEX)(?:\\s+(?:([<>]?=?)\\s*)(\\d+)(?:\\.(\\d+))?(alpha|beta|dev)?)?(?:\\s+($SERVICE_NAME_REGEX|$VOLUME_NAME_REGEX))?";
our $IS_CGI = $IS_MOD_PERL || (exists($ENV{'GATEWAY_INTERFACE'}) && $ENV{'GATEWAY_INTERFACE'});
our $MODULES_DIR = File::Spec->catfile($GENORING_DIR, 'modules');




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
