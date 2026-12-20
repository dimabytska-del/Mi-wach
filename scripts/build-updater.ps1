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

$cleanup = Join-Path $outputDir 'Cleanup.exe'
& $compiler '/nologo' '/target:winexe' '/platform:anycpu' "/out:$cleanup" (Join-Path $PSScriptRoot 'Cleanup.cs')
if ($LASTEXITCODE -ne 0 -or !(Test-Path $cleanup)) { throw 'Cleanup.exe compilation failed.' }

# Never execute an old deinstaller. Install separately, then remove only
# recognized program files after successful install and explicit consent.
$template = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\include\installUtil.nsh'
$source = [IO.File]::ReadAllText($template).Replace("`r`n", "`n")
$replacement = @'
; MY_WATCH_RECOVERY_V3
Function MWRecoverInstall
  ${If} $mwAllowRecovery != "yes"
    ${If} ${Silent}
      SetErrorLevel 2
      Quit
    ${EndIf}
    MessageBox MB_YESNOCANCEL|MB_ICONEXCLAMATION|MB_DEFBUTTON2 "$mwRecoveryReason$\r$\nСтара папка: $mwRecoveryOldDir$\r$\nТак — встановити нову версію та видалити відомі програмні файли старої після успішного встановлення. Ні — зберегти старі файли. Скасувати — припинити." IDYES mw_recover_remove IDNO mw_recover_keep
    SetErrorLevel 2
    Quit
    mw_recover_remove:
      StrCpy $mwRemovalConsent "yes"
      Goto mw_recover_choice
    mw_recover_keep:
      StrCpy $mwRemovalConsent "keep"
    mw_recover_choice:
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
  StrCpy $mwRecoveryReason "Знайдено стару інсталяцію My Watch."
  Call MWRecoverInstall
FunctionEnd
'@
if (!$source.Contains('MY_WATCH_RECOVERY_V3')) {
    $regex = [regex]'(?s)(?:; MY_WATCH_RECOVERY_V2\nFunction MWRecoverInstall\n.*?\nFunctionEnd\n\n)?Function uninstallOldVersion\n.*?\nFunctionEnd'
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
; MY_WATCH_RECOVERY_DESTINATION_V3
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
if (!$source.Contains('MY_WATCH_RECOVERY_DESTINATION_V3')) {
    if (!$source.Contains($original)) { throw 'Unexpected NSIS install section.' }
    if ($source.Contains('MY_WATCH_RECOVERY_DESTINATION_V2')) {
        $old = [regex]'(?s); MY_WATCH_RECOVERY_DESTINATION_V2.*?SetOutPath \$INSTDIR'
        $source = $old.Replace($source, [System.Text.RegularExpressions.MatchEvaluator]{param($m) $replacement.Replace("`r`n", "`n")})
    } else {
        $source = $source.Replace($original, $replacement.Replace("`r`n", "`n"))
    }
    [IO.File]::WriteAllText($section, $source, (New-Object System.Text.UTF8Encoding($true)))
}
