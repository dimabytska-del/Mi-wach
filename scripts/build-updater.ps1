$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path $compiler)) { $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (!(Test-Path $compiler)) { throw 'Windows .NET Framework C# compiler not found.' }
New-Item -ItemType Directory -Force -Path 'build/generated' | Out-Null
& $compiler /nologo /target:winexe /platform:anycpu /reference:System.Windows.Forms.dll /win32icon:build/icon.ico /out:build/generated/Update.exe scripts/Update.cs
if ($LASTEXITCODE -ne 0) { throw 'Update.exe compilation failed.' }
