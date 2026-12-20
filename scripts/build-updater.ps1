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
