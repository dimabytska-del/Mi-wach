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
; MY_WATCH_RECOVERY_V6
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
  StrCpy $mwRecovered "yes"
  StrCpy $R0 0
  ClearErrors
  Return
FunctionEnd

Function MWChooseDestination
  !insertmacro MWTrace "choose-destination"
  GetFullPathName $mwRecoveryBase "$INSTDIR"
  StrCpy $INSTDIR "$mwRecoveryBase"
  StrCpy $mwStaged "no"
  InitPluginsDir
  File "/oname=$PLUGINSDIR\MWSetupUI.exe" "${BUILD_RESOURCES_DIR}\generated\SetupUI.exe"
  ClearErrors
  ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --path-policy "$INSTDIR" "$mwUserDir" "$mwMachineDir" "$mwRecoveryUserDir" "$mwRecoveryMachineDir" "$mwRecoveryExtraDir"' $mwConsentResult
  ${If} ${Errors}
    Goto mw_recovery_unsafe
  ${EndIf}
  ${If} $mwConsentResult == 0
    !insertmacro MWTrace "choose-destination-exact"
    Return
  ${ElseIf} $mwConsentResult != 1
    Goto mw_recovery_unsafe
  ${EndIf}
  ; Same old directory: extract safely beside it, and return to the exact
  ; requested path after approved cleanup if it is completely vacant.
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
  ClearErrors
  ExecWait '"$PLUGINSDIR\MWSetupUI.exe" --path-policy "$mwRecoveryTarget" "$mwUserDir" "$mwMachineDir" "$mwRecoveryUserDir" "$mwRecoveryMachineDir" "$mwRecoveryExtraDir"' $mwConsentResult
  ${If} ${Errors}
  ${OrIf} $mwConsentResult != 0
    Goto mw_recovery_unsafe
  ${EndIf}
  StrCpy $INSTDIR "$mwRecoveryTarget"
  StrCpy $mwStaged "yes"
  !insertmacro MWTrace "choose-destination-staged"
  Return
  mw_recovery_unsafe:
    MessageBox MB_OK|MB_ICONSTOP "Не вдалося безпечно використати обрану папку: $mwRecoveryBase. Оберіть порожню папку на потрібному диску, яка не містить іншої інсталяції й не є вкладеною в неї." /SD IDOK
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
if (!$source.Contains('MY_WATCH_RECOVERY_V6')) {
    $regex = [regex]'(?s)(?:; MY_WATCH_RECOVERY_V[2345]\n.*?\n)?Function uninstallOldVersion\n.*?\nFunctionEnd'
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
; MY_WATCH_RECOVERY_DESTINATION_V6
${If} ${FileExists} "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
${OrIf} ${FileExists} "$INSTDIR\resources\app.asar"
${OrIf} ${FileExists} "$INSTDIR\uninstallerIcon.ico"
${OrIf} ${FileExists} "$INSTDIR\${UNINSTALL_FILENAME}"
  StrCpy $mwRecoveryOldDir $INSTDIR
  StrCpy $mwRecoveryScope "other"
  Call MWRecoverInstall
${EndIf}
Call MWChooseDestination
StrCpy $appExe "$INSTDIR\${APP_EXECUTABLE_FILENAME}"
StrCpy $keepShortcuts "false"
!insertmacro MWPrepareInstallation
SetOutPath $INSTDIR
'@
if (!$source.Contains('MY_WATCH_RECOVERY_DESTINATION_V6')) {
    if (!$source.Contains($original)) { throw 'Unexpected NSIS install section.' }
    if ($source -match 'MY_WATCH_RECOVERY_DESTINATION_V[2345]') {
        $old = [regex]'(?s); MY_WATCH_RECOVERY_DESTINATION_V[2345].*?SetOutPath \$INSTDIR'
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
# Preserve exactly the folder entered on the assisted installer page.
$assisted = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\assistedInstaller.nsh'
$source = [IO.File]::ReadAllText($assisted).Replace("`r`n", "`n")
$source = $source.Replace("    !include StrContains.nsh`n", "")
$directoryFunction = [regex]'(?s)Function instFilesPre\n.*?\n    FunctionEnd'
if ($directoryFunction.Matches($source).Count -ne 1) { throw 'Unexpected assisted directory template.' }
$source = $directoryFunction.Replace($source, "Function instFilesPre`n      ; Preserve the selected install directory.`n    FunctionEnd", 1)
[IO.File]::WriteAllText($assisted, $source, (New-Object System.Text.UTF8Encoding($true)))

# Apply choices before registration completes; launch the exact installed EXE
# instead of potentially following a retained shortcut for an old version.
$source = [IO.File]::ReadAllText($section).Replace("`r`n", "`n")
$shortcuts = [regex]'(?s)!insertmacro addStartMenuLink \$keepShortcuts\n!insertmacro addDesktopLink \$keepShortcuts\n\n\$\{if\} \$\{FileExists\} "\$newStartMenuLink".*?\$\{endIf\}'
if (!$source.Contains('!insertmacro MWApplyShortcuts')) {
    if ($shortcuts.Matches($source).Count -ne 1) { throw 'Unexpected NSIS shortcuts template.' }
    $source = $shortcuts.Replace($source, '!insertmacro MWApplyShortcuts', 1)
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

# Explicit pointer-sized HANDLE return for the installer mutex. Keep the
# mutex alive for the process lifetime and fail closed if creation fails.
$source = [IO.File]::ReadAllText($running).Replace("`r`n", "`n")
$mutexPattern = [regex]'(?s)!macro ALLOW_ONLY_ONE_INSTALLER_INSTANCE\n.*?\n!macroend'
if ($mutexPattern.Matches($source).Count -ne 1) { throw 'Unexpected installer mutex template.' }
$mutex = @'
!macro ALLOW_ONLY_ONE_INSTALLER_INSTANCE
  !insertmacro MWTrace "mutex-enter"
  System::Call 'kernel32::CreateMutexW(p0,i0,w"${APP_GUID}") p .r1 ?e'
  Pop $0
  ${If} $1 == 0
    MessageBox MB_OK|MB_ICONSTOP "Не вдалося створити захист від одночасного встановлення." /SD IDOK
    SetErrorLevel 1
    Quit
  ${EndIf}
  ${If} $0 == 183
    MessageBox MB_OK|MB_ICONEXCLAMATION "Майстер встановлення My Watch уже працює." /SD IDOK
    SetErrorLevel 1
    Quit
  ${EndIf}
  !insertmacro MWTrace "mutex-acquired"
!macroend
'@
$source = $mutexPattern.Replace($source, [System.Text.RegularExpressions.MatchEvaluator]{param($m) $mutex.Replace("`r`n", "`n")}, 1)
[IO.File]::WriteAllText($running, $source, (New-Object System.Text.UTF8Encoding($true)))

# Trace the bootstrap *before* customInit so startup faults can be pinpointed.
$entry = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\installer.nsi'
$source = [IO.File]::ReadAllText($entry).Replace("`r`n", "`n")
if (!$source.Contains('init-architecture-enter')) {
    $source = $source.Replace('    !insertmacro check64BitAndSetRegView', '    !insertmacro MWTrace "init-architecture-enter"' + "`n" + '    !insertmacro check64BitAndSetRegView' + "`n" + '    !insertmacro MWTrace "init-architecture-done"')
    $source = $source.Replace('    !insertmacro initMultiUser', '    !insertmacro MWTrace "init-user-mode-enter"' + "`n" + '    !insertmacro initMultiUser' + "`n" + '    !insertmacro MWTrace "init-user-mode-done"')
    [IO.File]::WriteAllText($entry, $source, (New-Object System.Text.UTF8Encoding($false)))
}

# Avoid a legacy NSIS System pointer dereference in SHGetKnownFolderPath.
# Normal per-user root is LocalAppData\Programs; registry and /D still win.
# The directory chooser remains editable even on redirected profiles.
$multiUser = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\multiUser.nsh'
$source = [IO.File]::ReadAllText($multiUser).Replace("`r`n", "`n")
$folderPattern = [regex]'(?s)      System::Store S\n      # Win7 has a per-user programfiles known folder.*?      System::Store L\n'
if ($folderPattern.Matches($source).Count -ne 1) { throw 'Unexpected per-user default folder template.' }
$source = $folderPattern.Replace($source, '', 1)
[IO.File]::WriteAllText($multiUser, $source, (New-Object System.Text.UTF8Encoding($false)))


