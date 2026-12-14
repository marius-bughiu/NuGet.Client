# Windows x64, Visual Studio 2022 MSBuild, .NET Framework 4.7.2 targeting pack.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$stage = $env:RELEASE_STAGE
if (-not $stage -or -not [IO.Path]::IsPathFullyQualified($stage) -or
    -not (Test-Path -LiteralPath $stage -PathType Container) -or
    (Get-ChildItem -LiteralPath $stage -Force | Select-Object -First 1)) {
    throw 'RELEASE_STAGE must name an empty, existing absolute directory.'
}
Set-Location (Resolve-Path (Join-Path $PSScriptRoot '../..'))
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$msbuild = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -version '[17.0,18.0)' -find 'MSBuild\Current\Bin\MSBuild.exe' | Select-Object -First 1
if (-not $msbuild) { throw 'MSBuild 17 (Visual Studio 2022) is required.' }

$packages = New-Item -ItemType Directory -Path (Join-Path $stage 'packages')
$files = New-Item -ItemType Directory -Path (Join-Path $stage 'files')
# The pinned VMR dependency is 6.8.2-rc.3. config.props supplies the
# semantic version and release label; BuildNumber supplies its fourth assembly field.
$settings = Get-Content -Raw (Join-Path $PSScriptRoot 'version.json') | ConvertFrom-Json
$buildDir = [IO.Directory]::CreateTempSubdirectory('nuget-client-release-')
$buildArgs = @('/nologo', '/m', '/p:Configuration=Release',
    "/p:BuildNumber=$($settings.assemblyBuildNumber)", "/p:ArtifactsDirectory=$($buildDir.FullName)/")
function Invoke-Project([string]$project, [string[]]$targets) {
    & $msbuild $project @buildArgs @targets
    if ($LASTEXITCODE -ne 0) { throw "MSBuild failed for $project (exit $LASTEXITCODE)." }
}

# Keep SDK resolution compatible with VS 2022 even when the runner also has newer SDKs.
$globalJson = (Resolve-Path -LiteralPath 'global.json').Path
$originalJson = [IO.File]::ReadAllBytes($globalJson)
$config = Get-Content -Raw -LiteralPath $globalJson | ConvertFrom-Json -AsHashtable
$config.sdk.version = '8.0.100'
$config.sdk.rollForward = 'latestFeature'
$config.sdk.allowPrerelease = $false
try {
    $config | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $globalJson -Encoding utf8NoBOM
    $resolvedSdk = & dotnet --version
    if ($LASTEXITCODE -ne 0 -or $resolvedSdk -notmatch '^8\.0\.\d+$') {
        throw "The release build requires an installed stable .NET 8 SDK. Resolved '$resolvedSdk'."
    }
    Write-Host "Building with .NET SDK $resolvedSdk."
    $cli = 'src/NuGet.Clients/NuGet.CommandLine/NuGet.CommandLine.csproj'
    $packageVersion = $env:FORK_NUGET_PACKAGE_VERSION
    if (-not $packageVersion) { $packageVersion = $settings.packageVersion }
    if (-not $packageVersion) {
        $packageVersion = (& $msbuild $cli @buildArgs '-getProperty:Version' | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'MSBuild could not read the upstream version.' }
    }
    if ($packageVersion -cnotmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$') {
        throw "Invalid package version: $packageVersion"
    }
    # The labels shipped in the package and EXE may advance independently of AssemblyVersion.
    $buildArgs += @("/p:Version=$packageVersion", "/p:PackageVersion=$packageVersion",
        "/p:InformationalVersion=$packageVersion", '/p:IncludeSourceRevisionInInformationalVersion=false')
    # ILMergeNuGetExe runs after Build and makes the distributable single-file client.
    Invoke-Project $cli @('/restore', '/t:Build')
    $exe = Join-Path $buildDir.FullName 'VS15/NuGet.exe'
    $productVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe).ProductVersion
    if ($productVersion -cne $packageVersion) {
        throw "Expected NuGet.exe product version $packageVersion, found '$productVersion'."
    }
    & $exe help | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'The built NuGet.exe failed its help smoke test.' }
    Copy-Item -LiteralPath $exe -Destination $files.FullName

    $corePackages = @(
        'NuGet.Build.Tasks', 'NuGet.Commands', 'NuGet.Common', 'NuGet.Configuration',
        'NuGet.Credentials', 'NuGet.DependencyResolver.Core', 'NuGet.Frameworks',
        'NuGet.LibraryModel', 'NuGet.PackageManagement', 'NuGet.Packaging',
        'NuGet.Packaging.Core', 'NuGet.ProjectModel', 'NuGet.Protocol', 'NuGet.Resolver',
        'NuGet.Versioning'
    )
    $projects = @($cli) + @($corePackages | ForEach-Object { "src/NuGet.Core/$_/$_.csproj" })
    foreach ($project in $projects) {
        # Pack rebuilds the project's declared target frameworks, including its project references.
        Invoke-Project $project @('/restore', '/t:Pack', "/p:PackageOutputPath=$($packages.FullName)", '/p:IncludeSymbols=false')
    }
    foreach ($id in (@('NuGet.CommandLine') + $corePackages)) {
        $archive = Join-Path $packages.FullName "$id.$packageVersion.nupkg"
        if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) { throw "Missing $archive" }
    }
} finally {
    [IO.File]::WriteAllBytes($globalJson, $originalJson)
}
