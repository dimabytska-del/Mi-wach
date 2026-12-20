; My Watch: diagnose registered installs, ask separately about data and removal.
; Backup first, stage new files, then selectively clean up before registration.
; Native process enumeration: no localized tasklist text and no forced termination.
; Expanded in both the installer and the newly generated uninstaller.
!macro MWCheckRunning
  InitPluginsDir
  ${IfNot} ${FileExists} "$PLUGINSDIR\MWProcessCheck.exe"
    File "/oname=$PLUGINSDIR\MWProcessCheck.exe" "${BUILD_RESOURCES_DIR}\generated\SetupUI.exe"
  ${EndIf}
  ${Do}
    ClearErrors
    ExecWait '"$PLUGINSDIR\MWProcessCheck.exe" --running' $R0
    ${If} ${Errors}
      StrCpy $R0 12
    ${EndIf}
    ${If} $R0 == 11
      ${ExitDo}
    ${ElseIf} $R0 == 10
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "My Watch ще працює. Збережіть проєкт. Біля годинника Windows відкрийте приховані значки, натисніть правою кнопкою My Watch та оберіть «Вийти повністю». Після виходу натисніть Повторити. Інсталятор не завершує програму примусово." /SD IDCANCEL IDRETRY +3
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
Var mwProgressPath
Var mwBackupSource
Var mwBackupHash
Var mwRemainsPolicy
Var mwRestoreFailed
Var mwStaged
Var mwShortcutChoice
Var mwDesktop
Var mwStartMenu
Var mwPinHelp

!macro MWTrace TEXT
  Push $R9
  ClearErrors
  FileOpen $R9 "$TEMP\my-watch-setup-debug.txt" a
  ${IfNot} ${Errors}
    FileSeek $R9 0 END
    FileWrite $R9 "${TEXT}$\r$\n"
    FileClose $R9
  ${EndIf}
  Pop $R9
  ClearErrors
!macroend

!macro MWBackupFile SOURCE TAG
  !insertmacro MWTrace "backup-${TAG}-start"
  ${If} ${FileExists} "${SOURCE}"
    ClearErrors
    CreateDirectory "$APPDATA\My Watch Backups"
    GetTempFileName $R1 "$APPDATA\My Watch Backups"
    IfErrors mw_backup_fail_${TAG}
    Delete "$R1"
    ClearErrors
    CreateDirectory "$R1"
    IfErrors mw_backup_fail_${TAG}
    !insertmacro MWTrace "backup-${TAG}-copy"
    CopyFiles /SILENT "${SOURCE}" "$R1"
    IfErrors mw_backup_fail_${TAG}
    IfFileExists "$R1\my-watch-data.json" 0 mw_backup_fail_${TAG}
    !insertmacro MWTrace "backup-${TAG}-hash"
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
      !insertmacro MWTrace "backup-${TAG}-verified"
      DetailPrint "Резервна копія: $R1"
    ${If} $mwBackupSource == ""
      StrCpy $mwBackupSource "$R1\my-watch-data.json"
      StrCpy $mwBackupHash $R3
    ${EndIf}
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
  ; Backup is performed only after the user starts the actual installation.
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
FunctionEnd
!macroend

!macro customInit
  !insertmacro MWTrace "customInit-start"
  StrCpy $mwBackupSource ""
  StrCpy $mwBackupHash ""
  StrCpy $mwRestoreFailed "no"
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
    !insertmacro MWTrace "customInit-consents"
    Call MWAskConsents
    !insertmacro MWTrace "customInit-consents-complete"
  ${EndIf}
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
!macroend

!macro MWStage STEP STATE TEXT
  DetailPrint "${TEXT}"
  ClearErrors
  FileOpen $R8 "$mwProgressPath" a
  ${IfNot} ${Errors}
    FileSeek $R8 0 END
    FileWrite $R8 "${STEP}|${STATE}$\r$\n"
    FileClose $R8
  ${EndIf}
  ClearErrors
!macroend

!macro MWAskShortcuts
  !insertmacro MWTrace "shortcuts-ask"
  StrCpy $mwDesktop "no"
  StrCpy $mwStartMenu "no"
  StrCpy $mwPinHelp "no"
  ${If} ${Silent}
    ; Existing silent automation retains both shortcuts unless explicit options.
    StrCpy $mwShortcutChoice "both"
    ${GetParameters} $R5
    ClearErrors
    ${GetOptions} $R5 "/MWSHORTCUTS=" $R6
    ${IfNot} ${Errors}
      StrCpy $mwShortcutChoice $R6
    ${EndIf}
    ${If} $mwShortcutChoice == "both"
      StrCpy $mwDesktop "yes"
      StrCpy $mwStartMenu "yes"
    ${ElseIf} $mwShortcutChoice == "desktop"
      StrCpy $mwDesktop "yes"
    ${ElseIf} $mwShortcutChoice == "start"
      StrCpy $mwStartMenu "yes"
    ${ElseIf} $mwShortcutChoice != "none"
      SetErrorLevel 1
      Quit
    ${EndIf}
  ${Else}
    ClearErrors
    ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --shortcuts "$mwRecoveryBase" $mwStaged $mwRemovalConsent' $mwConsentResult
    ${If} ${Errors}
    ${OrIf} $mwConsentResult < 20
    ${OrIf} $mwConsentResult > 27
      SetErrorLevel 1
      Quit
    ${EndIf}
    IntOp $R6 $mwConsentResult - 20
    IntOp $R7 $R6 & 1
    ${If} $R7 == 1
      StrCpy $mwDesktop "yes"
    ${EndIf}
    IntOp $R7 $R6 & 2
    ${If} $R7 == 2
      StrCpy $mwStartMenu "yes"
    ${EndIf}
    IntOp $R7 $R6 & 4
    ${If} $R7 == 4
      StrCpy $mwPinHelp "yes"
    ${EndIf}
  ${EndIf}
  ClearErrors
!macroend

!macro MWApplyShortcuts
  !insertmacro MWTrace "shortcuts-apply"
  ${If} $mwStartMenu == "yes"
    !insertmacro addStartMenuLink $keepShortcuts
  ${ElseIf} $mwRemovalConsent == "yes"
    ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --remove-stale-link "$oldStartMenuLink" "$mwRecoveryUserDir" "$mwRecoveryMachineDir" "$mwRecoveryExtraDir"' $R8
    ClearErrors
  ${EndIf}
  ${If} $mwDesktop == "yes"
    !insertmacro addDesktopLink $keepShortcuts
  ${ElseIf} $mwRemovalConsent == "yes"
    ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --remove-stale-link "$oldDesktopLink" "$mwRecoveryUserDir" "$mwRecoveryMachineDir" "$mwRecoveryExtraDir"' $R8
    ClearErrors
  ${EndIf}
  StrCpy $launchLink "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
!macroend

!macro MWPrepareInstallation
  !insertmacro MWAskShortcuts
  !insertmacro MWTrace "shortcuts-choice-complete"
  SetDetailsPrint both
  SetDetailsView show
  InitPluginsDir
  StrCpy $mwProgressPath "$PLUGINSDIR\installation-progress.txt"
  Delete "$mwProgressPath"
  !insertmacro MWStage backup active "Копіювання даних у резервну папку..."
  ${IfNot} ${Silent}
    ${IfNot} ${FileExists} "$PLUGINSDIR\MWSetupUI.exe"
      File "/oname=$PLUGINSDIR\MWSetupUI.exe" "${BUILD_RESOURCES_DIR}\generated\SetupUI.exe"
    ${EndIf}
    System::Call 'kernel32::GetCurrentProcessId() i .r9'
    Exec '"$PLUGINSDIR\MWSetupUI.exe" --progress "$mwProgressPath" $9 ${VERSION}'
    ClearErrors
  ${EndIf}
  SetShellVarContext current
  !insertmacro MWCheckRunning
  !insertmacro MWBackupFile "$APPDATA\My Watch\my-watch-data.json" primary
  !insertmacro MWBackupFile "$APPDATA\mi-wach\my-watch-data.json" legacy
  ${If} $mwBackupSource == ""
    !insertmacro MWStage backup skip "Збережених даних для копіювання не знайдено."
  ${Else}
    !insertmacro MWStage backup done "Дані скопійовано в резервну папку та перевірено."
  ${EndIf}
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
  !insertmacro MWStage prepare active "Підготовка нових файлів у безпечній папці..."
!macroend

!macro MWCleanupFolder FOLDER TAG
  ${If} "${FOLDER}" != ""
    ClearErrors
    ExecWait '"$PLUGINSDIR\MWCleanup.exe" "${FOLDER}" "$INSTDIR" "$APPDATA\My Watch Setup\cleanup-${TAG}.txt" "$mwProgressPath" $mwRemainsPolicy "$PLUGINSDIR\MWSetupUI.exe"' $mwCleanupResult
    ${If} ${Errors}
    ${OrIf} $mwCleanupResult != 0
      StrCpy $mwCleanupFailed "yes"
    ${EndIf}
  ${EndIf}
!macroend

; New executable and app.asar are already staged; finish registration only
; after the user-approved cleanup. Never use an old uninstaller.
!macro MWBeforeRegistration
  !insertmacro MWTrace "before-registration"
  !insertmacro MWStage prepare done "Нові файли підготовлено."
  StrCpy $mwCleanupFailed "no"
  ${If} $mwRecovered == "yes"
  ${AndIf} $mwRemovalConsent == "yes"
    SetShellVarContext current
    CreateDirectory "$APPDATA\My Watch Setup"
    !insertmacro MWStage remove active "Видалення старої версії..."
    !insertmacro MWCheckRunning
    StrCpy $mwRemainsPolicy "ask"
    ${If} ${Silent}
      StrCpy $mwRemainsPolicy "keep"
      ${GetParameters} $R5
      ClearErrors
      ${GetOptions} $R5 "/MWREMOVEREMAINS" $R6
      ${IfNot} ${Errors}
        StrCpy $mwRemainsPolicy "retry"
      ${EndIf}
    ${EndIf}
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
    !insertmacro MWStage remove done "Видалення відомих програмних файлів завершено."
    !insertmacro MWStage scan done "Перевірка залишків завершена."
    ${If} $mwCleanupFailed == "yes"
      !insertmacro MWStage remains warn "Деякі старі файли залишилися. Нову версію завершимо в окремій папці."
    ${EndIf}
    ${If} $installMode == "all"
      SetShellVarContext all
    ${EndIf}
  ${Else}
    !insertmacro MWStage remove skip "Видалення старої версії пропущено."
    !insertmacro MWStage scan skip "Перевірку залишків пропущено."
    !insertmacro MWStage remains skip "Видалення залишків пропущено."
  ${EndIf}
  ${If} $mwStaged == "yes"
  ${AndIf} $mwRemovalConsent == "yes"
  ${AndIf} $mwCleanupFailed == "no"
    ; Old directory or parent must be empty and not a reparse point before moving.
    ClearErrors
    ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --vacate-folder "$mwRecoveryBase"' $mwConsentResult
    ${IfNot} ${Errors}
    ${AndIf} $mwConsentResult == 0
    ${AndIfNot} ${FileExists} "$mwRecoveryBase"
    ${AndIfNot} ${FileExists} "$mwRecoveryBase\*.*"
      SetOutPath "$TEMP"
      ClearErrors
      Rename "$INSTDIR" "$mwRecoveryBase"
      ${IfNot} ${Errors}
        StrCpy $INSTDIR "$mwRecoveryBase"
        StrCpy $appExe "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
        StrCpy $mwStaged "no"
      ${EndIf}
      ClearErrors
      SetOutPath "$INSTDIR"
    ${EndIf}
  ${EndIf}
  !insertmacro MWStage install active "Встановлення нової версії: реєстрація та вибрані ярлики..."
!macroend

; Transfer real saved data from the verified backup into the user's app data
; before the finish page. Never overwrite an unexpected different data file.
!macro MWRestoreData
  ${If} $mwMigrationChoice == "reuse"
  ${AndIf} $mwBackupSource != ""
    !insertmacro MWStage restore active "Перенесення даних із резервної папки..."
    ${StdUtils.HashFile} $R2 "SHA2-512" "$mwBackupSource"
    ${If} $R2 != $mwBackupHash
      Goto mw_restore_error
    ${EndIf}
    ${If} ${FileExists} "$APPDATA\My Watch\my-watch-data.json"
      ${StdUtils.HashFile} $R2 "SHA2-512" "$APPDATA\My Watch\my-watch-data.json"
      ${If} $R2 != $mwBackupHash
        Goto mw_restore_error
      ${EndIf}
    ${Else}
      ClearErrors
      CreateDirectory "$APPDATA\My Watch"
      CopyFiles /SILENT "$mwBackupSource" "$APPDATA\My Watch"
      IfErrors mw_restore_error
      ${StdUtils.HashFile} $R2 "SHA2-512" "$APPDATA\My Watch\my-watch-data.json"
      ${If} $R2 != $mwBackupHash
        Goto mw_restore_error
      ${EndIf}
    ${EndIf}
    !insertmacro MWStage restore done "Дані для нової версії перенесено та перевірено."
    Goto mw_restore_done
    mw_restore_error:
      StrCpy $mwRestoreFailed "yes"
      !insertmacro MWStage restore warn "Не вдалося перевірити перенесення: резервна копія збережена."
    mw_restore_done:
  ${Else}
    !insertmacro MWStage restore skip "Перенесення даних пропущено за вибором або даних немає."
  ${EndIf}
!macroend

; Registration succeeded. Persist the migration decision, report and log.
!macro customInstall
  !insertmacro MWTrace "custom-install"
  !insertmacro MWStage install done "Нова версія встановлена, вибір ярликів застосовано."
  SetShellVarContext current
  CreateDirectory "$APPDATA\My Watch Setup"
  !insertmacro MWRestoreData
  ${If} $mwMigrationChoice != ""
  ${AndIf} $mwRestoreFailed != "yes"
    ClearErrors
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
      StrCpy $mwRestoreFailed "yes"
      !insertmacro MWStage restore warn "Не вдалося записати вибір перенесення."
    mw_marker_done:
  ${EndIf}
  ${If} $mwRecovered == "yes"
    ClearErrors
    FileOpen $R1 "$APPDATA\My Watch Setup\recovery-previous.txt" w
    ${IfNot} ${Errors}
      FileWrite $R1 "New install: $INSTDIR$\r$\nPrevious user install: $mwRecoveryUserDir$\r$\nPrevious machine install: $mwRecoveryMachineDir$\r$\nOther old folder: $mwRecoveryExtraDir$\r$\nRemoval consent: $mwRemovalConsent$\r$\nCleanup failed: $mwCleanupFailed$\r$\nDo not run an old uninstaller."
      FileClose $R1
    ${EndIf}
  ${EndIf}
  ClearErrors
  FileOpen $R1 "$APPDATA\My Watch Setup\shortcut-choice.txt" w
  ${IfNot} ${Errors}
    FileWrite $R1 "Desktop: $mwDesktop$\r$\nStart menu: $mwStartMenu$\r$\nInstall path: $INSTDIR"
    FileClose $R1
  ${EndIf}
  !insertmacro MWStage finish done "Встановлення завершено."
  CopyFiles /SILENT "$mwProgressPath" "$APPDATA\My Watch Setup"
  ClearErrors
  ${If} $mwRestoreFailed == "yes"
    MessageBox MB_OK|MB_ICONEXCLAMATION "Нову версію встановлено, але перенесення даних не завершено. Резервна копія збережена у My Watch Backups." /SD IDOK
  ${EndIf}
  ${If} $mwRecovered == "yes"
  ${AndIf} $mwCleanupFailed == "yes"
    MessageBox MB_OK|MB_ICONEXCLAMATION "Нову версію встановлено: $INSTDIR$\r$\nДеякі старі файли залишилися. Діагностика: $APPDATA\My Watch Setup\cleanup-*.txt. Відкривайте новий ярлик; не запускайте старі деінсталятори." /SD IDOK
  ${EndIf}
  ${If} $mwStaged == "yes"
  ${AndIfNot} ${Silent}
    MessageBox MB_OK|MB_ICONINFORMATION "Обрана папка залишилася зайнятою або її не можна було безпечно замінити. My Watch встановлено в: $INSTDIR. Ваші файли збережено."
  ${EndIf}
  ${If} $mwPinHelp == "yes"
    ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --pin-help' $R8
    ClearErrors
  ${EndIf}
  ${If} $installMode == "all"
    SetShellVarContext all
  ${EndIf}
!macroend
!endif
