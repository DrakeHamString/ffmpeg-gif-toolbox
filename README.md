# FFmpeg GIF Toolbox

FFmpeg GIF Toolbox is a Windows app for extracting animation frames, converting PNG sequences and GIFs to video, and turning folders of GIFs and still images into animated grids and demo reels. Everything starts from one batch file.

## Quick start

1. Download [animation_tools.bat](animation_tools.bat) using GitHub’s download button and save it in a writable folder.
2. Double-click the batch file. It creates `env.yaml` beside itself with the default settings.
3. If `ffmpeg.exe` is missing, approve the FFmpeg Essentials download when prompted. The app shows the archive size and download source, shows the download progress, total size, remaining data, average speed and estimated time, checks the published SHA-256 checksum, and keeps only `ffmpeg.exe` beside the batch. An existing executable is reused.
4. Choose a tool from the launcher. Use the file and folder pickers, or drop an input onto the launcher or a tool button. Choose the output path and click **Run**.

The app uses Windows PowerShell, Windows Forms and FFmpeg. It needs no installer or administrator access in a writable folder. First-run downloading requires internet access. For offline or manual setup, extract `ffmpeg.exe` from a Windows build and place it next to the batch. [Official FFmpeg download page](https://ffmpeg.org/download.html#build-windows) · [Gyan Windows builds](https://www.gyan.dev/ffmpeg/builds/)

To update, replace the batch in the same folder. The app migrates `env.yaml`, keeping existing settings and Reel profiles while adding missing defaults. If YAML validation fails, startup offers a backed-up reset, temporary defaults, or cancellation. Edit the English settings file to change defaults between sessions.

## Screenshots

Launcher Window

<img width="692" height="407" alt="image" src="https://github.com/user-attachments/assets/1e652542-c0ff-4af2-b1d4-cd22eefa0b15" />

Grid Window

<img width="1523" height="972" alt="image" src="https://github.com/user-attachments/assets/cf81040b-415b-441e-861e-19fe23cd90e0" />

Demo Reel Window

<img width="1232" height="822" alt="image" src="https://github.com/user-attachments/assets/6eac7d45-16da-44c1-a2cf-5d982927e7af" />



## Feature list

### Launcher and shared controls

- Four independent tool windows can stay open at the same time. The launcher accepts drag-and-drop input and passes it to the selected tool.
- Input and output pickers, editable paths, suggested output names, and confirmation before creating missing output folders or overwriting files. The Grid tool also offers a direct overwrite action.
- Compact numeric inputs, validation, color pickers and editable HEX values where applicable, plus focused FFmpeg error dialogs.

### Animation to PNG Frames

- Extract numbered PNG frames from animation and video inputs using FFmpeg.
- Keep source timing when extracting frames and preserve transparency where present.
- Choose the output folder and base filename for the numbered sequence.

### PNG Sequence to MP4

- Select the first numbered PNG. Keep the remaining files in the same folder with the same numbering scheme and consecutive numbers.
- Set output size, FPS, proportional padding and background color. Rectangular inputs keep their aspect ratio and are centered on the square canvas.
- Optionally hold the final frame by appending copies. Choose the default H.264 encoder or AV1.

### GIF to MP4

- Convert a single animated GIF to MP4 and composite transparent areas over a configurable background color.
- Optionally append copies of the final frame. Choose the default H.264 encoder or AV1.

### GIF Grid

Open a folder of GIF, PNG, JPG or JPEG files. The tool sorts by filename, places the selected media into the grid, and keeps still images on screen throughout the animation.

- **Layout.** Choose rows, columns, image size and padding. Match outer padding to the gaps, set horizontal and vertical alignment, or reserve empty cells with **Custom Layout**. Fit mixed aspect ratios or crop still images to fill their tiles. Illustrated anti-aliasing methods can apply to downscaled stills and optionally to GIFs.
- **Input management.** Browse animated tiles and select files using individual, range or bulk selection. Set a background for one input or all inputs using a color picker, HEX code or palette. A six-digit HEX suffix in a filename can supply a background automatically.
- **Split inputs.** In **Manage input images**, click **Split selected GIF(s)** to preview the first selected image. Use the buttons above it for vertical cuts and the buttons to its left for horizontal cuts. Two vertical cuts and one horizontal cut create a 3×2 group of six pieces. The pieces retain the source timing, appear as separate tiles and stay together wherever the grid has room. Oversized groups wrap. **Reset cuts** restores the unsplit image when applied. Splits last for the current tool session and leave source files intact.
- **Input order.** In **Manage input images**, click the arrow at either edge of a tile to move the image by one position. A split group has a left arrow on its first piece and a right arrow on its last piece. These arrows move the entire group and preserve the checkboxes. Click **Apply** to keep the new order for the current tool session.
- **Multiple grids.** Split larger selections into numbered grids. The preview lists every grid and lets you choose which ones to export. Preserve the original numbers when skipping grids or renumber the exports consecutively. Number padding follows the grid count.
- **Timing.** Preserve GIF frame delays, including mixed or fractional rates, or enter a uniform rate. The grid repeats inputs to a shared loop. Optional interpolation offers different methods and a target FPS. MP4 and WebM support a repeat count, and final-frame cloning adds a hold at the end.
- **Formats and transparency.** Export MP4, GIF or WebM. MP4 uses an opaque background. WebM supports graded alpha, and GIF uses a single transparent palette entry. Enter the global background as RGB or RRGGBBAA in HEX. Transparent backgrounds disable MP4. Video settings include lossless, constant quality/CRF, target bitrate and AV1 where compatible.
- **GIF encoding.** Match color limits to the source palettes, inspect the distinct-color count and dithering guidance, or choose an explicit limit and palette mode. The dithering selector shows visual examples. Global or per-grid GIF settings have independent saved state during the session and can be reset to the detected defaults.
- **Palette editing.** Browse palette swatches, including colors shared by all grids. Select a hue range in a color histogram, or select individual sampled colors for small palettes. Use a minimum frequency to reduce the number of displayed candidates. Preview a selection once or live before applying it.
- **Animated preview.** Dock or detach the preview, switch among grids, and compare rendered output with the source. Toggle the background swatch, overall dimensions and tile measurements. Hold the export-view button for a guide-free preview. See frames, FPS, loop time, total duration and file size or an estimate.
- **FFmpeg command.** Open a live, copyable Windows Command Prompt command for the current grid. Input groups are color-coded, and edits briefly highlight changes.

### Splitting and ordering grid inputs

- Open **Manage input images**, select GIF, PNG or JPEG files and click **Split selected GIF(s)**. The animated preview shows the first selected input. Use the controls above the preview for vertical cuts and the controls on the left for horizontal cuts. Two vertical cuts and one horizontal cut create six tiles in a 3×2 group.
- Split pieces keep the original timing and stay together wherever the grid has room. Oversized groups wrap. **Reset cuts** restores the unsplit image after applying.
- Use the arrows on a tile’s left and right edges to move it. For split groups, the left arrow appears on the first piece and the right arrow on the last piece. Either arrow moves the whole group. The checkboxes keep their state.
- Click **Apply** to commit splits and ordering for the current tool session. Source files remain unchanged.

### Demo Reels

Open **Create Demo Reel Video** from the Grid window. Select a template, adjust the reel in the live preview, and export to MP4 or WebM.

- **Templates.** Filmstrip, Double filmstrip, Diagonal wall, Grid and Custom Video Input. The Grid template uses the currently selected grid and its settings. Its template thumbnail shows the configured rows, columns, spacing, and enabled and occupied cells. Custom Video Input sequences one or more clips and supports source or custom dimensions, aspect lock, crop-to-fill and stretch.
- **Layout and artwork.** Animated template thumbnails, draggable strip and main-image layout, strip angle and size, linked positions and frames for double strips, diagonal row stagger, wall opacity and corner vignette. Adjust or hide the frame, or use a custom PNG/GIF overlay. Add a translucent copy of the active image behind the main image with optional size and position variation. Under **Image shadow / glow**, choose a layer or apply the effect to all Main images. Adjust its color, reach, intensity and style.
- **Backgrounds and transitions.** Solid color, PNG/JPEG, looping video or GIF, or a transparent WebM background. Choose Cut, Crossfade, Slide, Glitch, Flash, Pixel Burn or Laser Wipe. Glitch offers Classic, Block scramble, Horizontal tearing and RGB split. Laser Wipe offers an editable color and eight directions. Under **Image backdrop → Follow**, Double Filmstrip can follow either Main. In a custom template, select an image layer or let the backdrop follow the frontmost Main or carousel automatically. The backdrop can use the selected source's transition.
- **Preview.** Use the **Preview / Result** switch to choose a cached placeholder image or the animated reel with its source media. Both views show the selected filters. Jumping grids show a placeholder for every configured slot in Preview. In Result, unfilled slots stay empty.
- **Create your own.** Open the sandbox between the template list and the Profiles group. Add layers from its dropdown, including moving strips, lists and grids with a jumping selection frame, single images, carousels, color panels and captions. Layouts with a Main image create two linked layers that can be positioned independently. Removing either removes the pair.
- **Layer controls.** The top layer in the list renders in front. Drag a layer or use its resize and rotation handles. **Tilt** tilts the layer forward or backward. **Distort corners** provides a separate draggable anchor at each corner. Set position, size, direction, order, opacity and relevant grid dimensions in the inspector. List and strip spacing starts from GIF Grid padding. **Lock grid proportions** keeps Jumping Grid cells square by default. Turn off **Page through remaining images** to restrict that grid and its linked Main to the first page. In the layout editor, single images appear at half opacity over their numbered placeholders. If a saved image is missing, choose a replacement in the editor.
- **Layer speeds and duration.** Adjust each timed layer in the Reel options while watching **Result**. For **Full revolutions**, choose one layer or the shared cycle. **Suggest shorter loops** offers speed adjustments up to 15% that stay within the configured loop limit. If a shared loop cannot be shortened within those settings, choose one reference layer. Other layers can then cut at the loop point.
- **Text and carousel transitions.** Select any part of a caption or multiline text to change its font, size, color, bold, italic, underline or strikethrough. The editor displays black text on white while the preview shows the chosen text colors. In a Text layer, Enter and Shift+Enter insert a line break. Set paragraph alignment and an optional colored outline with adjustable thickness for the layer. Image carousel transitions are available under **Production settings → Transitions**.
- **Main images and frames.** Move, resize and rotate Main images in the built-in layout editor. Double Filmstrip can move the two Main images independently and uses a shared speed for both strips. Its overlay guide shows each frame's dimensions. Diagonal Wall can anchor its vignette to a fixed corner or to the corner nearest its Main. Use the layer list to place a Main above its strip or rearrange the other elements. Visibility, color, size and the PNG/GIF overlay apply to all selection frames. Choose whether each frame appears in front of its strip or behind it. Set separate transitions for Main images in **Production settings → Transitions**. Laser Wipe offers eight preset buttons and a custom angle.
- **Timing.** Choose 10, 15, 25, 30, 50 or 60 FPS, or enter a custom rate. Set strip speed by loops of the first GIF, seconds per full revolution, or a speed slider with manual input. Export a perfect loop, a selected number of revolutions or a fixed duration. See the duration before exporting, get nearby speed and layout suggestions, and optionally clone the final frame. Long perfect loops prompt for confirmation.
- **Audio.** Add an external audio track, repeat it or pad it to the video length, use the whole audio track, or align audio and video into a shared perfect loop.
- **Video filters.** Stack and reorder CRT, VHS, Handheld LCD, Amber Terminal, Arcade RGB, Synthwave, Comic Print, Grayscale, Sepia, Pixelate, 90s Home Video, Oscilloscope, Lens Refraction, Bloom, Glitch, Laboratory Oscilloscope, Laser Show, LED Wall, and Brightness and Contrast. Filters have independent controls. CRT includes curvature, scanlines, vignette, animated imperfections, borderless fill with curvature, and an optional transparent WebM border. Neon Blueprint adds bright contours and a technical grid. Prism Mirror folds the image into rotating mirror segments. Liquid Glass bends it through moving ripples and caustics. Film Burn adds drifting light leaks and grain. Holographic Foil sweeps a rainbow sheen over the highlights with a choice of five patterns. **Through a crystal** bends the image through facets. **Crystal reflection** mirrors it in polished facets. **Glass inclusions** uses hue, brightness, saturation or all input colors to apply faceted glass with adjustable coverage. Choose the shape, arrangement, count, refraction and lighting of the facets. The filter picker lists Brightness and contrast first, then the remaining filters alphabetically. The active stack applies in its chosen order.
- **Export and GPU.** Export 720p or 1080p, with custom resolutions in Custom Video Input and dedicated vertical presets. Choose lossless, constant quality or target bitrate. Supported filters and media blending can use OpenCL automatically. Compatible exports can use NVIDIA NVENC, Intel Quick Sync or AMD AMF. Software handles unsupported devices, codecs and export modes. The export shows progress and estimated time remaining.
- **Social video.** Vertical presets for Instagram, Facebook, YouTube Shorts, TikTok, X and Bluesky. Where available, choose the posting route and standard or Premium limits. The tool checks the configured duration and any known file-size limit and asks before cutting a reel.
- **Profiles.** Save named profiles in `env.yaml` or choose a saved name to replace. Load a profile from the current template or browse all templates in the same dialog. Loading switches to the profile’s template and restores a missing custom template from the profile. Template and profile changes offer to save edits before continuing.

## Disclaimer

This project was created by using Codex.

## Version history

See [GitHub Releases](https://github.com/DrakeHamString/ffmpeg-gif-toolbox/releases) for downloads and release notes.
