"""Exercise package source mapping in an isolated .NET 8 SDK with only local feeds."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile

root, version, assembly = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
with tempfile.TemporaryDirectory() as temp:
    here = Path(temp).resolve()
    sdk = here / "dotnet"
    sdk.mkdir()
    shutil.copy2(root / "dotnet", sdk)
    for folder in ("host", "shared", "packs", "sdk-manifests"):
        (sdk / folder).symlink_to(root / folder, target_is_directory=True)
    target = sdk / "sdk" / version
    shutil.copytree(root / "sdk" / version, target)
    shutil.copyfile(assembly, target / "NuGet.Configuration.dll")
    if (target / "NuGet.Configuration.dll").read_bytes() != assembly.read_bytes():
        raise RuntimeError("The SDK did not receive the fork's configuration assembly")
    env = dict(os.environ, DOTNET_ROOT=str(sdk), DOTNET_CLI_HOME=str(here),
               DOTNET_CLI_TELEMETRY_OPTOUT="1", DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE="1",
               DOTNET_NOLOGO="1", LANG="tr_TR.UTF-8", DOTNET_CLI_UI_LANGUAGE="en-US")
    sources = {"exact": "ImageKit", "prefix": "ImageKit*", "all": "*"}
    ids = {"imagekit": "exact", "ImageKit.Tools": "prefix", "Other": "all"}
    refs = ""
    for name in sources:
        (here / name).mkdir()
    for package, source in ids.items():
        # A higher patch in the less specific feed makes ambiguous selection observable.
        feeds = [(source, "1.0.0")]
        if source != "all":
            feeds.append(("prefix" if source == "exact" else "all", "1.0.1"))
        for feed, release in feeds:
            with ZipFile(here / feed / f"{package}.{release}.nupkg", "w") as archive:
                archive.writestr(f"{package}.nuspec", f"<package><metadata><id>{package}</id><version>{release}</version><authors>Test</authors><description>Local test</description></metadata></package>")
                archive.writestr("lib/net8.0/_._", "")
        refs += f'<PackageReference Include="{package}" Version="1.*" />'
    project = here / "Check.csproj"
    project.write_text(f'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup><ItemGroup>{refs}</ItemGroup></Project>')
    for order, names in enumerate((list(sources), list(reversed(sources)))):
        cache = here / f"packages-{order}"
        feeds = "".join(f'<add key="{name}" value="{name}" />' for name in names)
        mapping = "".join(f'<packageSource key="{name}"><package pattern="{sources[name]}" /></packageSource>' for name in names)
        config = here / "NuGet.Config"
        config.write_text(f'<configuration><packageSources><clear/>{feeds}</packageSources><packageSourceMapping>{mapping}</packageSourceMapping></configuration>')
        subprocess.run([sdk / "dotnet", "restore", project, "--configfile", config, "--packages", cache,
                        "--force", "--no-cache", "-p:NuGetAudit=false"], env=env, cwd=here, check=True)
        for package, source in ids.items():
            versions = [item.name for item in (cache / package.lower()).iterdir() if item.is_dir()]
            if versions != ["1.0.0"]:
                raise RuntimeError(f"{package} expected 1.0.0 from {source}, restored {versions}")
            meta = cache / package.lower() / "1.0.0/.nupkg.metadata"
            selected = Path(json.loads(meta.read_text(encoding="utf-8-sig"))["source"]).resolve()
            if selected != here / source:
                raise RuntimeError(f"{package} expected {source}, restored from {selected}")
            print(f"{version} order {order}: {package} from {source}")
