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
