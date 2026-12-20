; Standard electron-builder NSIS installer; do not remove user data.
!macro customInit
  ReadRegStr $R6 HKCU "${INSTALL_REGISTRY_KEY}" "InstallLocation"
  ReadRegStr $R7 HKLM "${INSTALL_REGISTRY_KEY}" "InstallLocation"
  ${If} $R6 != ""
  ${OrIf} $R7 != ""
    ${If} ${Silent}
      SetErrorLevel 1
      Quit
    ${EndIf}
    MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "My Watch is already installed. Replace the old program files? The installer will keep your app data and back up existing saved editor data. Standard NSIS upgrade removes old program files before installing the new ones. Close My Watch first. Move personal files out of the installation folder before continuing, since the installer may remove all files there. Continue?" IDYES +2
    Quit
    ; Store the backup outside the application and its uninstallation directory.
    SetShellVarContext current
    StrCpy $R0 "$APPDATA\My Watch\my-watch-data.json"
    ${IfNot} ${FileExists} "$R0"
      StrCpy $R0 "$APPDATA\mi-wach\my-watch-data.json"
    ${EndIf}
    ${If} ${FileExists} "$R0"
      ClearErrors
      CreateDirectory "$APPDATA\My Watch Backups"
      GetTempFileName $R1 "$APPDATA\My Watch Backups"
      IfErrors backup_failed
      Delete "$R1"
      ClearErrors
      CreateDirectory "$R1"
      IfErrors backup_failed
      CopyFiles /SILENT "$R0" "$R1"
      IfErrors backup_failed
      IfFileExists "$R1\my-watch-data.json" 0 backup_failed
      ${StdUtils.HashFile} $R2 "SHA2-512" "$R0"
      ${StdUtils.HashFile} $R3 "SHA2-512" "$R1\my-watch-data.json"
      StrLen $R4 $R2
      StrCmp $R4 "128" 0 backup_failed
      StrCmp $R2 $R3 backup_ok backup_failed
      backup_failed:
        MessageBox MB_OK|MB_ICONSTOP "Could not verify the backup. Installation cancelled. Existing data was not removed."
        SetErrorLevel 1
        Quit
      backup_ok:
        DetailPrint "Verified data backup: $R1"
    ${EndIf}
    ${If} $installMode == "all"
      SetShellVarContext all
    ${EndIf}
  ${EndIf}
!macroend
