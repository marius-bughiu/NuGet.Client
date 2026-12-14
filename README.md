# Forever CLR for .NET 8 · NuGet client

Forever CLR is an independent, open-source project that maintains .NET 8 after Microsoft's end of support by backporting applicable security fixes. This repository builds the Windows `NuGet.exe` and client libraries. A project can reference `Forever.NuGet.Protocol` and load the original `NuGet.Protocol` assembly.

The servicing branch here is [`net8-servicing`](https://github.com/marius-bughiu/NuGet.Client/tree/net8-servicing). Each stable .NET `10.0.P` servicing release maps to one Forever CLR `8.0.(100 + P)` release after all applicable advisories are resolved. For example, `10.0.16` maps to `8.0.116`. The SDK keeps its own feature-band version. Public NuGet packages use the `Forever.` prefix and preserve upstream assembly names. [Version policy](https://github.com/marius-bughiu/dotnet#release-versions)

[Download Forever CLR releases](https://github.com/marius-bughiu/dotnet/releases) · [Track this component’s advisories](https://github.com/marius-bughiu/NuGet.Client/issues?q=is%3Aissue+label%3Anet8-servicing) · [Build this component](https://github.com/marius-bughiu/NuGet.Client/blob/net8-servicing/.github/fork-release/build.md)

---

## Upstream project documentation

![NuGet logo](https://raw.githubusercontent.com/NuGet/Home/dev/meta/resources/nuget.png)

-----

# NuGet Client Tools

This repo contains the following clients:

- [NuGet CLI](https://docs.microsoft.com/nuget/tools/nuget-exe-cli-reference)
- [NuGet Package Manager for Visual Studio](https://docs.microsoft.com/nuget/tools/package-manager-ui)
- [PowerShell CmdLets](https://docs.microsoft.com/nuget/tools/powershell-reference)
- [NuGet functionality for dotnet.exe](https://docs.microsoft.com/en-us/dotnet/core/tools/dotnet)

## Open Source Code of Conduct

This project has adopted the [Microsoft Open Source Code of Conduct](https://opensource.microsoft.com/codeofconduct/). For more information see the [Code of Conduct FAQ](https://opensource.microsoft.com/codeofconduct/faq/) or contact [opencode@microsoft.com](mailto:opencode@microsoft.com) with any additional questions or comments.

## Getting Started guide

For how to contribute to this repo follow the [Contributing doc](CONTRIBUTING.md).

## NuGet/Home repo

The [NuGet/Home](https://github.com/nuget/Home) repo is the starting point for all things NuGet. It has the [issue tracker](https://github.com/nuget/home/issues) and [basic information](https://github.com/nuget/home) about all things NuGet. Make sure to consult it before beginning your journey through NuGet code.

## Feedback

File NuGet.Client bugs in the [NuGet/Home](https://github.com/nuget/home/issues).

## License

Unless explicitly stated otherwise all files in this repository are licensed under the License in the root repository
