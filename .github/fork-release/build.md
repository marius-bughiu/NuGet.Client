# Building the NuGet client fork

Run `build.ps1` with PowerShell 7.3 or later on a Windows x64 runner with Visual Studio 2022 MSBuild 17.8 or later, the .NET Framework 4.7.2 targeting pack, and a .NET 8 SDK. Checkout the source with its submodules. Restore uses the public feeds configured in `NuGet.Config`. Set `RELEASE_STAGE` to an empty, absolute directory.

The script builds the Windows CLI through the upstream project’s ILMerge target. It checks the resulting executable’s product version and runs its help command. It stages `files/NuGet.exe`, the `NuGet.CommandLine` package, and the core client libraries used by restore, packaging, and package management. These include `NuGet.Protocol`, `NuGet.Packaging`, and their NuGet library dependencies. The release scope excludes the Visual Studio extension, SDK-wide integration, and Authenticode signing.

With an empty `packageVersion` in the adjacent `version.json`, MSBuild supplies the version from upstream `build/config.props` and the recorded assembly build number. For a servicing release, commit a new `packageVersion` or set `FORK_NUGET_PACKAGE_VERSION` for one run. The same value labels the packages and the EXE product information. This override leaves the CLR assembly version and public-key identity under the project's existing settings. Use a new package version before publishing changed bytes.
