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
    # Build modules with their original strong-name identities. Only the standalone
    # merge uses upstream's empty MS_PFX_PATH to produce a runnable unsigned EXE.
    Invoke-Project $cli @('/restore', '/t:Build', '/p:SkipILMergeOfNuGetExe=true')
    Invoke-Project $cli @('/t:ILMergeNuGetExe', '/p:MS_PFX_PATH=')
    $exe = Join-Path $buildDir.FullName 'VS15/NuGet.exe'
    if ([Reflection.AssemblyName]::GetAssemblyName($exe).GetPublicKeyToken().Length -ne 0) {
        throw 'Expected the merged NuGet.exe to have no strong-name token.'
    }
    $productVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe).ProductVersion
    if ($productVersion -cne $packageVersion) {
        throw "Expected NuGet.exe product version $packageVersion, found '$productVersion'."
    }
    $stagedExe = Join-Path $files.FullName 'NuGet.exe'
    Copy-Item -LiteralPath $exe -Destination $stagedExe
    Push-Location $files.FullName
    try {
        & $stagedExe help | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'The standalone NuGet.exe failed its help smoke test.' }
    } finally {
        Pop-Location
    }

    $corePackages = @(
        'NuGet.Build.Tasks', 'NuGet.Commands', 'NuGet.Common', 'NuGet.Configuration',
        'NuGet.Credentials', 'NuGet.DependencyResolver.Core', 'NuGet.Frameworks',
        'NuGet.LibraryModel', 'NuGet.PackageManagement', 'NuGet.Packaging',
        'NuGet.Packaging.Core', 'NuGet.ProjectModel', 'NuGet.Protocol', 'NuGet.Resolver',
        'NuGet.Versioning'
    )
    $packArgs = @('/restore', '/t:Pack', "/p:PackageOutputPath=$($packages.FullName)", '/p:IncludeSymbols=false')
    Invoke-Project $cli ($packArgs + '/p:SkipILMergeOfNuGetExe=true')
    foreach ($id in $corePackages) {
        # Pack rebuilds the project's declared target frameworks, including its project references.
        Invoke-Project "src/NuGet.Core/$id/$id.csproj" $packArgs
    }
    foreach ($id in (@('NuGet.CommandLine') + $corePackages)) {
        $archive = Join-Path $packages.FullName "$id.$packageVersion.nupkg"
        if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) { throw "Missing $archive" }
    }

    # The SDK consumes additional original-ID packages from the same compiled source.
    # This separate artifact is an internal build input for the SDK and installer.
    $sdkStage = $env:RELEASE_SDK_STAGE
    if ($sdkStage) {
        if (-not [IO.Path]::IsPathFullyQualified($sdkStage) -or
            -not (Test-Path -LiteralPath $sdkStage -PathType Container) -or
            (Get-ChildItem -LiteralPath $sdkStage -Force | Select-Object -First 1)) {
            throw 'RELEASE_SDK_STAGE must name an empty, existing absolute directory.'
        }
        $sdkPackages = @(
            'Microsoft.Build.NuGetSdkResolver', 'NuGet.Build.Tasks.Console',
            'NuGet.Build.Tasks.Pack', 'NuGet.CommandLine.XPlat', 'NuGet.Localization'
        )
        $sdkPackArgs = @('/restore', '/t:Pack', "/p:PackageOutputPath=$sdkStage", '/p:IncludeSymbols=false')
        foreach ($id in $sdkPackages) {
            Invoke-Project "src/NuGet.Core/$id/$id.csproj" $sdkPackArgs
            $archive = Join-Path $sdkStage "$id.$packageVersion.nupkg"
            if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) { throw "Missing SDK input $archive" }
        }

        foreach ($id in $corePackages) {
            Copy-Item -LiteralPath (Join-Path $packages.FullName "$id.$packageVersion.nupkg") -Destination $sdkStage
        }
        $receipt = [ordered]@{
            component = 'NuGet.Client'
            commit = (& git rev-parse HEAD)
            version = $packageVersion
            packages = @(Get-ChildItem -LiteralPath $sdkStage -Filter '*.nupkg' | Sort-Object Name | ForEach-Object {
                [ordered]@{
                    file = $_.Name
                    sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
                }
            })
        }
        if ($receipt.packages.Count -ne ($corePackages.Count + $sdkPackages.Count)) {
            throw 'The SDK package artifact is incomplete.'
        }
        $receipt | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $sdkStage 'receipt.json') -Encoding utf8NoBOM
    }

    $cliPackage = [IO.Compression.ZipFile]::OpenRead((Join-Path $packages.FullName "NuGet.CommandLine.$packageVersion.nupkg"))
    try {
        $entry = $cliPackage.GetEntry('tools/NuGet.exe')
        if (-not $entry) { throw 'The CLI package is missing tools/NuGet.exe.' }
        $stream = $entry.Open()
        try {
            $packagedHash = (Get-FileHash -Algorithm SHA256 -InputStream $stream).Hash
        } finally {
            $stream.Dispose()
        }
        if ($packagedHash -ne (Get-FileHash -Algorithm SHA256 -LiteralPath $stagedExe).Hash) {
            throw 'The CLI package contains a different NuGet.exe from the smoke-tested executable.'
        }
    } finally {
        $cliPackage.Dispose()
    }
} finally {
    [IO.File]::WriteAllBytes($globalJson, $originalJson)
}
