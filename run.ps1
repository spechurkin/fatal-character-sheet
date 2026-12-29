param(
    [string]$JavaHome,
    [string]$JRubyHome,
    [string]$JavaFxHome
)

$ErrorActionPreference = 'Stop'
$localeDir = Join-Path $PSScriptRoot 'locales'
function Get-LocalizedText([string]$key)
{
    $culture = [System.Globalization.CultureInfo]::CurrentUICulture
    while ($culture.Name)
    {
        $path = Join-Path $localeDir ($culture.Name.ToLowerInvariant() + '.json')
        if (Test-Path -LiteralPath $path)
        {
            try
            {
                $catalog = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
                $item = $catalog.PSObject.Properties[$key]
                if ($item -and $item.Value -is [string])
                {
                    return $item.Value
                }
            }
            catch
            {
                Write-Warning "Failed to read locale file '$path': $( $_.Exception.Message )"
            }
        }
        $culture = $culture.Parent
    }
    try
    {
        $catalog = Get-Content -LiteralPath (Join-Path $localeDir 'en.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $item = $catalog.PSObject.Properties[$key]
        if ($item -and $item.Value -is [string])
        {
            return $item.Value
        }
    }
    catch
    {
        Write-Warning "Failed to read fallback locale 'en.json': $( $_.Exception.Message )"
    }
    return $key
}
$envFile = Join-Path $PSScriptRoot '.env'
$envVars = @{ }
if (Test-Path -LiteralPath $envFile)
{
    foreach ($line in Get-Content -LiteralPath $envFile -Encoding UTF8)
    {
        if ($line -match '^\s*(?:#|$)')
        {
            continue
        }
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$')
        {
            $key = $Matches[1]
            $raw = $Matches[2]
            if ($raw -match '^"([^"]*)"(?:\s+#.*)?$')
            {
                $envVars[$key] = $Matches[1]
            }
            elseif ($raw -match "^'([^']*)'(?:\s+#.*)?$")
            {
                $envVars[$key] = $Matches[1]
            }
            else
            {
                $envVars[$key] = ($raw -replace '\s+#.*$', '').Trim()
            }
        }
    }
}
if (-not $JavaHome)
{
    $JavaHome = if ($envVars['JAVA_HOME'])
    {
        $envVars['JAVA_HOME']
    }
    else
    {
        $env:JAVA_HOME
    }
}
if (-not $JRubyHome)
{
    $JRubyHome = if ($envVars['JRUBY_HOME'])
    {
        $envVars['JRUBY_HOME']
    }
    else
    {
        $env:JRUBY_HOME
    }
}
if (-not $JavaFxHome)
{
    $JavaFxHome = if ($envVars['JAVAFX_HOME'])
    {
        $envVars['JAVAFX_HOME']
    }
    else
    {
        $env:JAVAFX_HOME
    }
}
if (-not $JavaHome -or -not $JRubyHome -or -not $JavaFxHome)
{
    throw (Get-LocalizedText 'launcher.missing_runtime')
}
$JavaFxLib = Join-Path $JavaFxHome 'lib'
$java = Join-Path $JavaHome 'bin\java.exe'
$jruby = Join-Path $JRubyHome 'bin\jruby.bat'
if (-not (Test-Path -LiteralPath $java) -or -not (Test-Path -LiteralPath $jruby))
{
    throw (Get-LocalizedText 'launcher.missing_runtime')
}
$prevErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$javaVersion = & $java -version 2>&1 | Out-String
$ErrorActionPreference = $prevErrorAction
if ($javaVersion -notmatch 'version "25([.\+"]|$)')
{
    throw (Get-LocalizedText 'launcher.wrong_java')
}
if (-not (Test-Path -LiteralPath $JavaFxLib -PathType Container))
{
    throw (Get-LocalizedText 'launcher.missing_javafx')
}
$jars = @(Get-ChildItem -LiteralPath $JavaFxLib -Filter '*.jar' -File | Select-Object -ExpandProperty FullName)
if ($jars.Count -eq 0)
{
    throw (Get-LocalizedText 'launcher.missing_javafx')
}
$localGems = Join-Path $PSScriptRoot '.tools\gems'
if (Test-Path -LiteralPath $localGems -PathType Container)
{
    if (-not $env:GEM_HOME)
    {
        $env:GEM_HOME = $localGems
    }
    $env:GEM_PATH = if ($env:GEM_PATH)
    {
        $localGems + [IO.Path]::PathSeparator + $env:GEM_PATH
    }
    else
    {
        $localGems
    }
}

$extraJars = @()
$localPdfboxDir = Join-Path $PSScriptRoot '.tools\pdfbox'
if (Test-Path -LiteralPath $localPdfboxDir -PathType Container)
{
    $extraJars += @(Get-ChildItem -LiteralPath $localPdfboxDir -Filter '*.jar' -File | Select-Object -ExpandProperty FullName)
}
$m2Repo = if ($env:USERPROFILE)
{
    Join-Path $env:USERPROFILE '.m2\repository'
}
else
{
    $null
}
if ($m2Repo -and (Test-Path -LiteralPath $m2Repo -PathType Container))
{
    $artifactDirs = @(
        'org\apache\pdfbox\pdfbox',
        'org\apache\pdfbox\pdfbox-io',
        'org\apache\pdfbox\fontbox',
        'commons-logging\commons-logging'
    )
    foreach ($relDir in $artifactDirs)
    {
        $artifactPath = Join-Path $m2Repo $relDir
        if (-not (Test-Path -LiteralPath $artifactPath -PathType Container))
        {
            continue
        }
        $latestDir = Get-ChildItem -LiteralPath $artifactPath -Directory | Sort-Object -Descending -Property {
            $parsed = $null
            if ( [version]::TryParse(($_.Name -replace '[^0-9.].*$', ''), [ref]$parsed))
            {
                $parsed
            }
            else
            {
                [version]'0.0'
            }
        }, {
            if ($_.Name -match '-')
            {
                0
            }
            else
            {
                1
            }
        }, Name | Select-Object -First 1
        if ($latestDir)
        {
            $candidate = Get-ChildItem -LiteralPath $latestDir.FullName -Filter '*.jar' -File | Where-Object { $_.Name -notmatch '-(sources|javadoc)\.jar$' } | Select-Object -First 1
            if ($candidate)
            {
                $extraJars += $candidate.FullName
            }
        }
    }
}

$env:JAVA_HOME = $JavaHome
$env:PATH_TO_FX = ($JavaFxLib -replace '\\', '/')
$env:FATAL_ENV_APPLIED = '1'
$existingCp = if ($env:CLASSPATH)
{
    @($env:CLASSPATH -split [regex]::Escape([IO.Path]::PathSeparator) | Where-Object { $_ })
}
else
{
    @()
}
$existingNames = @($existingCp | ForEach-Object { [IO.Path]::GetFileName($_) })
$allJars = @($jars)
foreach ($jar in $extraJars)
{
    if ($existingNames -notcontains [IO.Path]::GetFileName($jar) -and $allJars -notcontains $jar)
    {
        $allJars += $jar
    }
}
$classpath = ($allJars + $existingCp) -join [IO.Path]::PathSeparator
$env:CLASSPATH = $classpath
$ErrorActionPreference = 'Continue'
& $jruby '-J--enable-native-access=org.jruby.dist' (Join-Path $PSScriptRoot 'bin\fatal.rb')
exit $LASTEXITCODE
