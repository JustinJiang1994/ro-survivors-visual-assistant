param([switch]$SkipTests)
$ErrorActionPreference='Stop'
$env:PYTHONUTF8='1'
$root=Split-Path $PSScriptRoot -Parent
Set-Location $root
function Check-Exit { if($LASTEXITCODE -ne 0){throw "Command failed ($LASTEXITCODE)"} }
if (-not (Get-Command swiftc -ErrorAction SilentlyContinue)) { throw 'Install Swift for Windows and Visual Studio C++ build tools first. See windows/README.md.' }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'Install .NET 8 SDK first.' }
python scripts/generate-windows-engine.py; Check-Exit
if(-not $SkipTests) {
    dotnet run --project test/windows/OcrGeometryHarness -c Release; Check-Exit
    dotnet run --project test/windows/InputPolicyHarness -c Release; Check-Exit
    python scripts/test-windows-png.py; Check-Exit
    python scripts/test-windows-core.py; Check-Exit
}
$release=Join-Path $root 'dist/windows-release'
New-Item -ItemType Directory -Force "$release/engine" | Out-Null
swiftc -O windows/Engine/Raster.swift dist/windows-engine/VisualClassifier.swift dist/windows-engine/VisualBattle.swift dist/windows-engine/Controller.swift windows/Engine/Main.swift -o "$release/engine/ro-engine.exe"; Check-Exit
dotnet publish windows/Host/ROSurvivors.Windows.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=false -o $release; Check-Exit
# Swift SDK DLLs and the compiler-matched runtime accompany the executable.
$swiftBin=Split-Path (Get-Command swiftc).Source -Parent
$swiftHome=Split-Path (Split-Path (Split-Path $swiftBin -Parent) -Parent) -Parent
$roots=@("$env:LOCALAPPDATA/Programs/Swift","$env:ProgramFiles/Swift",$swiftHome) | Select-Object -Unique
$runtimeDirs=@($swiftBin)
foreach($base in $roots) {
    if(Test-Path $base) {
        $runtimeDirs+=Get-ChildItem "$base/Runtimes/*/usr/bin","$base/Platforms/*/Windows.platform/Developer/SDKs/Windows.sdk/usr/bin" -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
    }
}
if($env:SDKROOT) {$runtimeDirs+="$env:SDKROOT/usr/bin"}
foreach($dir in ($runtimeDirs|Select-Object -Unique)) {
    Get-ChildItem "$dir/*.dll" -File -ErrorAction SilentlyContinue | Copy-Item -Destination "$release/engine" -Force
}
if(-not(Test-Path "$release/engine/swiftCore.dll")){throw 'Swift runtime DLLs not found; refusing to produce an incomplete package.'}
# The Windows image may supply VC runtime system-wide. Include the redistributable installer.
Invoke-WebRequest https://aka.ms/vs/17/release/vc_redist.x64.exe -OutFile "$release/vc_redist.x64.exe"
$version=(git rev-parse HEAD)
if(git status --porcelain){$version+=' (working tree changes)'}
Set-Content "$release/build-version.txt" $version -Encoding utf8
Copy-Item windows/README.md "$release/README-Windows.md"
Copy-Item windows/THIRD-PARTY-NOTICES.md $release
Copy-Item scripts/check-windows.ps1 "$release/Check-Environment.ps1"
# Test the packaged executable from its own directory, not the compiler PATH.
$oldPath=$env:PATH
try {
    $env:PATH="$env:SystemRoot/System32;$env:SystemRoot"
    $probe='{"command":"stop"}' | & "$release/engine/ro-engine.exe"
    Check-Exit
    if(($probe|ConvertFrom-Json).active){throw 'Packaged engine stop smoke test failed'}
} finally {$env:PATH=$oldPath}
Compress-Archive -Path "$release/*" -DestinationPath "$root/dist/ROSurvivorsVisual-Windows-x64.zip" -Force
Write-Output "$root/dist/ROSurvivorsVisual-Windows-x64.zip"
