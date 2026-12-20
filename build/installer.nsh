; My Watch: diagnose registered installs, ask separately about data and removal.
; Cleanup is selective and happens after the new app is installed.
; Native process enumeration: no localized tasklist text and no forced termination.
; Expanded in both the installer and the newly generated uninstaller.
!macro MWCheckRunning
  ${Do}
    ${nsProcess::FindProcess} "${APP_EXECUTABLE_FILENAME}" $R0
    ${If} $R0 == 603
      ${ExitDo}
    ${ElseIf} $R0 == 0
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "My Watch ще працює. Закрийте його повністю (також у системному треї). Збережіть проєкт перед закриттям. Натисніть Повторити після виходу." /SD IDCANCEL IDRETRY +3
      SetErrorLevel 2
      Quit
    ${Else}
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "Не вдалося перевірити процес My Watch (код $R0). Це не означає, що програма запущена. Закрийте My Watch і натисніть Повторити або скасуйте установку." /SD IDCANCEL IDRETRY +3
      SetErrorLevel 2
      Quit
    ${EndIf}
    Sleep 1000
  ${Loop}
!macroend

!macro customCheckAppRunning
  !insertmacro MWCheckRunning
!macroend

!ifndef BUILD_UNINSTALLER
!macro customWelcomePage
  !define MUI_WELCOMEPAGE_TITLE "Nova Watch — My Watch ${VERSION}"
  !define MUI_WELCOMEPAGE_TEXT "Вітаємо в майстрі встановлення Nova Watch.$\r$\n$\r$\nПідготуй власні циферблати для годинника. Обери диск і папку встановлення на наступному кроці.$\r$\n$\r$\nНатисни Далі, щоб продовжити."
  !insertmacro MUI_PAGE_WELCOME
!macroend

Var mwUserDir
Var mwMachineDir
Var mwUserUninstall
Var mwMachineUninstall
Var mwMigrationChoice
Var mwHasData
Var mwRemovalConsent
Var mwAllowRecovery
Var mwRecovered
Var mwRecoveryOldDir
Var mwRecoveryBase
Var mwRecoveryTarget
Var mwRecoveryCount
Var mwRecoveryUserDir
Var mwRecoveryMachineDir
Var mwRecoveryExtraDir
Var mwRecoveryScope
Var mwCleanupResult
Var mwCleanupFailed
Var mwOldDetected
Var mwConsentResult

!macro MWBackupFile SOURCE TAG
  ${If} ${FileExists} "${SOURCE}"
    ClearErrors
    CreateDirectory "$APPDATA\My Watch Backups"
    GetTempFileName $R1 "$APPDATA\My Watch Backups"
    IfErrors mw_backup_fail_${TAG}
    Delete "$R1"
    ClearErrors
    CreateDirectory "$R1"
    IfErrors mw_backup_fail_${TAG}
    CopyFiles /SILENT "${SOURCE}" "$R1"
    IfErrors mw_backup_fail_${TAG}
    IfFileExists "$R1\my-watch-data.json" 0 mw_backup_fail_${TAG}
    ${StdUtils.HashFile} $R2 "SHA2-512" "${SOURCE}"
    ${StdUtils.HashFile} $R3 "SHA2-512" "$R1\my-watch-data.json"
    StrLen $R4 $R2
    StrCmp $R4 "128" 0 mw_backup_fail_${TAG}
    StrCmp $R2 $R3 mw_backup_ok_${TAG} mw_backup_fail_${TAG}
    mw_backup_fail_${TAG}:
      MessageBox MB_OK|MB_ICONSTOP "Не вдалося створити або перевірити резервну копію. Встановлення припинено; старі дані не видалено." /SD IDOK
      SetErrorLevel 1
      Quit
    mw_backup_ok_${TAG}:
      DetailPrint "Verified data backup: $R1"
  ${EndIf}
!macroend

; Each decision is independent, including when a previous installation
; exists but its saved-data file has not been created.
!macro MWDefineConsentFunction
Function MWAskConsents
  SetShellVarContext current
  !insertmacro MWCheckRunning
  ${If} ${Silent}
    ${GetParameters} $R5
    ${If} $mwOldDetected == "1"
    ${AndIf} $mwRemovalConsent == "no"
      ClearErrors
      ${GetOptions} $R5 "/MWKEEPOLD" $R6
      ${IfNot} ${Errors}
        StrCpy $mwRemovalConsent "keep"
      ${Else}
        ClearErrors
        ${GetOptions} $R5 "/MWCONFIRMREMOVE" $R6
        ${If} ${Errors}
          SetErrorLevel 1
          Quit
        ${EndIf}
        StrCpy $mwRemovalConsent "yes"
      ${EndIf}
      StrCpy $mwAllowRecovery "yes"
    ${EndIf}
    ${If} $mwMigrationChoice == ""
      ClearErrors
      ${GetOptions} $R5 "/MWMIGRATE=" $mwMigrationChoice
      ${If} $mwMigrationChoice != "reuse"
      ${AndIf} $mwMigrationChoice != "fresh"
        SetErrorLevel 1
        Quit
      ${EndIf}
    ${EndIf}
  ${Else}
    InitPluginsDir
    File "/oname=$PLUGINSDIR\MWSetupUI.exe" "${BUILD_RESOURCES_DIR}\generated\SetupUI.exe"
    ${If} $mwOldDetected == "1"
    ${AndIf} $mwRemovalConsent == "no"
      ClearErrors
      ExecWait '"$PLUGINSDIR\MWSetupUI.exe" remove ${VERSION} $mwHasData $mwOldDetected' $mwConsentResult
      ${If} ${Errors}
        SetErrorLevel 1
        Quit
      ${EndIf}
      ${If} $mwConsentResult == 10
        StrCpy $mwRemovalConsent "yes"
      ${ElseIf} $mwConsentResult == 11
        StrCpy $mwRemovalConsent "keep"
      ${Else}
        SetErrorLevel 1
        Quit
      ${EndIf}
      StrCpy $mwAllowRecovery "yes"
    ${EndIf}
    ${If} $mwMigrationChoice == ""
      ClearErrors
      ExecWait '"$PLUGINSDIR\MWSetupUI.exe" migrate ${VERSION} $mwHasData $mwOldDetected' $mwConsentResult
      ${If} ${Errors}
        SetErrorLevel 1
        Quit
      ${EndIf}
      ${If} $mwConsentResult == 10
        StrCpy $mwMigrationChoice "reuse"
      ${ElseIf} $mwConsentResult == 11
        StrCpy $mwMigrationChoice "fresh"
      ${Else}
        SetErrorLevel 1
        Quit
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ; Nothing is copied until both decisions have been made. Personal files and
  ; unrelated application data are never removed by the installer.
  !insertmacro MWBackupFile "$APPDATA\My Watch\my-watch-data.json" primary
  !insertmacro MWBackupFile "$APPDATA\mi-wach\my-watch-data.json" legacy
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
FunctionEnd
!macroend

!macro customInit
  StrCpy $mwMigrationChoice ""
  StrCpy $mwHasData "0"
  StrCpy $mwOldDetected "0"
  StrCpy $mwRemovalConsent "no"
  StrCpy $mwAllowRecovery "no"
  StrCpy $mwRecovered "no"
  StrCpy $mwRecoveryUserDir ""
  StrCpy $mwRecoveryMachineDir ""
  StrCpy $mwRecoveryExtraDir ""
  ReadRegStr $mwUserDir HKCU "${INSTALL_REGISTRY_KEY}" "InstallLocation"
  ReadRegStr $mwMachineDir HKLM "${INSTALL_REGISTRY_KEY}" "InstallLocation"
  ReadRegStr $mwUserUninstall HKCU "${UNINSTALL_REGISTRY_KEY}" "UninstallString"
  ReadRegStr $mwMachineUninstall HKLM "${UNINSTALL_REGISTRY_KEY}" "UninstallString"
  ${If} $mwUserDir != ""
  ${OrIf} $mwMachineDir != ""
  ${OrIf} $mwUserUninstall != ""
  ${OrIf} $mwMachineUninstall != ""
    StrCpy $mwOldDetected "1"
  ${EndIf}
  SetShellVarContext current
  ${If} ${FileExists} "$APPDATA\My Watch\my-watch-data.json"
  ${OrIf} ${FileExists} "$APPDATA\mi-wach\my-watch-data.json"
    StrCpy $mwHasData "1"
  ${EndIf}
  ${If} $mwOldDetected == "1"
  ${OrIf} $mwHasData == "1"
    Call MWAskConsents
  ${EndIf}
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
!macroend

!macro MWCleanupFolder FOLDER TAG
  ${If} "${FOLDER}" != ""
    ClearErrors
    ExecWait '"$PLUGINSDIR\MWCleanup.exe" "${FOLDER}" "$INSTDIR" "$APPDATA\My Watch Setup\cleanup-${TAG}.txt"' $mwCleanupResult
    ${If} ${Errors}
    ${OrIf} $mwCleanupResult != 0
      StrCpy $mwCleanupFailed "yes"
    ${EndIf}
  ${EndIf}
!macroend

; Save the decision only after extraction and registration succeeded.
!macro customInstall
  ${If} $mwMigrationChoice != ""
    SetShellVarContext current
    ClearErrors
    CreateDirectory "$APPDATA\My Watch Setup"
    FileOpen $R1 "$APPDATA\My Watch Setup\migration-choice.txt" w
    IfErrors mw_marker_failed
    FileWrite $R1 "$mwMigrationChoice"
    IfErrors mw_marker_close_failed
    FileClose $R1
    Goto mw_marker_done
    mw_marker_close_failed:
      FileClose $R1
      Delete "$APPDATA\My Watch Setup\migration-choice.txt"
    mw_marker_failed:
      MessageBox MB_OK|MB_ICONEXCLAMATION "Нову програму встановлено, але не вдалося записати вибір перенесення даних. Старі дані залишено без змін." /SD IDOK
    mw_marker_done:
    ${If} $installMode == "all"
      SetShellVarContext all
    ${EndIf}
  ${EndIf}
  ${If} $mwRecovered == "yes"
    SetShellVarContext current
    CreateDirectory "$APPDATA\My Watch Setup"
    StrCpy $mwCleanupFailed "no"
    ${If} $mwRemovalConsent == "yes"
      InitPluginsDir
      File "/oname=$PLUGINSDIR\MWCleanup.exe" "${BUILD_RESOURCES_DIR}\generated\Cleanup.exe"
      !insertmacro MWCleanupFolder "$mwRecoveryUserDir" user
      ${If} $mwRecoveryMachineDir != $mwRecoveryUserDir
        !insertmacro MWCleanupFolder "$mwRecoveryMachineDir" machine
      ${EndIf}
      ${If} $mwRecoveryExtraDir != $mwRecoveryUserDir
      ${AndIf} $mwRecoveryExtraDir != $mwRecoveryMachineDir
        !insertmacro MWCleanupFolder "$mwRecoveryExtraDir" extra
      ${EndIf}
      ${If} $mwRecoveryUserDir == ""
      ${AndIf} $mwRecoveryMachineDir == ""
      ${AndIf} $mwRecoveryExtraDir == ""
        StrCpy $mwCleanupFailed "yes"
      ${EndIf}
    ${EndIf}
    ClearErrors
    FileOpen $R1 "$APPDATA\My Watch Setup\recovery-previous.txt" w
    ${IfNot} ${Errors}
      FileWrite $R1 "New install: $INSTDIR$\r$\nPrevious user install: $mwRecoveryUserDir$\r$\nPrevious machine install: $mwRecoveryMachineDir$\r$\nOther old folder: $mwRecoveryExtraDir$\r$\nRemoval consent: $mwRemovalConsent$\r$\nCleanup failed: $mwCleanupFailed$\r$\nDo not run an old uninstaller."
      FileClose $R1
    ${EndIf}
    ${If} $mwRemovalConsent == "yes"
      ${If} $mwCleanupFailed == "yes"
        MessageBox MB_OK|MB_ICONEXCLAMATION "Нову версію встановлено: $INSTDIR$\r$\nНе всі старі файли вдалося видалити. Можливо, їх заблоковано або папка небезпечна. Діагностика: $APPDATA\My Watch Setup\cleanup-*.txt. Відкривайте новий ярлик; не запускайте старі деінсталятори." /SD IDOK
      ${Else}
        MessageBox MB_OK|MB_ICONINFORMATION "Нову версію встановлено: $INSTDIR$\r$\nВідомі програмні файли старої версії видалено. Особисті файли та дані збережено." /SD IDOK
      ${EndIf}
    ${Else}
      MessageBox MB_OK|MB_ICONINFORMATION "My Watch встановлено в окрему папку: $INSTDIR$\r$\nЗа вашим вибором старі файли залишено. Відкривайте новий ярлик. Не запускайте старі деінсталятори." /SD IDOK
    ${EndIf}
    ${If} $installMode == "all"
      SetShellVarContext all
    ${EndIf}
  ${EndIf}
!macroend
!endif
