; Script generated for Inno Setup (6.x or newer)
; Scout Launcher Installer & Auto-Updater Script
; Author: Tom McGuire (io.github.tommcguire)

#ifndef AppVersion
  #define AppVersion "0.9.1.Beta"
#endif

#define MyAppName "Scout Launcher"
#define MyAppPublisher "Tom McGuire"
#define MyAppURL "https://github.com/Tom-McGuire/Scout-Launcher"
#define MyAppExeName "scout_launcher.exe"
#define MyAppId "{{C24B2B0A-272E-495B-883F-8C7F7D2C021E}}"

[Setup]
; AppId uniquely identifies this application in the Windows Registry and Add/Remove Programs
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppVerName={#MyAppName} {#AppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}

; Supports both per-user (%LOCALAPPDATA%\Programs\ScoutLauncher, no admin required)
; and all-users (C:\Program Files\ScoutLauncher, admin UAC) installs via Inno Setup's
; Select Install Mode dialog ({autopf} resolves automatically based on chosen mode).
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DefaultDirName={autopf}\ScoutLauncher
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline

; Output file configuration
OutputDir=..\..
OutputBaseFilename=ScoutLauncher_windows_x64_Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}

; Compression settings
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern

; Silent update and running application handling:
; CloseApplications and RestartApplications allow smooth in-app updates using:
;   NetworkSuiteLauncher_windows_x64_Setup.exe /SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS
CloseApplications=yes
RestartApplications=yes
CloseApplicationsFilter=*.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; Copy all build artifacts from the Flutter Windows runner release directory
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon; IconFilename: "{app}\{#MyAppExeName}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent runasoriginaluser
Filename: "{app}\{#MyAppExeName}"; Flags: nowait postinstall skipifnotsilent runasoriginaluser; Check: ShouldRelaunchAfterSilentUpdate

[Code]
function ShouldRelaunchAfterSilentUpdate: Boolean;
begin
  Result := ExpandConstant('{param:RELAUNCH|0}') = '1';
end;
