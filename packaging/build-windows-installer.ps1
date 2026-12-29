param(
    [string]$Version,
    [string]$JavaHome,
    [string]$CacheDir,
    [string]$OutDir,
    [string]$JRubyFxDir,
    [string]$WixBinDir,
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $Version)
{
    $versionFile = Join-Path $repoRoot 'VERSION'
    if (-not (Test-Path -LiteralPath $versionFile))
    {
        throw 'VERSION file is missing and -Version was not passed.'
    }
    $Version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
}
if ($Version -notmatch '^(\d+)\.(\d+)\.(\d+)$')
{
    throw "Version must match MAJOR.MINOR.PATCH (got '$Version')."
}
$major = [int]$Matches[1]
$minor = [int]$Matches[2]
$patch = [int]$Matches[3]
if ($major -gt 255 -or $minor -gt 255 -or $patch -gt 65535)
{
    throw "Windows installer version bounds exceeded (max 255.255.65535, got '$Version')."
}

if (-not $CacheDir)
{
    $CacheDir = Join-Path $repoRoot '.tools\packaging-cache'
}
if (-not $OutDir)
{
    $OutDir = Join-Path $repoRoot 'dist'
}

$envFile = Join-Path $repoRoot '.env'
if (-not $JavaHome -and (Test-Path -LiteralPath $envFile))
{
    foreach ($line in Get-Content -LiteralPath $envFile -Encoding UTF8)
    {
        if ($line -match '^\s*JAVA_HOME\s*=\s*(.*?)\s*$')
        {
            $raw = $Matches[1]
            if ($raw -match '^"([^"]*)"(?:\s+#.*)?$')
            {
                $JavaHome = $Matches[1]
            }
            elseif ($raw -match "^'([^']*)'(?:\s+#.*)?$")
            {
                $JavaHome = $Matches[1]
            }
            else
            {
                $JavaHome = ($raw -replace '\s+#.*$', '').Trim()
            }
            break
        }
    }
}
if (-not $JavaHome)
{
    $JavaHome = $env:JAVA_HOME
}
if (-not $JavaHome)
{
    throw 'JAVA_HOME is not set. Pass -JavaHome or configure JAVA_HOME.'
}

$java = Join-Path $JavaHome 'bin\java.exe'
$javac = Join-Path $JavaHome 'bin\javac.exe'
$jar = Join-Path $JavaHome 'bin\jar.exe'
$jlink = Join-Path $JavaHome 'bin\jlink.exe'
$jpackage = Join-Path $JavaHome 'bin\jpackage.exe'
foreach ($tool in @($java, $javac, $jar, $jlink, $jpackage))
{
    if (-not (Test-Path -LiteralPath $tool))
    {
        throw "Required JDK 25 tool not found: $tool"
    }
}

$prevErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$javaVersion = & $java -version 2>&1 | Out-String
$ErrorActionPreference = $prevErrorAction
if ($javaVersion -notmatch 'version "25([.\+"]|$)')
{
    throw "JDK 25 is required (got: $($javaVersion.Trim() ))."
}

function Resolve-Wix7
{
    param([string]$ExplicitBinDir)

    $candidates = [System.Collections.Generic.List[string]]::new()
    if ($ExplicitBinDir)
    {
        if (-not (Test-Path -LiteralPath $ExplicitBinDir -PathType Container))
        {
            throw "Specified -WixBinDir does not exist: $ExplicitBinDir"
        }
        $explicitWix = Join-Path $ExplicitBinDir 'wix.exe'
        if (-not (Test-Path -LiteralPath $explicitWix))
        {
            throw "wix.exe not found in -WixBinDir: $ExplicitBinDir"
        }
        [void]$candidates.Add((Resolve-Path -LiteralPath $explicitWix).Path)
    }
    else
    {
        $seen = @{ }
        $addCandidate = {
            param([string]$ExePath)
            if (-not $ExePath -or -not (Test-Path -LiteralPath $ExePath))
            {
                return
            }
            $resolved = (Resolve-Path -LiteralPath $ExePath).Path
            $key = $resolved.ToLowerInvariant()
            if (-not $seen.ContainsKey($key))
            {
                $seen[$key] = $true
                [void]$candidates.Add($resolved)
            }
        }

        foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)}))
        {
            if ($pf -and (Test-Path -LiteralPath $pf))
            {
                Get-ChildItem -LiteralPath $pf -Directory -Filter 'WiX Toolset v7*' -ErrorAction SilentlyContinue |
                        Sort-Object -Descending -Property Name |
                        ForEach-Object { & $addCandidate (Join-Path $_.FullName 'bin\wix.exe') }
            }
        }

        $pathWix = Get-Command 'wix.exe' -ErrorAction SilentlyContinue
        if ($pathWix)
        {
            & $addCandidate $pathWix.Source
        }
        & $addCandidate (Join-Path $env:USERPROFILE '.dotnet\tools\wix.exe')
    }

    if ($candidates.Count -eq 0)
    {
        throw 'WiX Toolset v7 was not found. Install WiX 7 or pass -WixBinDir / -SkipInstaller.'
    }

    $problems = @()
    foreach ($wixExe in $candidates)
    {
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $verOut = (& $wixExe --version 2>&1 | Out-String).Trim()
        $verExit = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($verExit -ne 0 -or $verOut -notmatch '^7\.')
        {
            $problems += "$wixExe (expected WiX 7.x, got '$verOut')"
            continue
        }

        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $extOut = (& $wixExe extension list -g 2>&1 | Out-String).Trim()
        $extExit = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($extOut -match 'WIX7015')
        {
            $problems += "WiX $verOut at $wixExe requires accepting the OSMF EULA (run: wix eula accept wix7)"
            continue
        }
        if ($extExit -ne 0)
        {
            $problems += "WiX $verOut at $wixExe failed extension check: $extOut"
            continue
        }

        $missingExts = @()
        foreach ($extName in @('WixToolset.UI.wixext', 'WixToolset.Util.wixext'))
        {
            $pattern = "(?m)^$([regex]::Escape($extName) )\s+7\.\d+.*$"
            $matchLine = [regex]::Match($extOut, $pattern)
            if (-not $matchLine.Success -or $matchLine.Value -match '\(damaged\)')
            {
                $missingExts += "$extName/7.0.1"
            }
        }
        if ($missingExts.Count -gt 0)
        {
            $hint = ($missingExts | ForEach-Object { "& '$wixExe' extension add -g $_" }) -join '; '
            $problems += "WiX $verOut at $wixExe is missing extension(s) $( $missingExts -join ', ' ) ($hint)"
            continue
        }

        return @{ Version = $verOut; BinDir = [IO.Path]::GetDirectoryName($wixExe); Path = $wixExe }
    }

    throw "No usable WiX Toolset v7 found:`n- $( $problems -join "`n- " )"
}

function Resolve-MsiTran
{
    $onPath = Get-Command 'MsiTran.exe' -ErrorAction SilentlyContinue
    if ($onPath)
    {
        return $onPath.Source
    }
    $kitsRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (Test-Path -LiteralPath $kitsRoot)
    {
        $found = Get-ChildItem -LiteralPath $kitsRoot -Recurse -Filter 'MsiTran.exe' -File -ErrorAction SilentlyContinue |
                Sort-Object -Descending -Property @{ Expression = { if ($_.Directory.Name -ieq 'x64')
                {
                    2
                }
                elseif ($_.Directory.Name -ieq 'x86')
                {
                    1
                }
                else
                {
                    0
                } } }, FullName |
                Select-Object -First 1
        if ($found)
        {
            return $found.FullName
        }
    }
    throw 'MsiTran.exe (Windows SDK) not found. Install Windows SDK MSI tools to build the bilingual en-US/ru-RU MSI.'
}

$selectedWix = $null
$msiTranPath = $null
if (-not $SkipInstaller)
{
    $selectedWix = Resolve-Wix7 -ExplicitBinDir $WixBinDir
    $msiTranPath = Resolve-MsiTran
    Write-Host "Using WiX $( $selectedWix.Version ) from $( $selectedWix.BinDir )"
    Write-Host "Using MsiTran from $msiTranPath"
}

function Get-VerifiedFile
{
    param(
        [string]$Url,
        [string]$Destination,
        [string]$Algorithm,
        [string]$ExpectedHash,
        [string]$ReusePath
    )

    if (Test-Path -LiteralPath $Destination)
    {
        $actual = (Get-FileHash -LiteralPath $Destination -Algorithm $Algorithm).Hash.ToLowerInvariant()
        if ($actual -eq $ExpectedHash.ToLowerInvariant())
        {
            return $Destination
        }
        Remove-Item -LiteralPath $Destination -Force
    }
    if ($ReusePath -and (Test-Path -LiteralPath $ReusePath))
    {
        $reuseHash = (Get-FileHash -LiteralPath $ReusePath -Algorithm $Algorithm).Hash.ToLowerInvariant()
        if ($reuseHash -eq $ExpectedHash.ToLowerInvariant())
        {
            Copy-Item -LiteralPath $ReusePath -Destination $Destination -Force
            return $Destination
        }
    }

    $parent = [IO.Path]::GetDirectoryName($Destination)
    if (-not (Test-Path -LiteralPath $parent))
    {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Write-Host "Downloading $([IO.Path]::GetFileName($Destination) )..."
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -TimeoutSec 120
    $actual = (Get-FileHash -LiteralPath $Destination -Algorithm $Algorithm).Hash.ToLowerInvariant()
    if ($actual -ne $ExpectedHash.ToLowerInvariant())
    {
        Remove-Item -LiteralPath $Destination -Force
        throw "Checksum mismatch for $Destination ($Algorithm expected $ExpectedHash, got $actual)."
    }
    return $Destination
}

New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null

$artifacts = @(
    @{
        Name = 'jruby-complete-10.1.3.0.jar'
        Url = 'https://repo1.maven.org/maven2/org/jruby/jruby-complete/10.1.3.0/jruby-complete-10.1.3.0.jar'
        Sha1 = 'b9d5600bd1bfe9f6cfc467b92d1b4b8943fe9b97'
        Reuse = $null
    },
    @{
        Name = 'javafx-base-25.0.4-win.jar'
        Url = 'https://repo1.maven.org/maven2/org/openjfx/javafx-base/25.0.4/javafx-base-25.0.4-win.jar'
        Sha1 = '791f6ac6c29cfed6e7f9c70d6a245cfbd9df97eb'
        Reuse = (Join-Path $repoRoot '.tools\javafx\javafx-base-25.0.4-win.jar')
    },
    @{
        Name = 'javafx-graphics-25.0.4-win.jar'
        Url = 'https://repo1.maven.org/maven2/org/openjfx/javafx-graphics/25.0.4/javafx-graphics-25.0.4-win.jar'
        Sha1 = '835409bcf9590b87b62f6e5de0201b862bafb117'
        Reuse = (Join-Path $repoRoot '.tools\javafx\javafx-graphics-25.0.4-win.jar')
    },
    @{
        Name = 'javafx-controls-25.0.4-win.jar'
        Url = 'https://repo1.maven.org/maven2/org/openjfx/javafx-controls/25.0.4/javafx-controls-25.0.4-win.jar'
        Sha1 = 'caabf8244ed697e47c5489d585dd621f96aa3de0'
        Reuse = (Join-Path $repoRoot '.tools\javafx\javafx-controls-25.0.4-win.jar')
    },
    @{
        Name = 'javafx-fxml-25.0.4-win.jar'
        Url = 'https://repo1.maven.org/maven2/org/openjfx/javafx-fxml/25.0.4/javafx-fxml-25.0.4-win.jar'
        Sha1 = '87a444fcefa6841bad876d66ff74c3bab0f11f19'
        Reuse = (Join-Path $repoRoot '.tools\javafx\javafx-fxml-25.0.4-win.jar')
    },
    # jrubyfx 2.0.0 eagerly loads core_ext/media_player.rb during DSL bootstrap.
    @{
        Name = 'javafx-media-25.0.4-win.jar'
        Url = 'https://repo1.maven.org/maven2/org/openjfx/javafx-media/25.0.4/javafx-media-25.0.4-win.jar'
        Sha1 = 'c3c371599131a51bf9d2fe09f9c7b5a4027863ec'
        Reuse = (Join-Path $repoRoot '.tools\javafx\javafx-media-25.0.4-win.jar')
    },
    @{
        Name = 'pdfbox-3.0.8.jar'
        Url = 'https://repo1.maven.org/maven2/org/apache/pdfbox/pdfbox/3.0.8/pdfbox-3.0.8.jar'
        Sha1 = 'c5d8c0b56aa156d64283f07729215a9938be2e69'
        Reuse = (Join-Path $repoRoot '.tools\pdfbox\pdfbox-3.0.8.jar')
    },
    @{
        Name = 'fontbox-3.0.8.jar'
        Url = 'https://repo1.maven.org/maven2/org/apache/pdfbox/fontbox/3.0.8/fontbox-3.0.8.jar'
        Sha1 = 'e9f4225dc564b212ecdc31d1574f2d0c1dc3ad30'
        Reuse = (Join-Path $repoRoot '.tools\pdfbox\fontbox-3.0.8.jar')
    },
    @{
        Name = 'pdfbox-io-3.0.8.jar'
        Url = 'https://repo1.maven.org/maven2/org/apache/pdfbox/pdfbox-io/3.0.8/pdfbox-io-3.0.8.jar'
        Sha1 = '0953f459ebc08048b75afc3e823aea2e0466a01b'
        Reuse = (Join-Path $repoRoot '.tools\pdfbox\pdfbox-io-3.0.8.jar')
    },
    @{
        Name = 'commons-logging-1.3.5.jar'
        Url = 'https://repo1.maven.org/maven2/commons-logging/commons-logging/1.3.5/commons-logging-1.3.5.jar'
        Sha1 = 'a3fcc5d3c29b2b03433aa2d2f2d2c1b1638924a1'
        Reuse = (Join-Path $repoRoot '.tools\pdfbox\commons-logging-1.3.5.jar')
    }
)

$jarPaths = @()
foreach ($artifact in $artifacts)
{
    $dest = Join-Path $CacheDir $artifact.Name
    $jarPaths += Get-VerifiedFile -Url $artifact.Url -Destination $dest -Algorithm 'SHA1' -ExpectedHash $artifact.Sha1 -ReusePath $artifact.Reuse
}
$jrubyCompleteJar = $jarPaths[0]

$stageRoot = Join-Path $repoRoot 'build\installer'
if (Test-Path -LiteralPath $stageRoot)
{
    Remove-Item -LiteralPath $stageRoot -Recurse -Force
}
$classesDir = Join-Path $stageRoot 'classes'
$inputDir = Join-Path $stageRoot 'input'
$payloadDir = Join-Path $inputDir 'payload'
$runtimeDir = Join-Path $stageRoot 'runtime'
$gemExtractDir = Join-Path $stageRoot 'gem'
New-Item -ItemType Directory -Path $classesDir, $payloadDir, $gemExtractDir, $OutDir -Force | Out-Null

# Resolve jrubyfx 2.0.0-java gem matching Gemfile.lock SHA-256.
$jrubyFxLibSrc = $null
if ($JRubyFxDir -and (Test-Path -LiteralPath (Join-Path $JRubyFxDir 'lib')))
{
    $jrubyFxLibSrc = Join-Path $JRubyFxDir 'lib'
}
else
{
    $gemPath = Get-VerifiedFile `
        -Url 'https://rubygems.org/downloads/jrubyfx-2.0.0-java.gem' `
        -Destination (Join-Path $CacheDir 'jrubyfx-2.0.0-java.gem') `
        -Algorithm 'SHA256' `
        -ExpectedHash 'e42e795a365175238ed5e95f642851af479295f4729318849486e6f95333a91e' `
        -ReusePath $null
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    & $tar -xf $gemPath -C $gemExtractDir
    if ($LASTEXITCODE -ne 0)
    {
        throw "Failed to extract gem archive: $gemPath"
    }
    $dataTar = Join-Path $gemExtractDir 'data.tar.gz'
    $dataOut = Join-Path $gemExtractDir 'data'
    New-Item -ItemType Directory -Path $dataOut -Force | Out-Null
    & $tar -xf $dataTar -C $dataOut
    if ($LASTEXITCODE -ne 0)
    {
        throw "Failed to extract data.tar.gz from $gemPath"
    }
    $jrubyFxLibSrc = Join-Path $dataOut 'lib'
}

Write-Host 'Compiling FatalLauncher.java...'
$launcherSource = Join-Path $PSScriptRoot 'launcher\FatalLauncher.java'
& $javac '--release' '25' '-encoding' 'UTF-8' '-cp' $jrubyCompleteJar '-d' $classesDir $launcherSource
if ($LASTEXITCODE -ne 0)
{
    throw 'javac failed while compiling FatalLauncher.java.'
}
$launcherJar = Join-Path $inputDir 'fatal-launcher.jar'
& $jar '--create' '--file' $launcherJar '--main-class' 'FatalLauncher' '-C' $classesDir '.'
if ($LASTEXITCODE -ne 0)
{
    throw 'jar failed while creating fatal-launcher.jar.'
}

foreach ($jp in $jarPaths)
{
    Copy-Item -LiteralPath $jp -Destination (Join-Path $inputDir ([IO.Path]::GetFileName($jp))) -Force
}

foreach ($dirName in @('bin', 'lib', 'data', 'locales', 'assets'))
{
    Copy-Item -LiteralPath (Join-Path $repoRoot $dirName) -Destination (Join-Path $payloadDir $dirName) -Recurse -Force
}
$payloadSourceDir = Join-Path $payloadDir 'source'
New-Item -ItemType Directory -Path $payloadSourceDir -Force | Out-Null
foreach ($sheetName in @('F.A.T.A.L. - Character Sheet.pdf', 'F.A.T.A.L. - Character Sheet (RU).pdf'))
{
    $sheetSrc = Join-Path (Join-Path $repoRoot 'source') $sheetName
    if (-not (Test-Path -LiteralPath $sheetSrc))
    {
        throw "Required character sheet PDF not found: $sheetSrc"
    }
    Copy-Item -LiteralPath $sheetSrc -Destination (Join-Path $payloadSourceDir $sheetName) -Force
}
$jrubyFxDest = Join-Path $payloadDir 'gems\jrubyfx-2.0.0-java\lib'
New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($jrubyFxDest)) -Force | Out-Null
Copy-Item -LiteralPath $jrubyFxLibSrc -Destination $jrubyFxDest -Recurse -Force

Write-Host 'Building trimmed JDK 25 runtime with jlink...'
$modules = @(
    'java.base',
    'java.desktop',
    'java.instrument',
    'java.logging',
    'java.management',
    'java.naming',
    'java.net.http',
    'java.scripting',
    'java.security.jgss',
    'java.sql',
    'java.xml',
    'jdk.charsets',
    'jdk.crypto.ec',
    'jdk.unsupported',
    'jdk.zipfs'
) -join ','
& $jlink `
    '--add-modules' $modules `
    '--strip-debug' `
    '--no-man-pages' `
    '--no-header-files' `
    '--compress=zip-6' `
    '--output' $runtimeDir
if ($LASTEXITCODE -ne 0)
{
    throw 'jlink failed while building runtime image.'
}

$appImageOut = Join-Path $OutDir 'app-image'
$appName = 'FATAL Character Sheet'
$appImageDir = Join-Path $appImageOut $appName
if (Test-Path -LiteralPath $appImageOut)
{
    Remove-Item -LiteralPath $appImageOut -Recurse -Force
}
New-Item -ItemType Directory -Path $appImageOut -Force | Out-Null

$iconPath = Join-Path $repoRoot 'packaging\installer\windows\windows-icon.ico'
Write-Host 'Building Windows app-image with jpackage...'
& $jpackage `
    '--type' 'app-image' `
    '--name' $appName `
    '--app-version' $Version `
    '--vendor' 'F.A.T.A.L. Character Sheet Contributors' `
    '--description' 'F.A.T.A.L. 2e Character and Campaign Workspace' `
    '--input' $inputDir `
    '--main-jar' 'fatal-launcher.jar' `
    '--main-class' 'FatalLauncher' `
    '--runtime-image' $runtimeDir `
    '--icon' $iconPath `
    '--java-options' '--enable-native-access=ALL-UNNAMED' `
    '--java-options' '-Dfile.encoding=UTF-8' `
    '--dest' $appImageOut
if ($LASTEXITCODE -ne 0)
{
    throw 'jpackage failed while building app-image.'
}

Write-Host 'Smoke-testing packaged runtime image...'
$bundledJava = Join-Path $appImageDir 'runtime\bin\java.exe'
$bundledCp = (Join-Path $appImageDir 'app\*')
$prevErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$smokeOutput = & $bundledJava '--enable-native-access=ALL-UNNAMED' '-Dfile.encoding=UTF-8' '-cp' $bundledCp 'FatalLauncher' '--smoke-check' 2>&1 | Out-String
$smokeExit = $LASTEXITCODE
$ErrorActionPreference = $prevErrorAction
if ($smokeExit -ne 0 -or $smokeOutput -notmatch 'FATAL_PACKAGED_SMOKE_OK')
{
    throw "Packaged runtime smoke check failed (exit $smokeExit):`n$smokeOutput"
}
Write-Host 'Packaged runtime smoke check: OK'

$artifactOutDir = Join-Path $OutDir 'installer'
if (Test-Path -LiteralPath $artifactOutDir)
{
    Remove-Item -LiteralPath $artifactOutDir -Recurse -Force
}
New-Item -ItemType Directory -Path $artifactOutDir -Force | Out-Null

# Portable ZIP archive matching release layout.
$portableName = "FATAL.Character.Sheet-$Version-windows.zip"
$portableZip = Join-Path $artifactOutDir $portableName
Write-Host "Creating portable archive $portableName..."
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
        $appImageDir,
        $portableZip,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $true
)
$zipHash = (Get-FileHash -LiteralPath $portableZip -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$portableZip.sha256", "$zipHash  $portableName`n",[Text.UTF8Encoding]::new($false))
Write-Host "Portable ZIP ready: $portableZip ($zipHash)"

if ($SkipInstaller)
{
    Write-Host "Skipping MSI installer (-SkipInstaller). App image: $appImageDir"
    exit 0
}

$wixResDir = Join-Path $repoRoot 'packaging\installer\windows\wix'
# Stage only main.wxs + en.wxl for jpackage's temp extraction so it does not mix ru-ru (CP1251) into en-us (CP1252).
$jpResDir = Join-Path $stageRoot 'jp-res'
$jpTempDir = Join-Path $stageRoot 'jp-msi-temp'
$jpMsiOutDir = Join-Path $stageRoot 'jp-msi-out'
$wixWorkDir = Join-Path $stageRoot 'wix7-build'
New-Item -ItemType Directory -Path $jpResDir, $jpMsiOutDir, $wixWorkDir -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $wixResDir 'main.wxs') -Destination (Join-Path $jpResDir 'main.wxs') -Force
Copy-Item -LiteralPath (Join-Path $wixResDir 'MsiInstallerStrings_en.wxl') -Destination (Join-Path $jpResDir 'MsiInstallerStrings_en.wxl') -Force

$msiArgs = @(
    '--type', 'msi',
    '--name', $appName,
    '--app-version', $Version,
    '--vendor', 'F.A.T.A.L. Character Sheet Contributors',
    '--description', 'F.A.T.A.L. 2e Character and Campaign Workspace',
    '--app-image', $appImageDir,
    '--icon', $iconPath,
    '--win-upgrade-uuid', '44cfd28a-88d3-4379-bd59-1f97c1f05624',
    '--win-dir-chooser',
    '--win-menu',
    '--win-menu-group', 'FATAL Character Sheet',
    '--win-shortcut',
    '--win-per-user-install',
    '--resource-dir', $jpResDir,
    '--temp', $jpTempDir,
    '--dest', $jpMsiOutDir
)

Write-Host "Preparing WiX 7 project files via jpackage (v$Version)..."
$env:FATAL_WIX_RES_DIR = $wixResDir
$prevPath = $env:PATH
$env:PATH = $selectedWix.BinDir + [IO.Path]::PathSeparator + $prevPath
try
{
    & $jpackage @msiArgs
    if ($LASTEXITCODE -ne 0)
    {
        throw 'jpackage failed while generating WiX 7 MSI staging files.'
    }

    $jpConfigDir = Join-Path $jpTempDir 'config'
    $appSizeKb = [int][math]::Ceiling(((Get-ChildItem -LiteralPath $appImageDir -Recurse -File | Measure-Object -Property Length -Sum).Sum) / 1024.0)
    $productCode = [guid]::NewGuid().ToString('D')
    $appExePath = Join-Path $appImageDir "$appName.exe"
    $wxlEn = Join-Path $wixResDir 'MsiInstallerStrings_en.wxl'
    $wxlRu = Join-Path $wixResDir 'MsiInstallerStrings_ru.wxl'
    $wixSources = @(
        (Join-Path $jpConfigDir 'main.wxs'),
        (Join-Path $jpConfigDir 'bundle.wxf'),
        (Join-Path $jpConfigDir 'ui.wxf'),
        (Join-Path $jpConfigDir 'InstallDirNotEmptyDlg.wxs'),
        (Join-Path $jpConfigDir 'os-condition.wxf')
    )
    $wixCommonArgs = @(
        'build', '-nologo', '-pdbtype', 'none',
        '-ext', 'WixToolset.Util.wixext',
        '-ext', 'WixToolset.UI.wixext',
        '-arch', 'x64',
        '-b', $jpConfigDir,
        '-b', $wixResDir,
        '-d', "JpAppName=$appName",
        '-d', "JpAppVersion=$Version",
        '-d', 'JpAppVendor=F.A.T.A.L. Character Sheet Contributors',
        '-d', 'JpAppDescription=F.A.T.A.L. 2e Character and Campaign Workspace',
        '-d', 'JpProductUpgradeCode=44cfd28a-88d3-4379-bd59-1f97c1f05624',
        '-d', "JpProductCode=$productCode",
        '-d', "JpIcon=$appExePath",
        '-d', "JpAppSizeKb=$appSizeKb",
        '-d', 'JpAllowUpgrades=yes',
        '-d', 'JpAllowDowngrades=yes',
        '-d', 'JpAfterInstallDirDlg=VerifyReadyDlg',
        '-d', 'JpExecutableOSVersion=600',
        '-d', 'JpExecutableMajorOSVersion=6',
        '-d', 'JpExecutableMinorOSVersion=0',
        '-d', "JpConfigDir=$jpConfigDir"
    )

    $enMsi = Join-Path $wixWorkDir 'en.msi'
    $ruMsi = Join-Path $wixWorkDir 'ru.msi'
    $ruMst = Join-Path $wixWorkDir '1049.mst'
    $enObj = Join-Path $wixWorkDir 'obj-en'
    $ruObj = Join-Path $wixWorkDir 'obj-ru'

    Write-Host "Building branded en-US (1033) MSI with WiX $( $selectedWix.Version )..."
    & $selectedWix.Path @wixCommonArgs '-intermediatefolder' $enObj '-culture' 'en-us' '-d' 'JpProductLanguage=1033' '-d' 'JpCodepage=1252' '-loc' $wxlEn @wixSources '-out' $enMsi
    if ($LASTEXITCODE -ne 0)
    {
        throw 'WiX 7 failed while building en-US MSI.'
    }

    Write-Host "Building branded ru-RU (1049) MSI with WiX $( $selectedWix.Version )..."
    & $selectedWix.Path @wixCommonArgs '-intermediatefolder' $ruObj '-culture' 'ru-ru' '-d' 'JpProductLanguage=1049' '-d' 'JpCodepage=1251' '-loc' $wxlRu @wixSources '-out' $ruMsi
    if ($LASTEXITCODE -ne 0)
    {
        throw 'WiX 7 failed while building ru-RU MSI.'
    }
}
finally
{
    $env:PATH = $prevPath
    if (Test-Path Env:FATAL_WIX_RES_DIR)
    {
        Remove-Item Env:FATAL_WIX_RES_DIR
    }
}

Write-Host 'Generating embedded Russian (1049) language transform...'
& $msiTranPath '-g' $enMsi $ruMsi $ruMst
if ($LASTEXITCODE -ne 0)
{
    throw 'MsiTran.exe failed while generating 1049.mst.'
}

$finalName = "FATAL.Character.Sheet-$Version.msi"
$finalMsi = Join-Path $artifactOutDir $finalName
Copy-Item -LiteralPath $enMsi -Destination $finalMsi -Force

$msiInstaller = New-Object -ComObject WindowsInstaller.Installer
$msiDb = $null
$storageView = $null
$storageRec = $null
$summaryInfo = $null
try
{
    $msiDb = $msiInstaller.OpenDatabase($finalMsi, 1)
    $storageView = $msiDb.OpenView('INSERT INTO `_Storages` (`Name`, `Data`) VALUES (?, ?)')
    $storageRec = $msiInstaller.CreateRecord(2)
    $storageRec.StringData(1) = '1049'
    $storageRec.SetStream(2, $ruMst)
    $storageView.Execute($storageRec)
    $storageView.Close()
    $summaryInfo = $msiDb.SummaryInformation(1)
    $summaryInfo.Property(7) = 'x64;1033,1049'
    $summaryInfo.Persist()
    $msiDb.Commit()
}
finally
{
    foreach ($obj in @($summaryInfo, $storageRec, $storageView, $msiDb, $msiInstaller))
    {
        if ($null -ne $obj)
        {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)
        }
    }
}

$msiHash = (Get-FileHash -LiteralPath $finalMsi -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$finalMsi.sha256", "$msiHash  $finalName`n",[Text.UTF8Encoding]::new($false))
Write-Host "Multilingual MSI (en-US/ru-RU) ready: $finalMsi ($msiHash)"
