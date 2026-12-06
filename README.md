# Animation Tools

Windows tools for extracting animation frames, converting PNG sequences or GIFs to MP4, and combining GIFs into shareable animated grids.

## Windows setup

1. Download and extract the toolbox ZIP for your version from [GitHub Releases](https://github.com/DrakeHamString/ffmpeg-gif-toolbox/releases).
2. Use the [official FFmpeg download page](https://ffmpeg.org/download.html#build-windows) and choose a Windows build. The FFmpeg project publishes source code and lists third-party Windows builds. One option is the [Windows essentials ZIP from Gyan](https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip).
3. Extract `bin\ffmpeg.exe` from that archive and place it beside `animation_tools.bat`. Keep `env.yaml` beside the batch file if the version includes it.
4. Double-click `animation_tools.bat`. You can also drop a supported input file onto it.

Start the latest release with [animation_tools.bat](0.10/animation_tools.bat). Run the batch file from an older version folder to use that release and its settings. The [cumulative changelog](0.10/CHANGELOG.md) covers the project from the first combined interface onward.

| Version | Berlin time | Main change | Source |
|---|---|---|---|
| [0.1](0.1/CHANGELOG.md) | 2026-12-05 09:06:08 | First combined interface | Reconstructed from a startup test. Originally in German, later translated for the archive. |
| [0.2](0.2/CHANGELOG.md) | 2026-12-05 09:57:28 | English interface and grid layout | Original batch file from the initial script folder |
| [0.3](0.3/CHANGELOG.md) | 2026-12-05 12:14:59 | Buffered animated preview | Reconstructed from a preview test |
| [0.4](0.4/CHANGELOG.md) | 2026-12-05 12:49:31 | Home window and independent tools | Complete batch file |
| [0.5](0.5/CHANGELOG.md) | 2026-12-05 16:26:37 | Multiple grids, GIF selection and YAML settings | Complete batch file |
| [0.6](0.6/CHANGELOG.md) | 2026-12-05 16:46:24 | Window startup and resizing | Reconstructed from a window test |
| [0.7](0.7/CHANGELOG.md) | 2026-12-06 12:25:30 | Dockable preview and GIF settings | Original snapshot immediately before the archive was created |
| [0.8](0.8/CHANGELOG.md) | 2026-12-06 16:02:56 | Versioned project archive | First release numbered at publication |
| [0.9](0.9/CHANGELOG.md) | 2026-12-06 16:11:27 | English documentation, archive texts and release tools | Published release |
| [0.10](0.10/CHANGELOG.md) | 2026-12-06 16:41:32 | Native GIF timing, palette-aware backgrounds and input management | Release snapshot |

Historical timestamps come from the surviving files. Where an intermediate batch file was unavailable, the changelog identifies the test or preview that records the change. Versions 0.1–0.4 store their defaults in the batch file. The archived YAML files for 0.5 and 0.6 were generated from those versions’ embedded defaults.

## Grid timing and backgrounds

Leave **From GIFs** checked to preserve input timing. When rates differ, choose **Keep original timing** to synchronize complete loops, or click a detected rate to apply it to every GIF. Clear **From GIFs** to enter a rate manually. With three frames at 6 FPS and two at 4 FPS, one shared loop lasts half a second and contains six frames at 12 FPS. **Interpolate frames** applies the selected method to each input at the target FPS.

Use **Palette...** beside **Background Color** to choose a color already present in every grid. Enable **Edit each grid separately** to choose from the selected grid instead. **Manage input GIFs...** lets you click a tile to edit its square background. A six-digit hexadecimal suffix such as `walk_FFA040.gif` enables that color automatically. Clear the individual background checkbox to use the grid background. After renaming or replacing files, click **Refresh**.

## Shared FFmpeg executable

Each version folder contains an NTFS hard link named `ffmpeg.exe` pointing to the same file as the executable in the project root. The tools find FFmpeg next to their batch file. Windows Explorer can count its size once per path when displaying folder totals. To list the links, run `fsutil hardlink list ffmpeg.exe` from the project root.

Copying or unpacking version folders can create separate copies. To restore a missing link on a new NTFS volume, put one copy of FFmpeg in the project root, then run the following command for the appropriate version. Editing the executable through any hard link changes the file used by every linked version.

```powershell
New-Item -ItemType HardLink -Path .\0.10\ffmpeg.exe -Target (Resolve-Path .\ffmpeg.exe)
```

## Create a release

Edit and test the batch file and YAML in the project root. Run the release script with one English entry per change. It creates the next numbered folder, copies the batch file and settings, links FFmpeg and appends the new entries to the previous changelog with a Berlin timestamp. Then add the release to the table above and update the links to the latest release.

```powershell
.\New-Version.ps1 -Changes 'First change', 'Second change'
```
