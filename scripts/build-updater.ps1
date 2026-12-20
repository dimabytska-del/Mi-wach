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

# Branded native consent windows and NSIS artwork, generated from the existing logo.
$setupUI = Join-Path $outputDir 'SetupUI.exe'
$logo = (Resolve-Path (Join-Path $root 'build\icon.png')).Path
& $compiler '/nologo' '/target:winexe' '/platform:anycpu' '/reference:System.Windows.Forms.dll' '/reference:System.Drawing.dll' "/win32icon:$icon" "/resource:$logo,NovaWatchLogo" "/out:$setupUI" (Join-Path $PSScriptRoot 'SetupUI.cs')
if ($LASTEXITCODE -ne 0 -or !(Test-Path $setupUI)) { throw 'SetupUI.exe compilation failed.' }
$art = Start-Process -FilePath $setupUI -ArgumentList ('--art "' + $outputDir + '"') -Wait -PassThru
if ($art.ExitCode -ne 0 -or !(Test-Path (Join-Path $outputDir 'installerHeader.bmp')) -or !(Test-Path (Join-Path $outputDir 'installerSidebar.bmp'))) { throw 'Installer artwork generation failed.' }

# Never execute an old deinstaller. Install separately, then remove only
# recognized program files after successful install and explicit consent.
$template = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\include\installUtil.nsh'
$source = [IO.File]::ReadAllText($template).Replace("`r`n", "`n")
$replacement = @'
; MY_WATCH_RECOVERY_V5
!insertmacro MWDefineConsentFunction
Function MWRecoverInstall
  ${If} $mwAllowRecovery != "yes"
    StrCpy $mwOldDetected "1"
    Call MWAskConsents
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
  Call MWRecoverInstall
FunctionEnd
'@
if (!$source.Contains('MY_WATCH_RECOVERY_V5')) {
    $regex = [regex]'(?s)(?:; MY_WATCH_RECOVERY_V[234]\nFunction MWRecoverInstall\n.*?\nFunctionEnd\n\n)?Function uninstallOldVersion\n.*?\nFunctionEnd'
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
; MY_WATCH_RECOVERY_DESTINATION_V5
${If} ${FileExists} "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
${OrIf} ${FileExists} "$INSTDIR\resources\app.asar"
${OrIf} ${FileExists} "$INSTDIR\uninstallerIcon.ico"
${OrIf} ${FileExists} "$INSTDIR\${UNINSTALL_FILENAME}"
  StrCpy $mwRecoveryOldDir $INSTDIR
  StrCpy $mwRecoveryScope "other"
  Call MWRecoverInstall
${EndIf}
${If} $mwRecovered == "yes"
  StrCpy $appExe "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
  StrCpy $keepShortcuts "false"
${EndIf}
!insertmacro MWPrepareInstallation
SetOutPath $INSTDIR
'@
if (!$source.Contains('MY_WATCH_RECOVERY_DESTINATION_V5')) {
    if (!$source.Contains($original)) { throw 'Unexpected NSIS install section.' }
    if ($source -match 'MY_WATCH_RECOVERY_DESTINATION_V[234]') {
        $old = [regex]'(?s); MY_WATCH_RECOVERY_DESTINATION_V[234].*?SetOutPath \$INSTDIR'
        $source = $old.Replace($source, [System.Text.RegularExpressions.MatchEvaluator]{param($m) $replacement.Replace("`r`n", "`n")})
    } else {
        $source = $source.Replace($original, $replacement.Replace("`r`n", "`n"))
    }
    [IO.File]::WriteAllText($section, $source, (New-Object System.Text.UTF8Encoding($true)))
}

# The package is extracted into the separate final directory first, without
# registering it. Then the old known files are cleaned and the new app is
# registered and data restored. This prevents a failed extraction leaving no app.
$source = [IO.File]::ReadAllText($section).Replace("`r`n", "`n")
$registration = '!insertmacro registryAddInstallInfo'
if (!$source.Contains('!insertmacro MWBeforeRegistration')) {
    if (!$source.Contains($registration)) { throw 'Unexpected NSIS registry hook.' }
    $source = $source.Replace($registration, '!insertmacro MWBeforeRegistration' + "`n" + $registration)
    [IO.File]::WriteAllText($section, $source, (New-Object System.Text.UTF8Encoding($true)))
}
# Make sure all process-check call sites use the verified native check, never
# the electron-builder force-kill fallback (including its legacy dialog).
$running = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\include\allowOnlyOneInstallerInstance.nsh'
$source = [IO.File]::ReadAllText($running).Replace("`r`n", "`n")
$pattern = [regex]'(?s)!macro CHECK_APP_RUNNING\n.*?\n!macroend'
if ($pattern.Matches($source).Count -ne 1) { throw 'Unexpected process-check template.' }
$source = $pattern.Replace($source, '!macro CHECK_APP_RUNNING' + "`n  !insertmacro MWCheckRunning`n!macroend", 1)
[IO.File]::WriteAllText($running, $source, (New-Object System.Text.UTF8Encoding($true)))
