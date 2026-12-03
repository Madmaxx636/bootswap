; Setup wizard for bootswap on Windows (Inno Setup 6.4 or newer).
; Build: iscc /DAppVersion=0.1.0 /DSourceDir=<folder with bootswap.exe and the .ps1 files> bootswap-setup.iss
;
; The wizard finds the Linux boot entries on this PC, asks which one
; "Restart into Linux" should start, then runs install.ps1 to create the
; shortcut and the scheduled task that lets it work without a UAC prompt.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "."
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif

[Setup]
AppId={{191B2D76-24EF-493D-8FC9-4F4835841E3F}
AppName=bootswap
AppVersion={#AppVersion}
AppVerName=bootswap {#AppVersion}
AppPublisher=bootswap
AppPublisherURL=https://github.com/Madmaxx636/bootswap
AppSupportURL=https://github.com/Madmaxx636/bootswap/issues
DefaultDirName={autopf}\bootswap
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=bootswap-{#AppVersion}-windows-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName=bootswap
UninstallDisplayIcon={app}\bootswap.exe
SetupLogging=yes

[Messages]
WelcomeLabel2=This adds a "Restart into Linux" shortcut that restarts your PC straight into Linux, skipping the boot menu.%n%nYour boot order and Secure Boot settings are not changed.
FinishedHeadingLabel=bootswap is ready
FinishedLabelNoIcons=Use "Restart into Linux" in the Start menu whenever you're done in Windows.%n%nBefore your first switch, have your BitLocker recovery key handy (aka.ms/myrecoverykey), in case Windows asks for it when you come back.
FinishedLabel=Use "Restart into Linux" in the Start menu whenever you're done in Windows.%n%nBefore your first switch, have your BitLocker recovery key handy (aka.ms/myrecoverykey), in case Windows asks for it when you come back.

[Tasks]
Name: desktopicon; Description: "Put a ""Restart into Linux"" icon on the desktop"
Name: faststartup; Description: "Turn off Windows Fast Startup (recommended for dual booting: it can corrupt files shared with Linux)"; Check: FastStartupIsOn

[Files]
Source: "{#SourceDir}\bootswap.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\install.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\uninstall.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Run]
Filename: "{app}\bootswap.exe"; Parameters: "switch --entry {code:GetEntry}"; Description: "Restart into Linux now"; Flags: postinstall unchecked runhidden nowait skipifsilent

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\uninstall.ps1"" -KeepFiles"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveTaskAndShortcuts"

[Code]
var
  LinuxPage: TInputOptionWizardPage;
  EntryIds: TArrayOfString;
  EntryLabels: TArrayOfString;
  SecureBoot: String;

{ Split a line on tabs. }
procedure SplitTabs(const Line: String; var Parts: TArrayOfString);
var
  S: String;
  P, N: Integer;
begin
  S := Line;
  N := 0;
  SetArrayLength(Parts, 0);
  repeat
    P := Pos(#9, S);
    SetArrayLength(Parts, N + 1);
    if P > 0 then
    begin
      Parts[N] := Copy(S, 1, P - 1);
      Delete(S, 1, P);
    end
    else
      Parts[N] := S;
    N := N + 1;
  until P = 0;
end;

function JoinLines(const Lines: TArrayOfString): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to GetArrayLength(Lines) - 1 do
    Result := Result + Lines[I] + #13#10;
end;

procedure AddEntry(const Id, Name: String);
var
  N: Integer;
begin
  N := GetArrayLength(EntryIds);
  SetArrayLength(EntryIds, N + 1);
  SetArrayLength(EntryLabels, N + 1);
  EntryIds[N] := Id;
  EntryLabels[N] := Name;
end;

{ Read the firmware boot entries with "bootswap list" before the wizard
  opens, so setup can stop early with a clear message if there's nothing
  to switch to. }
function InitializeSetup(): Boolean;
var
  ResultCode, I, Pass: Integer;
  ExecOut: TExecOutput;
  Parts: TArrayOfString;
  Kind: String;
begin
  Result := False;
  ExtractTemporaryFile('bootswap.exe');
  if not ExecAndCaptureOutput(ExpandConstant('{tmp}\bootswap.exe'), 'list', '', SW_HIDE,
                              ewWaitUntilTerminated, ResultCode, ExecOut) or (ResultCode <> 0) then
  begin
    SuppressibleMsgBox('bootswap couldn''t read this PC''s firmware boot entries.' + #13#10#13#10 +
      JoinLines(ExecOut.StdErr) + #13#10 +
      'Both Windows and Linux need to be installed in UEFI mode.',
      mbCriticalError, MB_OK, IDOK);
    Exit;
  end;

  { Prefer entries recognised as Linux; fall back to unrecognised ones,
    which may be a distro bootswap doesn't know by name. }
  for Pass := 1 to 2 do
  begin
    if Pass = 1 then Kind := 'linux' else Kind := 'unknown';
    if GetArrayLength(EntryIds) = 0 then
      for I := 0 to GetArrayLength(ExecOut.StdOut) - 1 do
      begin
        SplitTabs(ExecOut.StdOut[I], Parts);
        if (Pass = 1) and (GetArrayLength(Parts) >= 2) and (Parts[0] = 'secure_boot') then
          SecureBoot := Parts[1];
        if (GetArrayLength(Parts) >= 6) and (Parts[0] = 'entry') and (Parts[2] = Kind) and (Parts[3] = '1') then
          AddEntry(Parts[1], Parts[5]);
      end;
  end;

  if GetArrayLength(EntryIds) = 0 then
  begin
    SuppressibleMsgBox('No Linux installation was found in this PC''s boot entries.' + #13#10#13#10 +
      'Install Linux on this PC first (in UEFI mode), then run this setup again. ' +
      'If you can start Linux from your PC''s boot menu but still see this, please report it at github.com/Madmaxx636/bootswap/issues.',
      mbError, MB_OK, IDOK);
    Exit;
  end;
  Result := True;
end;

procedure InitializeWizard();
var
  I: Integer;
begin
  LinuxPage := CreateInputOptionPage(wpWelcome,
    'Choose your Linux', 'Which system should "Restart into Linux" start?',
    'bootswap found these Linux boot entries on this PC. Pick the one you want to switch to.',
    True, False);
  for I := 0 to GetArrayLength(EntryIds) - 1 do
    LinuxPage.Add(EntryLabels[I] + '   (boot entry ' + EntryIds[I] + ')');
  LinuxPage.SelectedValueIndex := 0;
end;

{ With only one Linux entry there's nothing to choose; the Ready page still shows it. }
function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = LinuxPage.ID) and (GetArrayLength(EntryIds) = 1);
end;

function GetEntry(Param: String): String;
begin
  Result := EntryIds[LinuxPage.SelectedValueIndex];
end;

function GetEntryLabel(): String;
begin
  Result := EntryLabels[LinuxPage.SelectedValueIndex] + ' (boot entry ' + GetEntry('') + ')';
end;

function FastStartupIsOn(): Boolean;
var
  Value: Cardinal;
begin
  Result := RegQueryDWordValue(HKLM, 'SYSTEM\CurrentControlSet\Control\Session Manager\Power',
                               'HiberbootEnabled', Value) and (Value = 1);
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo,
  MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  Result := '"Restart into Linux" will start:' + NewLine + Space + GetEntryLabel();
  if MemoTasksInfo <> '' then
    Result := Result + NewLine + NewLine + MemoTasksInfo;
  if SecureBoot = 'off' then
    Result := Result + NewLine + NewLine +
      'Note: Secure Boot is off. Some games'' anti-cheat (Valorant, Battlefield 6, FACEIT and others) ' +
      'need it turned on in your PC''s firmware settings.';
end;

{ Create the scheduled task and shortcuts once the files are in place. }
procedure CurStepChanged(CurStep: TSetupStep);
var
  Params: String;
  ResultCode: Integer;
begin
  if CurStep <> ssPostInstall then Exit;
  Params := '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '"' +
            ' -Entry ' + GetEntry('') + ' -InstallDir "' + ExpandConstant('{app}') + '"';
  if WizardIsTaskSelected('desktopicon') then
    Params := Params + ' -DesktopShortcut';
  if WizardIsTaskSelected('faststartup') then
    Params := Params + ' -DisableFastStartup';
  WizardForm.StatusLabel.Caption := 'Creating the "Restart into Linux" shortcut...';
  Log('Running install.ps1 with: ' + Params);
  if not Exec('powershell.exe', Params, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    SuppressibleMsgBox('bootswap was copied, but creating the "Restart into Linux" shortcut failed (code ' +
      IntToStr(ResultCode) + ').' + #13#10#13#10 +
      'You can retry from PowerShell opened as administrator:' + #13#10 +
      'powershell -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\install.ps1') + '" -Entry ' + GetEntry(''),
      mbError, MB_OK, IDOK);
end;
