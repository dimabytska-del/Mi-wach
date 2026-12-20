$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path $compiler)) { $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (!(Test-Path $compiler)) { throw 'Windows .NET Framework C# compiler not found.' }
$source = (Resolve-Path (Join-Path $PSScriptRoot 'Update.cs')).Path
$icon = (Resolve-Path (Join-Path $root 'build\icon.ico')).Path
$outputDir = Join-Path $root 'build\generated'
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$output = Join-Path $outputDir 'Update.exe'
& $compiler '/nologo' '/target:winexe' '/platform:anycpu' '/reference:System.Windows.Forms.dll' "/win32icon:$icon" "/out:$output" $source
if ($LASTEXITCODE -ne 0 -or !(Test-Path $output)) { throw 'Update.exe compilation failed.' }

# electron-builder 25.1.8: avoid invoking an unavailable or unrecognized old
# uninstaller. A verified compatible installation can use our repaired one.
# Otherwise keep remaining old files and switch to a new directory with consent.
$template = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\include\installUtil.nsh'
$source = [IO.File]::ReadAllText($template).Replace("`r`n", "`n")
$replacement = @'
; MY_WATCH_RECOVERY_V2
Function MWRecoverInstall
  ${If} $mwAllowRecovery != "yes"
    ${If} ${Silent}
      SetErrorLevel 2
      Quit
    ${EndIf}
    MessageBox MB_YESNO|MB_ICONEXCLAMATION|MB_DEFBUTTON2 "$mwRecoveryReason$\r$\nСтара папка: $mwRecoveryOldDir$\r$\nВстановити My Watch ${VERSION} в нову окрему папку, залишивши старі файли, що збереглися, та замінивши реєстрацію і ярлики вибраного типу інсталяції? Стара версія може заважати новій. Не запускайте старий деінсталятор. Так — відновлення; Ні — скасувати." IDYES +3
    SetErrorLevel 2
    Quit
    StrCpy $mwAllowRecovery "yes"
  ${EndIf}
  !insertmacro MWCheckRunning
  ${If} $mwRecoveryScope == "machine"
    StrCpy $mwRecoveryMachineDir $mwRecoveryOldDir
  ${ElseIf} $mwRecoveryScope == "user"
    StrCpy $mwRecoveryUserDir $mwRecoveryOldDir
  ${Else}
    StrCpy $mwRecoveryExtraDir $mwRecoveryOldDir
  ${EndIf}
  ${If} $mwRecovered != "yes"
    GetFullPathName $mwRecoveryBase "$INSTDIR"
    StrCpy $mwRecoveryCount 0
    ${Do}
      StrCpy $mwRecoveryTarget "$mwRecoveryBase - ${VERSION}"
      ${If} $mwRecoveryCount != 0
        StrCpy $mwRecoveryTarget "$mwRecoveryTarget-$mwRecoveryCount"
      ${EndIf}
      ${IfNot} ${FileExists} "$mwRecoveryTarget"
      ${AndIfNot} ${FileExists} "$mwRecoveryTarget\*.*"
        ${ExitDo}
      ${EndIf}
      IntOp $mwRecoveryCount $mwRecoveryCount + 1
      ${If} $mwRecoveryCount > 100
        Goto mw_recovery_unsafe
      ${EndIf}
    ${Loop}
    ; Never place the recovered app inside either registered old directory.
    StrCpy $R1 ""
    StrCpy $R2 ""
    StrCpy $R3 ""
    ${If} $mwUserDir != ""
      GetFullPathName $R1 "$mwUserDir"
    ${EndIf}
    ${If} $mwMachineDir != ""
      GetFullPathName $R2 "$mwMachineDir"
    ${EndIf}
    ${If} $mwRecoveryOldDir != ""
      GetFullPathName $R3 "$mwRecoveryOldDir"
    ${EndIf}
    StrCpy $R4 $mwRecoveryTarget
    ${Do}
      ${If} $R4 == ""
        ${ExitDo}
      ${EndIf}
      ${If} $R4 == $R1
      ${OrIf} $R4 == $R2
      ${OrIf} $R4 == $R3
        Goto mw_recovery_unsafe
      ${EndIf}
      ${GetParent} "$R4" $R5
      ${If} $R5 == $R4
        ${ExitDo}
      ${EndIf}
      StrCpy $R4 $R5
    ${Loop}
    StrCpy $INSTDIR $mwRecoveryTarget
    StrCpy $mwRecovered "yes"
    DetailPrint "Separate recovery install: $INSTDIR"
  ${EndIf}
  StrCpy $R0 0
  ClearErrors
  Return
  mw_recovery_unsafe:
    MessageBox MB_OK|MB_ICONSTOP "Не вдалося вибрати окрему безпечну папку. Запустіть інсталятор ще раз та оберіть нову папку поза старою інсталяцією, на потрібному диску." /SD IDOK
    SetErrorLevel 2
    Quit
FunctionEnd

Function uninstallOldVersion
  Var /GLOBAL uninstallerFileName
  Var /GLOBAL uninstallerFileNameTemp
  Var /GLOBAL installationDir
  Var /GLOBAL uninstallString
  Var /GLOBAL rootKey
  Exch $rootKey
  ClearErrors
  StrCpy $R0 0
  !insertmacro readReg $installationDir "$rootKey" "${INSTALL_REGISTRY_KEY}" InstallLocation
  !insertmacro readReg $uninstallString "$rootKey" "${UNINSTALL_REGISTRY_KEY}" UninstallString
  ${If} $uninstallString == ""
    !ifdef UNINSTALL_REGISTRY_KEY_2
      !insertmacro readReg $uninstallString "$rootKey" "${UNINSTALL_REGISTRY_KEY_2}" UninstallString
    !endif
  ${EndIf}
  ${If} $installationDir == ""
  ${AndIf} $uninstallString == ""
    StrCpy $R0 0
    ClearErrors
    Return
  ${EndIf}
  !insertmacro GetInQuotes $uninstallerFileName "$uninstallString"
  StrCpy $mwRecoveryOldDir $installationDir
  ${If} $mwRecoveryOldDir == ""
  ${AndIf} $uninstallerFileName != ""
    Push $uninstallerFileName
    Call GetFileParent
    Pop $mwRecoveryOldDir
  ${EndIf}
  ${If} $rootKey == "HKEY_CURRENT_USER"
  ${OrIf} $installMode == "CurrentUser"
    StrCpy $mwRecoveryScope "user"
    StrCpy $0 "/currentuser"
  ${Else}
    StrCpy $mwRecoveryScope "machine"
    StrCpy $0 "/allusers"
  ${EndIf}
  ${If} $mwRemovalConsent == "keep"
    StrCpy $mwRecoveryReason "Обрано збереження старої папки."
    Call MWRecoverInstall
    Return
  ${EndIf}
  ${If} $mwRemovalConsent != "yes"
    StrCpy $mwRecoveryReason "Знайдено стару реєстрацію, яку не можна видалити без згоди."
    Call MWRecoverInstall
    Return
  ${EndIf}
  ; A missing path, incomplete app, unknown version or mismatched uninstaller
  ; path is not a safe target for recursive deletion. Recover without deletion.
  !insertmacro readReg $R4 "$rootKey" "${UNINSTALL_REGISTRY_KEY}" DisplayVersion
  ${If} $R4 == "1.1.0"
  ${OrIf} $R4 == "1.2.0"
  ${OrIf} $R4 == "1.2.1"
  ${OrIf} $R4 == "1.2.2"
  ${OrIf} $R4 == "1.2.3"
    ${If} $installationDir != ""
    ${AndIf} $uninstallerFileName == "$installationDir\${UNINSTALL_FILENAME}"
    ${AndIf} ${FileExists} "$installationDir\${APP_EXECUTABLE_FILENAME}"
    ${AndIf} ${FileExists} "$installationDir\resources\app.asar"
      ${GetParent} "$installationDir" $R5
      ${If} $R5 != ""
        DetailPrint "Using repaired My Watch uninstaller for version $R4"
        File "/oname=$PLUGINSDIR\old-uninstaller.exe" "${UNINSTALLER_OUT_FILE}"
        StrCpy $uninstallerFileNameTemp "$PLUGINSDIR\old-uninstaller.exe"
        ClearErrors
        ExecWait '"$uninstallerFileNameTemp" /S /KEEP_APP_DATA $0 --updated _?=$installationDir' $R0
        ${IfNot} ${Errors}
          ${If} $R0 == 0
            ClearErrors
            Return
          ${EndIf}
        ${EndIf}
        StrCpy $mwRecoveryReason "Не вдалося завершити видалення старої версії (код $R0)."
        Call MWRecoverInstall
        Return
      ${EndIf}
    ${EndIf}
  ${EndIf}
  StrCpy $mwRecoveryReason "Не вдалося безпечно запустити старий деінсталятор: стара інсталяція неповна або її запис пошкоджений чи невідомий."
  Call MWRecoverInstall
FunctionEnd
'@
if (!$source.Contains('MY_WATCH_RECOVERY_V2')) {
    $regex = [regex]'(?s)Function uninstallOldVersion\n.*?\nFunctionEnd'
    if ($regex.Matches($source).Count -ne 1) { throw 'Unexpected NSIS uninstall function.' }
    $replacement = $replacement.Replace("`r`n", "`n")
    $source = $regex.Replace($source, [System.Text.RegularExpressions.MatchEvaluator]{param($m) $replacement}, 1)
    [IO.File]::WriteAllText($template, $source, (New-Object System.Text.UTF8Encoding($true)))
}
# The builder captures appExe before uninstall. A recovery changes INSTDIR,
# therefore regenerate the app path and shortcuts and refuse to overwrite
# any surviving recognizable application files in the requested destination.
$section = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\installSection.nsh'
$source = [IO.File]::ReadAllText($section).Replace("`r`n", "`n")
$original = 'SetOutPath $INSTDIR'
$replacement = @'
; MY_WATCH_RECOVERY_DESTINATION_V2
${If} ${FileExists} "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
${OrIf} ${FileExists} "$INSTDIR\resources\app.asar"
${OrIf} ${FileExists} "$INSTDIR\uninstallerIcon.ico"
${OrIf} ${FileExists} "$INSTDIR\${UNINSTALL_FILENAME}"
  StrCpy $mwRecoveryOldDir $INSTDIR
  StrCpy $mwRecoveryScope "other"
  StrCpy $mwRecoveryReason "У вибраній папці залишилися старі файли My Watch. Щоб не перезаписувати їх, потрібна окрема папка."
  Call MWRecoverInstall
${EndIf}
${If} $mwRecovered == "yes"
  StrCpy $appExe "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
  StrCpy $keepShortcuts "false"
${EndIf}
SetOutPath $INSTDIR
'@
if (!$source.Contains('MY_WATCH_RECOVERY_DESTINATION_V2')) {
    if (!$source.Contains($original)) { throw 'Unexpected NSIS install section.' }
    $source = $source.Replace($original, $replacement.Replace("`r`n", "`n"))
    [IO.File]::WriteAllText($section, $source, (New-Object System.Text.UTF8Encoding($true)))
}
