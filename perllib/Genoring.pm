=pod

=head1 NAME

GenoRing - Contains GenoRing Perl library.

=head1 SYNOPSIS

use Genoring;

=head1 REQUIRES

Perl 5.10

=head1 EXPORTS

$g_debug $g_exec_prefix $g_flags $g_project
ApplyContainerHooks ApplyLocalHooks Backup CanUseExposedVolumes
CheckFreeSpace CheckGenoringUser CleanupOperations ClearInternalCache ClearModuleCaches
CompareVersions Build BuildMissingContainers Confirm
CopyDirectory CopyFiles CopyModuleFiles CopyVolumeFiles
CreateVolumeDirectory DeleteAllContainers DisableAlternative
DisableModule EnableAlternative EnableModule EndOperations ExportVolume
GenerateDockerComposeFile GetConfig GetContainerName GetDiagosticLogs
GetEnvironmentFiles GetEnvVariable GetLogs GetModuleAlternatives
GetModuleConf GetModuleInfo GetModuleRealState GetModules GetModulesConfig
GetModuleServices GetModuleVolumes GetOs GetProfile GetProjectName
GetRunningMode GetServices GetState GetStatus GetVolumeName GetVolumes ImportIntoVolume
HandleShellExecutionError InitGenoringUser InstallModule IsContainerRunning
ListAlternatives ParseDependencies ParseVersion PerformContainerOperations
PerformLocalOperations PrepareOperations Reinitialize RemoveDependencyFiles
RemoveEnvFiles RemoveModuleConf RemoveVolumeDirectories RemoveVolumeFiles
Restore Run RunShell SaveConfig SetEnvVariable SetModuleConf SetupGenoring
SetupGenoringEnvironment StartGenoring StopGenoring ToGenoringService
ToExternalService UninstallModule Update Upgrade UpgradeFrameworkAlpha8
WaitModulesReady IsGitAvailable GetAvailableVersions GetPathVolume
GetVolumeMapping IsInstalled WriteBackupManifest ReadBackupManifest
ValidateBackupManifest ParseNetworkFlag SetNetworks GetServiceNetworkMode
GetServiceNetworks EnsureNetworks SetExposedPorts GetReverseProxyAddresses
GetInstanceProxyConfig AttachInstance DetachInstance RefreshManagedInstances
ListManagedInstances RunManagedInstances GetBasePath SetBasePath
RestrictPermissions SecureInstanceFiles GetProxyServer GetProxyService
AcquireInstanceLock ReleaseInstanceLock VerifyOperations PreserveOperationBackup
FormatUpdateReport WriteUpdateReport Notify StartHookReports StopHookReports
ParseHookReport

=head1 DESCRIPTION

This module contains GenoRing library.

=cut

package Genoring;

require 5.010;
use strict;
use warnings;
use utf8;
# Note: constants must be loaded first as GenoringFunc initializes some of its
# global variables from them (ie. $g_debug from $Genoring::DEBUG).
use Genoring::GenoringConst;
use Genoring::GenoringFunc;
use Genoring::GenoringEnv;

use base qw(Exporter);
our @EXPORT = qw(
  $g_debug $g_exec_prefix $g_flags $g_project
  ApplyContainerHooks ApplyLocalHooks Backup CanUseExposedVolumes
  CheckFreeSpace CheckGenoringUser CleanupOperations ClearInternalCache ClearModuleCaches
  CompareVersions Build BuildMissingContainers Confirm
  CopyDirectory CopyFiles CopyModuleFiles CopyVolumeFiles
  CreateVolumeDirectory DeleteAllContainers DisableAlternative
  DisableModule EnableAlternative EnableModule EndOperations ExportVolume
  GenerateDockerComposeFile GetConfig GetContainerName GetDiagosticLogs
  GetEnvironmentFiles GetEnvVariable GetLogs GetModuleAlternatives
  GetModuleConf GetModuleInfo GetModuleRealState GetModules GetModulesConfig
  GetModuleServices GetModuleVolumes GetOs GetProfile GetProjectName
  GetRunningMode GetServices GetState GetStatus GetVolumeName GetVolumes ImportIntoVolume
  HandleShellExecutionError InitGenoringUser InstallModule IsContainerRunning
  ListAlternatives ParseDependencies ParseVersion PerformContainerOperations
  PerformLocalOperations PrepareOperations Reinitialize RemoveDependencyFiles
  RemoveEnvFiles RemoveModuleConf RemoveVolumeDirectories RemoveVolumeFiles
  Restore Run RunShell SaveConfig SetEnvVariable SetModuleConf SetupGenoring
  SetupGenoringEnvironment StartGenoring StopGenoring ToGenoringService
  ToExternalService UninstallModule Update Upgrade UpgradeFrameworkAlpha8
  WaitModulesReady IsGitAvailable GetAvailableVersions GetPathVolume
  GetVolumeMapping IsInstalled WriteBackupManifest ReadBackupManifest
  ValidateBackupManifest ParseNetworkFlag SetNetworks GetServiceNetworkMode
  GetServiceNetworks EnsureNetworks SetExposedPorts GetReverseProxyAddresses
  GetInstanceProxyConfig AttachInstance DetachInstance RefreshManagedInstances
  ListManagedInstances RunManagedInstances GetBasePath SetBasePath
  RestrictPermissions SecureInstanceFiles GetProxyServer GetProxyService
  AcquireInstanceLock ReleaseInstanceLock VerifyOperations PreserveOperationBackup
  FormatUpdateReport WriteUpdateReport Notify StartHookReports StopHookReports
  ParseHookReport
);
# Init $NULL.
$Genoring::NULL = ('Win32' eq GetOs()) ? 'nul' : '/dev/null';

# Init config automatically.
GetConfig();




# CODE END
###########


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
