"""Build the unsigned Microsoft Store MSIX.

From an x64 Visual Studio developer prompt with the Windows SDK on PATH:
    build.cmd
    python -m pip install Pillow
    python build_store.py
"""
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

from PIL import Image

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
MANIFEST = r"""<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10" xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10" xmlns:desktop="http://schemas.microsoft.com/appx/manifest/desktop/windows10" xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities" IgnorableNamespaces="uap desktop rescap">
  <Identity Name="EB9813E2.FemtoWaveQuickShot" Publisher="CN=D3D279F3-1E66-46A1-A0EA-738D940A7F55" Version="{version}" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>FemtoWave QuickShot</DisplayName>
    <PublisherDisplayName>飛秒波</PublisherDisplayName>
    <Logo>Assets\Logo50.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.19045.0" MaxVersionTested="10.0.26100.0" />
  </Dependencies>
  <Resources>
    <Resource Language="en-US" />
    <Resource Language="zh-TW" />
    <Resource Language="zh-CN" />
  </Resources>
  <Applications>
    <Application Id="QuickShot" Executable="QuickShot.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="FemtoWave QuickShot" Description="Screen capture and recording" BackgroundColor="transparent" Square150x150Logo="Assets\Logo150.png" Square44x44Logo="Assets\Logo44.png" />
      <Extensions>
        <desktop:Extension Category="windows.startupTask" Executable="QuickShot.exe" EntryPoint="Windows.FullTrustApplication">
          <desktop:StartupTask TaskId="QuickShotStartup" Enabled="false" DisplayName="FemtoWave QuickShot" />
        </desktop:Extension>
      </Extensions>
    </Application>
  </Applications>
  <Capabilities>
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>"""


def main():
    exe = BUILD / "QuickShot.exe"
    if not exe.is_file():
        raise SystemExit("Run build.cmd first.")
    version = subprocess.check_output(
        ["powershell.exe", "-NoProfile", "-Command",
         "(Get-Item -LiteralPath './build/QuickShot.exe').VersionInfo.FileVersion"],
        cwd=ROOT, text=True
    ).strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError(f"Unexpected QuickShot version: {version}")
    version += ".0"
    output = BUILD / f"QuickShot-{version}-x64.msix"
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        staging = Path(temp) / "payload"
        assets = staging / "Assets"
        assets.mkdir(parents=True)
        (staging / "QuickShot.exe").write_bytes(exe.read_bytes())
        (staging / "LICENSE").write_bytes((ROOT / "LICENSE").read_bytes())
        with Image.open(ROOT / "QuickShot.ico") as icon:
            for size in (44, 50, 150):
                image = icon.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
                image.save(assets / f"Logo{size}.png")
        (staging / "AppxManifest.xml").write_text(
            MANIFEST.replace("{version}", version), encoding="utf-8"
        )
        package = Path(temp) / output.name
        subprocess.run(["makeappx.exe", "pack", "/d", staging, "/p", package], check=True)
        with zipfile.ZipFile(package) as archive:
            for path in staging.rglob("*"):
                if path.is_file() and archive.read(path.relative_to(staging).as_posix()) != path.read_bytes():
                    raise ValueError(f"Packaged file differs: {path.name}")
        package.replace(output)
    print(output)


if __name__ == "__main__":
    main()