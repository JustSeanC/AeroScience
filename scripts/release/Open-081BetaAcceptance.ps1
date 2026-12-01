#Requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CandidateFolder,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$ExpectedSourceCommit,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedReceiptSha256)
$ErrorActionPreference='Stop'
& "$PSScriptRoot/Open-080BetaAcceptance.ps1" -CandidateFolder $CandidateFolder -ExpectedSourceCommit $ExpectedSourceCommit -ExpectedReceiptSha256 $ExpectedReceiptSha256 -BetaVariant '081'
