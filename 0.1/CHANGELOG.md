# Animation Tools – cumulative changelog

Versions 0.1–0.7 were numbered retrospectively. Their timestamps come from the modification times of the surviving source files. Intermediate dates and times come from test scripts, outputs and preview images, supplemented by the project history. Changes without a surviving standalone batch file are listed under the next archived build. All times use Europe/Berlin.

## 0.1 · 2026-12-05 09:06:08 +01:00 · First combined interface

- Combined animation_to_frames.bat, convert_to_telegram.bat, gif_to_mp4.bat and GIF_to_grid.bat into a single German-language interface. The archived reconstruction has since been translated into English.
- One window provided input and output pickers, suggested paths, drag and drop, background color and a configurable number of last-frame copies. The batch file looked for FFmpeg in its own folder.
- Reconstructed from launcher-test.bat. The automated conversion test and its hard-coded FFmpeg path were removed.
