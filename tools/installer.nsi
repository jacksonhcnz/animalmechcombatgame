; Windows installer for Animal Mech Combat. Build with tools/build_windows.sh (needs NSIS).
; Installs for the current user only, so it needs no administrator rights.
Unicode true
!include "MUI2.nsh"

!define APP_NAME "Animal Mech Combat"
!define APP_EXE "AnimalMechCombat.exe"
!ifndef APP_VERSION
  !define APP_VERSION "0.0.0"
!endif
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\AnimalMechCombat"

Name "${APP_NAME} ${APP_VERSION}"
OutFile "..\build\AnimalMechCombat-${APP_VERSION}-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\AnimalMechCombat"
RequestExecutionLevel user
SetCompressor /SOLID lzma
VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey "ProductName" "${APP_NAME}"
VIAddVersionKey "ProductVersion" "${APP_VERSION}"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
VIAddVersionKey "FileDescription" "${APP_NAME} installer"
VIAddVersionKey "CompanyName" "Animal Mech Combat contributors"

!insertmacro MUI_PAGE_LICENSE "..\LICENSE"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Install"
  SetOutPath "$INSTDIR"
  ; The build is versioned; the installed copy keeps a fixed name so upgrades replace it.
  File "/oname=${APP_EXE}" "..\build\AnimalMechCombat-${APP_VERSION}.exe"
  File "..\LICENSE"
  File "..\CREDITS.md"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}"
  ; Starts the game in VR (OpenXR needs the Vulkan renderer).
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\${APP_NAME} (VR).lnk" "$INSTDIR\${APP_EXE}" "--xr-mode on --rendering-driver vulkan"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}"
  CreateShortcut "$DESKTOP\${APP_NAME} (VR).lnk" "$INSTDIR\${APP_EXE}" "--xr-mode on --rendering-driver vulkan"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Animal Mech Combat contributors"
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\CREDITS.md"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\${APP_NAME}\${APP_NAME} (VR).lnk"
  Delete "$SMPROGRAMS\${APP_NAME}\Uninstall.lnk"
  RMDir "$SMPROGRAMS\${APP_NAME}"
  Delete "$DESKTOP\${APP_NAME}.lnk"
  Delete "$DESKTOP\${APP_NAME} (VR).lnk"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
SectionEnd
