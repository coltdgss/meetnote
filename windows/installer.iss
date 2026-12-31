; MeetNote installer for Windows 10/11 (64-bit), built by GitHub Actions:
;   ISCC.exe /DAppVersion=0.1.0 windows\installer.iss
; Installs for the current user only, so no administrator rights are needed.

#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif

[Setup]
AppId={{6E0B7E7C-3F0A-4D7E-9C4B-6D3A2F1E8B51}
AppName=MeetNote
AppVersion={#AppVersion}
AppPublisher=coltdgss
DefaultDirName={localappdata}\Programs\MeetNote
DefaultGroupName=MeetNote
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=meetnote-setup
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\meetnote.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ja"; MessagesFile: "compiler:Languages\Japanese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; Written by the app for its notifications and the links they open.
[Registry]
Root: HKCU; Subkey: "Software\Classes\meetnote"; Flags: dontcreatekey uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\GSS.MeetNote"; Flags: dontcreatekey uninsdeletekey

[Icons]
Name: "{group}\MeetNote"; Filename: "{app}\meetnote.exe"
Name: "{autodesktop}\MeetNote"; Filename: "{app}\meetnote.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\meetnote.exe"; Description: "{cm:LaunchProgram,MeetNote}"; Flags: nowait postinstall skipifsilent
