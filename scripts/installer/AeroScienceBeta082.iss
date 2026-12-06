; Stable beta product. Compile through Build-082BetaCandidate.ps1.
#ifndef PayloadDir
  #error PayloadDir is required
#endif
#ifndef VcRuntime
  #error VcRuntime is required
#endif
#ifndef InstallMarker
  #error InstallMarker is required
#endif
#ifndef OutputDirectory
  #error OutputDirectory is required
#endif

[Setup]
AppId={{A081B101-37B0-4F61-9B2E-E89E876D516B}
AppName=AeroScience Beta
AppVersion=0.8.2-beta.1
AppVerName=AeroScience 0.8.2 Beta 1
AppPublisher=AeroScience contributors
AppSupportURL=https://github.com/JustSeanC/AeroScience/issues
DefaultDirName={localappdata}\Programs\AeroScience-Beta-v0.8.1
DefaultGroupName=AeroScience Beta
DisableProgramGroupPage=yes
DisableWelcomePage=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.19045
AppMutex=Local\AeroScience.Desktop
SetupMutex=Local\AeroScience.Beta.Setup
CloseApplications=no
RestartApplications=no
UsePreviousAppDir=no
WizardStyle=modern
SetupIconFile=..\..\src\AeroScience.Engine\wwwroot\branding\aeroscience.ico
SetupLogging=yes
LicenseFile={#PayloadDir}\application\LICENSE
InfoBeforeFile={#PayloadDir}\INSTALL-NOTES.txt
OutputDir={#OutputDirectory}
OutputBaseFilename=AeroScience-Engineering-Setup-v0.8.2-beta.1
VersionInfoVersion=0.8.2.1
UninstallDisplayName=AeroScience 0.8.2 Beta 1
UninstallDisplayIcon={app}\application\AeroScience.exe
Compression=lzma2
SolidCompression=yes

[Tasks]
Name: desktopicon; Description: "Create a Beta 1 desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked

[Files]
Source: "{#PayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Track this application-owned marker as an ordinary installed file. Normal
; uninstall removes it without deleting any profile, research or unknown files.
Source: "{#InstallMarker}"; DestDir: "{app}"; DestName: "BETA081-INSTALL.ini"; Flags: ignoreversion
Source: "{#InstallMarker}"; DestName: "incoming-beta.ini"; Flags: dontcopy
Source: "{#PayloadDir}\BETA-PAYLOAD.json"; DestName: "incoming-beta.json"; Flags: dontcopy
Source: "{#SourcePath}\BetaUpgrade.ps1"; Flags: dontcopy
Source: "{#VcRuntime}"; DestName: "VC_redist.x64.exe"; Flags: dontcopy

[Icons]
Name: "{userprograms}\AeroScience Beta\AeroScience Beta"; Filename: "{app}\application\AeroScience.exe"; WorkingDir: "{app}\application"
Name: "{userdesktop}\AeroScience Beta"; Filename: "{app}\application\AeroScience.exe"; WorkingDir: "{app}\application"; Tasks: desktopicon
Name: "{userprograms}\AeroScience Beta\Tester guide"; Filename: "{app}\START-HERE.html"

[Registry]
Root: HKCU; Subkey: "Software\AeroScience\Beta\v0.8.1"; ValueType: string; ValueName: "InstallDirectory"; ValueData: "{app}"; Flags: uninsdeletevalue

[Run]
Filename: "{app}\application\AeroScience.exe"; Description: "Launch AeroScience 0.8.2 Beta 1"; Flags: postinstall nowait skipifsilent unchecked

[Code]
const
  BetaKey = 'Software\AeroScience\Beta\v0.8.1';
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{A081B101-37B0-4F61-9B2E-E89E876D516B}_is1';
  BetaProduct = 'A081B101-37B0-4F61-9B2E-E89E876D516B';
  ReleaseVersion = '0.8.2-beta.1';
var
  ExistingInstall, ExistingVersion: String;
  UpdateMutex: THandle;

function CreateMutex(Attributes: Integer; InitialOwner: Boolean; Name: String): THandle;
  external 'CreateMutexW@kernel32.dll stdcall';
function ReleaseHandle(Handle: THandle): Boolean;
  external 'CloseHandle@kernel32.dll stdcall';
function LastWin32Error: Integer;
  external 'GetLastError@kernel32.dll stdcall';

function WithinPath(Child, Parent: String): Boolean;
begin
  Child := Lowercase(AddBackslash(ExpandFileName(Child)));
  Parent := Lowercase(AddBackslash(ExpandFileName(Parent)));
  Result := Pos(Parent, Child) = 1;
end;

function Overlaps(A, B: String): Boolean;
begin
  Result := (B <> '') and (WithinPath(A, B) or WithinPath(B, A));
end;

function FolderHasContents(Folder: String): Boolean;
var Item: TFindRec;
begin
  Result := False;
  if FindFirst(AddBackslash(Folder) + '*', Item) then
  begin
    try
      repeat
        if (Item.Name <> '.') and (Item.Name <> '..') then begin Result := True; Break; end;
      until not FindNext(Item);
    finally FindClose(Item); end;
  end;
end;

function GetFileAttributesW(FileName: String): Cardinal;
  external 'GetFileAttributesW@kernel32.dll stdcall';

function NoReparseAncestors(Folder: String): Boolean;
var Attr: Cardinal; Parent: String;
begin
  Result := True;
  repeat
    Attr := GetFileAttributesW(Folder);
    if (Attr <> $FFFFFFFF) and ((Attr and $400) <> 0) then begin Result := False; Exit; end;
    Parent := ExtractFileDir(RemoveBackslashUnlessRoot(Folder));
    if Parent = Folder then Exit;
    Folder := Parent;
  until Folder = '';
end;

function RegistryConflicts(Key, Folder: String; Depth: Integer): Boolean;
var Names: TArrayOfString; Saved: String; I: Integer;
begin
  Result := False;
  if Depth > 6 then begin Result := True; Exit; end;
  if RegQueryStringValue(HKCU, Key, 'InstallDirectory', Saved) and Overlaps(Folder, Saved) then
    if (CompareText(Key, 'Software\AeroScience\Beta\v0.8.1') <> 0) or
       not (WithinPath(Folder, Saved) and WithinPath(Saved, Folder)) then Result := True;
  if RegQueryStringValue(HKCU, Key, 'MissionDirectory', Saved) and Overlaps(Folder, Saved) then Result := True;
  if RegQueryStringValue(HKCU, Key, 'ScienceLibraryDirectory', Saved) and Overlaps(Folder, Saved) then Result := True;
  if RegQueryStringValue(HKCU, Key, 'CommunityDirectory', Saved) and Overlaps(Folder, Saved) then Result := True;
  if RegGetSubkeyNames(HKCU, Key, Names) then
    for I := 0 to GetArrayLength(Names)-1 do
      if RegistryConflicts(Key + '\' + Names[I], Folder, Depth+1) then Result := True;
end;

function SimulatorClosed: Boolean;
var Locator, Services, Processes: Variant;
begin
  Result := False;
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Services := Locator.ConnectServer('.', 'root\CIMV2');
    Processes := Services.ExecQuery('SELECT Name FROM Win32_Process WHERE Name="FlightSimulator2024.exe" OR Name="FlightSimulator.exe" OR Name="fspackagetool.exe"');
    Result := Processes.Count = 0;
  except
    Log('Could not verify simulator/package-builder process state.');
  end;
end;

function RecoveryPending(Folder: String): Boolean;
begin
  Result := DirExists(AddBackslash(Folder) + '.beta-upgrade\pending');
end;

function SameBetaOwner(Folder: String): Boolean;
var Saved, Uninstaller, Command: String;
begin
  Uninstaller := AddBackslash(Folder) + 'unins000.exe';
  Result := NoReparseAncestors(Folder) and NoReparseAncestors(Uninstaller) and
    NoReparseAncestors(AddBackslash(Folder) + 'unins000.dat') and
    RegQueryStringValue(HKCU, BetaKey, 'InstallDirectory', Saved) and
    WithinPath(Folder, Saved) and WithinPath(Saved, Folder) and
    FileExists(Uninstaller) and FileExists(AddBackslash(Folder) + 'unins000.dat') and
    RegQueryStringValue(HKCU, UninstallKey, 'UninstallString', Command) and
    ((CompareText(Command, '"' + Uninstaller + '"') = 0) or
     (CompareText(Command, Uninstaller) = 0));
end;

function InstalledVersion(Folder: String): String;
var Marker, Actual, Expected: String;
    Parsed: Int64;
begin
  Result := '';
  Marker := AddBackslash(Folder) + 'BETA081-INSTALL.ini';
  if not NoReparseAncestors(Marker) or
    not NoReparseAncestors(AddBackslash(Folder) + 'application\AeroScience.exe') or
    (GetIniString('AeroScienceBeta081', 'Product', '', Marker) <> BetaProduct) then Exit;
  Result := GetIniString('AeroScienceBeta081', 'Version', '', Marker);
  Expected := Result;
  if (StringChange(Expected, '-beta.', '.') <> 1) or not StrToVersion(Expected, Parsed) or
    not GetVersionNumbersString(AddBackslash(Folder) + 'application\AeroScience.exe', Actual) or
    (Actual <> Expected) then Result := '';
end;

function SupportedVersion(Version: String): Boolean;
var Minimum, Maximum, Current: Int64; Limit: String;
begin
  Limit := ReleaseVersion;
  StringChange(Limit, '-beta.', '.');
  Result := (StringChange(Version, '-beta.', '.') = 1) and StrToVersion(Version, Current) and
    StrToVersion(Limit, Maximum) and StrToVersion('0.8.1.1', Minimum) and
    (ComparePackedVersion(Current, Minimum) >= 0) and (ComparePackedVersion(Current, Maximum) <= 0);
end;

function InstallationAllowed(Folder: String): Boolean;
begin
  Result := NoReparseAncestors(Folder) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\Programs\AeroScience')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\Programs\AeroScience-Beta-v0.8.0')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\Programs\AeroScience-Beta-v0.8.2')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Beta-v0.8.0')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Beta-v0.8.1')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Beta-v0.8.2')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Candidate-v0.8.1')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Development-v0.8.2')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Validation-v0.8.0')) and
    not Overlaps(Folder, ExpandConstant('{localappdata}\AeroScience-Validation-v0.8.1')) and
    not RegistryConflicts('Software\AeroScience', Folder, 0);
  if ExistingInstall <> '' then
    Result := Result and WithinPath(Folder, ExistingInstall) and WithinPath(ExistingInstall, Folder) and SameBetaOwner(Folder)
  else
    Result := Result and not FolderHasContents(Folder);
end;

function InitializeSetup: Boolean;
begin
  Result := False;
  if not RegQueryStringValue(HKCU, BetaKey, 'InstallDirectory', ExistingInstall) then begin
    if RegKeyExists(HKCU, UninstallKey) then begin
      SuppressibleMsgBox('The registered beta is missing its application-folder ownership record.', mbError, MB_OK, IDOK); Exit;
    end;
    ExistingInstall := '';
  end else begin
    if not SameBetaOwner(ExistingInstall) then begin
      SuppressibleMsgBox('The registered beta application folder could not be verified. Repair the current beta before updating.', mbError, MB_OK, IDOK); Exit;
    end;
    ExistingVersion := InstalledVersion(ExistingInstall);
    if not SupportedVersion(ExistingVersion) and not RecoveryPending(ExistingInstall) then begin
      SuppressibleMsgBox('This installer cannot replace that beta version. Run an installer for the installed version or a supported update.', mbError, MB_OK, IDOK); Exit;
    end;
  end;
  Result := True;
end;

procedure InitializeWizard;
begin
  if ExistingInstall <> '' then begin
    WizardForm.DirEdit.Text := ExistingInstall;
    WizardForm.WelcomeLabel2.Caption := 'AeroScience Beta was detected. Setup will update that installation and keep its research and preferences.';
  end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (ExistingInstall <> '') and (PageID = wpSelectDir);
end;

function InitializeUninstall: Boolean;
begin
  Result := SimulatorClosed and not CheckForMutexes('Local\AeroScience.Desktop') and not RecoveryPending(ExpandConstant('{app}'));
  if not Result then SuppressibleMsgBox('Close AeroScience and MSFS before uninstalling. If an upgrade is pending, rerun the beta installer first.', mbError, MB_OK, IDOK);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = wpSelectDir then begin
    Result := InstallationAllowed(WizardDirValue);
    if not Result then SuppressibleMsgBox('Choose an empty application folder outside AeroScience profiles and research storage.', mbError, MB_OK, IDOK);
  end;
end;

function RunUpgrade(Action, Folder, Version: String): String;
var Status: Integer; Detail: AnsiString; Tmp, Args: String;
begin
  Result := '';
  Tmp := ExpandConstant('{tmp}\');
  DeleteFile(Tmp + 'beta-upgrade-result.txt');
  Args := '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ' + AddQuotes(Tmp + 'BetaUpgrade.ps1') +
    ' -Action ' + Action + ' -Install ' + AddQuotes(Folder) +
    ' -Profile ' + AddQuotes(ExpandConstant('{localappdata}\AeroScience-Beta-v0.8.1')) +
    ' -IncomingManifest ' + AddQuotes(Tmp + 'incoming-beta.json') +
    ' -IncomingMarker ' + AddQuotes(Tmp + 'incoming-beta.ini') +
    ' -Result ' + AddQuotes(Tmp + 'beta-upgrade-result.txt');
  if Version <> '' then Args := Args + ' -PreviousVersion ' + AddQuotes(Version);
  if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Args, '', SW_HIDE, ewWaitUntilTerminated, Status) or (Status <> 0) then begin
    if LoadStringFromFile(Tmp + 'beta-upgrade-result.txt', Detail) then Result := Trim(UTF8Decode(Detail));
    if Result = '' then Result := 'Beta application verification failed. Review the setup log.';
    Log(Result);
  end;
end;

function VcRuntimeNeeded: Boolean;
var Installed: Cardinal; Current, Bundled: String; CurrentVersion, BundledVersion: Int64;
begin
  Result := True;
  if RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) and (Installed = 1) and
     RegQueryStringValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Version', Current) then
  begin
    ExtractTemporaryFile('VC_redist.x64.exe');
    if GetVersionNumbersString(ExpandConstant('{tmp}\VC_redist.x64.exe'), Bundled) then
    begin
      if (Length(Current) > 0) and ((Current[1] = 'v') or (Current[1] = 'V')) then Delete(Current, 1, 1);
      if StrToVersion(Current, CurrentVersion) and StrToVersion(Bundled, BundledVersion) then Result := ComparePackedVersion(CurrentVersion, BundledVersion) < 0;
    end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer; MutexError: Integer; Folder: String;
begin
  Result := '';
  Folder := ExpandConstant('{app}');
  if not InstallationAllowed(ExpandConstant('{app}')) then
  begin
    Result := 'Use the verified existing beta folder or choose an empty folder outside research storage.'; Exit;
  end;
  if not SimulatorClosed then begin Result := 'Close MSFS and any package builder yourself before installing this candidate. No process was stopped.'; Exit; end;
  if UpdateMutex = 0 then begin
    UpdateMutex := CreateMutex(0, False, 'Local\AeroScience.Desktop');
    MutexError := LastWin32Error;
    if (UpdateMutex = 0) or (MutexError = 183) then begin
      if UpdateMutex <> 0 then ReleaseHandle(UpdateMutex);
      UpdateMutex := 0;
      Result := 'Close AeroScience before updating.'; Exit;
    end;
  end;
  ExtractTemporaryFile('BetaUpgrade.ps1');
  ExtractTemporaryFile('incoming-beta.json');
  ExtractTemporaryFile('incoming-beta.ini');
  if RecoveryPending(Folder) then begin
    Result := RunUpgrade('Recover', Folder, '');
    if Result <> '' then Exit;
    ExistingVersion := InstalledVersion(Folder);
  end;
  if (ExistingInstall <> '') and not SupportedVersion(ExistingVersion) then begin
    Result := 'The registered beta version is unsupported. Use the matching or a newer installer.'; Exit;
  end;
  if VcRuntimeNeeded then
  begin
    ExtractTemporaryFile('VC_redist.x64.exe');
    if not ShellExec('runas', ExpandConstant('{tmp}\VC_redist.x64.exe'), '/install /quiet /norestart', '', SW_SHOW, ewWaitUntilTerminated, Code) then
      Result := 'Microsoft Visual C++ could not start. Approve its administrator prompt and retry.'
    else if (Code = 3010) or (Code = 1641) then NeedsRestart := True
    else if (Code <> 0) and (Code <> 1638) then Result := 'Microsoft Visual C++ installation failed (code ' + IntToStr(Code) + '). No application files were replaced.';
  end;
  if (Result = '') and not NeedsRestart then Result := RunUpgrade('Prepare', Folder, ExistingVersion);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var Failure, OldLink, Expected: String; Shell, Link: Variant; I: Integer;
begin
  if CurStep = ssPostInstall then begin
    Failure := RunUpgrade('Verify', ExpandConstant('{app}'), '');
    if Failure <> '' then RaiseException(Failure);
    if ExistingInstall <> '' then begin
      try
        Shell := CreateOleObject('WScript.Shell');
        for I := 0 to 2 do begin
          if I = 0 then OldLink := ExpandConstant('{userprograms}\AeroScience 0.8.1 Beta 1\AeroScience 0.8.1 Beta 1.lnk')
          else if I = 1 then OldLink := ExpandConstant('{userdesktop}\AeroScience 0.8.1 Beta 1.lnk')
          else OldLink := ExpandConstant('{userprograms}\AeroScience 0.8.1 Beta 1\Tester guide.lnk');
          Expected := ExpandConstant('{app}\application\AeroScience.exe');
          if I = 2 then Expected := ExpandConstant('{app}\START-HERE.html');
          if FileExists(OldLink) and NoReparseAncestors(OldLink) then begin
            Link := Shell.CreateShortcut(OldLink);
            if CompareText(Link.TargetPath, Expected) = 0 then DeleteFile(OldLink);
          end;
        end;
      except
        Log('Could not inspect the previous beta shortcuts. They still open the current installation.');
      end;
    end;
    if UpdateMutex <> 0 then begin ReleaseHandle(UpdateMutex); UpdateMutex := 0; end;
  end;
end;

procedure DeinitializeSetup;
var Failure: String;
begin
  if UpdateMutex <> 0 then begin
    if (ExistingInstall <> '') and SameBetaOwner(ExistingInstall) and RecoveryPending(ExistingInstall) then begin
      Failure := RunUpgrade('Recover', ExistingInstall, '');
      if Failure <> '' then Log('Rerun setup to finish beta recovery.');
    end;
    ReleaseHandle(UpdateMutex);
  end;
end;

// No UninstallDelete or automatic toolbar removal: beta data, other installations and Community packages stay intact. Remove only the beta toolbar through beta Settings before uninstalling if desired.
