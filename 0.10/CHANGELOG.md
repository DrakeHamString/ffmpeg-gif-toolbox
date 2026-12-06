# Animation Tools – cumulative changelog

Versions 0.1–0.7 were numbered retrospectively. Their timestamps come from the modification times of the surviving source files. Intermediate dates and times come from test scripts, outputs and preview images, supplemented by the project history. Changes without a surviving standalone batch file are listed under the next archived build. All times use Europe/Berlin.

## 0.1 · 2026-12-05 09:06:08 +01:00 · First combined interface

- Combined animation_to_frames.bat, convert_to_telegram.bat, gif_to_mp4.bat and GIF_to_grid.bat into a single German-language interface. The archived reconstruction has since been translated into English.
- One window provided input and output pickers, suggested paths, drag and drop, background color and a configurable number of last-frame copies. The batch file looked for FFmpeg in its own folder.
- Reconstructed from launcher-test.bat. The automated conversion test and its hard-coded FFmpeg path were removed.

## 0.2 · 2026-12-05 09:57:28 +01:00 · English interface and grid layout

- The English interface presented the tools in this order: frame extraction, PNG sequence conversion, GIF conversion and grid export. Added PNG numbering guidance, HEX fields and the Windows color picker. Removed the default window icon.
- The PNG sequence border scaled with the input dimensions. Tests on December 5 at 09:18 covered square and rectangular inputs.
- GIF-to-MP4 conversion gained a background color for transparent areas. Grid export supported a fixed tile count, empty slots, skipping excess files and a layout diagram. Inputs were sorted by filename. Test outputs date to December 5 at 09:28.
- Layout experiments included collapsible groups, colored sections, lines and hatched separators. Later revisions used spaced groups with headings, wrapping label-and-field pairs, aligned inputs, dotted leaders, units and clearer drag-and-drop guidance.
- Original batch file from the initial script folder, where it was named “animation tools.bat”. The archive uses the standard filename.

## 0.3 · 2026-12-05 12:14:59 +01:00 · Animated grid preview

- Renamed “Border” to “Padding”. Column and row sliders covered 1–5, and the padding slider reached 25% of GIF size. Text fields accepted larger values and flagged invalid entries.
- GIFs kept their proportions with the longest side fitted to the tile. Animations with different frame counts repeated to their least common multiple. A December 5 test at 11:51 verified the shared loop.
- The preview showed tiles, padding, gaps, overall dimensions and GIF content. Animation gained frame information, a vertical color swatch and buffering to prevent flicker. FFmpeg errors were shortened to the relevant messages.
- Reconstructed from verify-buffered-preview.ps1 and a batch launcher from the same period. The normal form startup replaced the embedded test sequence.

## 0.4 · 2026-12-05 12:49:31 +01:00 · Home window and independent tools

- Following experiments with translucent rendering, dimensions moved outside the image and GIFs retained their original colors. Preview artifacts date to December 5 at 12:19 and 12:23.
- Run could create missing output folders after confirmation. A test folder dates to December 5 at 12:31.
- Each Home button opened its tool in a separate window so tools could run concurrently. “GIF Size” referred to the longest side of a GIF in the grid.
- Complete version from rebuild-animation.bat. Two instrumented Home copies were used for startup tests on December 5 at 12:48 and 12:49.

## 0.5 · 2026-12-05 16:26:37 +01:00 · Multiple grids and GIF selection

- December 5, 12:54–13:08 — Added horizontal and vertical alignment, initially with dropdowns and later with selectable icon buttons. Radio buttons selected GIF or MP4 output.
- December 5, 13:19–13:24 — Added checks for inputs, paths and filenames, protected existing outputs and improved error handling. Startup settings moved to env.yaml. The program was named animation_tools.bat.
- December 5, 13:37–13:50 — The outer padding could match the gap between tiles. More compact dimension lines were distributed across tiles and gained dotted guides.
- December 5, from 14:05 — Tested a modern color picker. Selection problems prompted a return to the native Windows dialog.
- December 5, 15:50–15:59 — Added numbered grids, empty trailing slots and numbering widths based on the grid count. The animated GIF selector supported individual checkboxes, Select All, Clear Selection and Shift-click ranges.
- December 5, 16:11–16:26 — Added a resizable preview, flicker-free animated selection tiles and a selection count. “All grids” included the first grid, controlled the main preview and supported smooth mouse-wheel scrolling. The folder path appeared on startup. Multiple-grid export and 10 px padding became the defaults.
- Complete batch file from grid-performance-baseline.bat. The archived YAML was generated from this version’s embedded defaults.

## 0.6 · 2026-12-05 16:46:24 +01:00 · Window startup and resizing

- December 5, 16:37, 16:38 and 16:39 — Test builds preloaded the grid window, passed startup requests between processes and changed resize handling.
- December 5, 16:45–16:46 — The grid opened in front of Home, briefly raised itself and returned to normal window order. The preview resized while the user dragged the window edge.
- Reconstructed from grid-focus-540625e4971746eba3c92e0402aecd4a/animation_tools.bat. Removed the automated Home click, test timer and window-order check. The YAML came from the embedded defaults.

## 0.7 · 2026-12-06 12:25:30 +01:00 · Dockable preview and GIF settings

- December 5, 19:16 — Added frame interpolation with a target frame rate, shared loop duration and interpolation across the transition to the first frame.
- December 6, 09:42 — Added adaptive and bidirectional motion estimation, blending and frame repetition. GIF export offered per-frame or whole-animation palettes and nine dithering methods.
- December 6, 09:56 — Input palette analysis automatically selected the palette mode and color limit. Both could be overridden manually.
- December 6, 10:11–10:14 — Added dithering samples in the dropdown, made Floyd-Steinberg the default and added a second Run button for direct overwrites. Shared RGB colors counted once. Automatic palette sizes ranged from 2 to 256.
- December 6, 10:20–10:25 — Condensed the layout, then grouped options by purpose. The closed dithering field displayed at full height. Browse, Save as and both Run buttons returned to the right.
- December 6, 10:32 — The shorter preview side stayed at least 100 px. Dimension labels used the remaining space. Long grids could scroll.
- December 6, 10:54–11:01 — Added notices for raised color limits and recommended dithering. Numeric fields filtered typing and pasting. The PNG sequence window adjusted its height to avoid scrolling.
- December 6, 11:58 — Added per-grid export checkboxes, optional numbering gaps and separate GIF settings for each grid.
- December 6, 12:17 — Shared and individual settings survived mode changes. Reset applied to the active scope. The numbering-gap option was renamed and indented.
- December 6, 12:25 — Placed settings on the left and the preview and grid list on the right. Docking and undocking preserved the selected grid and export checkboxes.
- Original batch file and env.yaml from the final snapshot before the version archive was introduced.

## 0.8 · 2026-12-06 16:02:56 +01:00 · Versioned project archive

- Each release received a versioned folder and a dated cumulative CHANGELOG.md. Historical builds and intermediate changes were documented with their sources.
- Each version folder received an NTFS hard link to the central ffmpeg.exe. The batch file continued to use the executable in its own folder.
- The project root held the working copy, version index and release instructions. Conversion behavior matched version 0.7.

## 0.9 · 2026-12-06 16:11:27 +01:00

- Translated the README, release instructions and every archived changelog into English. Preserved historical timestamps and cumulative entries.
- Translated the labels, file dialogs and messages in the reconstructed 0.1 interface. Its original interface was German.
- Renamed the release tool to New-Version.ps1 and translated its Changes parameter and validation messages. Future release notes are written in English.

## 0.10 · 2026-12-06 16:41:32 +01:00

- Fit the options window to its controls when undocking the preview and restore its previous bounds and splitter when docking.
- Choose a grid background from sorted input palette colors. Shared backgrounds offer the intersection of all grids; separate mode uses the selected grid.
- Count distinct grid and individual GIF background colors in palette matching and report additional colors and compatible alternatives.
- Automatically disable dithering below the selected color limit and restore the preferred method when needed.
- Default to shared encoding and background settings and separate the scope checkbox from the reset button.
- Add Select all and Clear selection to the grid export list.
- Read GIF frame delays by default, offer detected rates or a manual override, and synchronize loop durations without changing native playback speed.
- Apply frame repetition or the selected interpolation method to each input before composing the grid.
- Manage optional square backgrounds for individual GIFs, including palette selection, bulk color changes and automatic colors from hexadecimal filename suffixes.
- Refresh input files in place and retain unchanged backgrounds, images and grid settings.
