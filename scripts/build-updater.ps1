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

# electron-builder 25.1.8 ships a localized tasklist-based check in its old
# uninstallers. Use this build's fixed uninstaller for recognized old builds.
# Never invoke it against an arbitrary directory or a different app ID.
$template = Join-Path $root 'node_modules\app-builder-lib\templates\nsis\include\installUtil.nsh'
$source = [IO.File]::ReadAllText($template).Replace("`r`n", "`n")
$original = '  !insertmacro copyFile "$uninstallerFileName" "$uninstallerFileNameTemp"'
$replacement = @'
  ; MY_WATCH_FIXED_UNINSTALLER_V1
  StrCpy $R7 "0"
  !insertmacro readReg $R4 "$rootKey" "${UNINSTALL_REGISTRY_KEY}" DisplayVersion
  ${if} $R4 == "1.1.0"
  ${orIf} $R4 == "1.2.0"
  ${orIf} $R4 == "1.2.1"
    ${if} $uninstallerFileName == "$installationDir\${UNINSTALL_FILENAME}"
    ${andIf} ${FileExists} "$installationDir\${APP_EXECUTABLE_FILENAME}"
    ${andIf} ${FileExists} "$installationDir\resources\app.asar"
      DetailPrint "Using repaired My Watch uninstaller for version $R4"
      File "/oname=$PLUGINSDIR\old-uninstaller.exe" "${UNINSTALLER_OUT_FILE}"
      StrCpy $R7 "1"
    ${endif}
  ${endif}
  ${if} $R7 == "0"
    !insertmacro copyFile "$uninstallerFileName" "$uninstallerFileNameTemp"
  ${endif}
'@
if (!$source.Contains('MY_WATCH_FIXED_UNINSTALLER_V1')) {
    if (!$source.Contains($original)) { throw 'Unexpected electron-builder NSIS template; migration patch not applied.' }
    $source = $source.Replace($original, $replacement.Replace("`r`n", "`n"))
    $oldRetry = @'
    ${if} $R5 > 5
      MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(appCannotBeClosed)" /SD IDCANCEL IDRETRY OneMoreAttempt
      Return
    ${endIf}
'@
    $newRetry = @'
    ${if} $R5 > 1
      ; Report the real uninstall failure rather than claiming that the app runs.
      MessageBox MB_OK|MB_ICONEXCLAMATION "Не вдалося видалити попередню версію My Watch (код $R0). Папка: $installationDir. Переконайтеся, що програма закрита та папка доступна для запису. Встановлення припинено; резервні копії даних залишено." /SD IDOK
      SetErrorLevel 2
      Quit
    ${endIf}
'@
    $oldRetry = $oldRetry.Replace("`r`n", "`n")
    $newRetry = $newRetry.Replace("`r`n", "`n")
    if (!$source.Contains($oldRetry)) { throw 'Unexpected legacy retry logic.' }
    $source = $source.Replace($oldRetry, $newRetry)
    $source = $source.Replace("  OneMoreAttempt:`n", "")
    $oldFallback = '    ifErrors TryInPlace CheckResult'
    $newFallback = @'
    ${if} $R7 == "1"
      IfErrors DoesNotExist CheckResult
    ${else}
      IfErrors TryInPlace CheckResult
    ${endif}
'@
    if (!$source.Contains($oldFallback)) { throw 'Unexpected legacy fallback logic.' }
    $source = $source.Replace($oldFallback, $newFallback.Replace("`r`n", "`n"))
    $oldError = @'
  IfErrors 0 +3
  DetailPrint `Uninstall was not successful. Not able to launch uninstaller!`
  Return
'@
    $newError = @'
  ${if} ${Errors}
    MessageBox MB_OK|MB_ICONEXCLAMATION "Не вдалося запустити деінсталятор попередньої версії My Watch. Встановлення припинено, щоб не пошкодити старі файли." /SD IDOK
    SetErrorLevel 2
    Quit
  ${endif}
'@
    $oldError = $oldError.Replace("`r`n", "`n")
    $newError = $newError.Replace("`r`n", "`n")
    if (!$source.Contains($oldError)) { throw 'Unexpected legacy error logic.' }
    $source = $source.Replace($oldError, $newError)
    [IO.File]::WriteAllText($template, $source, (New-Object System.Text.UTF8Encoding($true)))
}
