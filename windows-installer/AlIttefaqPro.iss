; Al Ittefaq Pro - single-file Windows installer (Inno Setup 6)
; Build: ISCC.exe /DAppVersion=1.5.2 windows-installer\AlIttefaqPro.iss
; Expects Flutter release output at app\build\windows\x64\runner\Release\
#ifndef AppVersion
  #define AppVersion "1.5.2"
#endif

[Setup]
AppId={{A17E9C42-8B3D-4F21-9E6A-1A2B3C4D5E6F}
AppName=Al Ittefaq Pro
AppVersion={#AppVersion}
AppPublisher=Al Ittefaq Rice Mill
DefaultDirName={autopf}\Al Ittefaq Pro
DefaultGroupName=Al Ittefaq Pro
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\installer-output
OutputBaseFilename=Al-Ittefaq-Pro-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName=Al Ittefaq Pro
; fix85: installer/shortcut/taskbar icon = same golden AI logo as APK
SetupIconFile=app_icon.ico
UninstallDisplayIcon={app}\al_ittefaq_app.exe
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop par shortcut banayen"; GroupDescription: "Shortcut:"; Flags: checkedonce

[Files]
Source: "..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; fix85: Microsoft VC++ runtime bundled — no more MSVCP140/VCRUNTIME140
; DLL errors on a fresh PC. The CRT DLLs are also copied beside the
; exe by the build workflow (app-local), this is the belt-and-braces.
#ifexist "vc_redist.x64.exe"
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall
#endif

[Icons]
Name: "{group}\Al Ittefaq Pro"; Filename: "{app}\al_ittefaq_app.exe"
Name: "{autodesktop}\Al Ittefaq Pro"; Filename: "{app}\al_ittefaq_app.exe"; Tasks: desktopicon

[Run]
#ifexist "vc_redist.x64.exe"
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Zaroori Windows files lag rahi hain..."; Flags: waituntilterminated runhidden
#endif
Filename: "{app}\al_ittefaq_app.exe"; Description: "Al Ittefaq Pro kholen"; Flags: nowait postinstall skipifsilent
