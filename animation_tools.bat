@echo off
rem v1.12 release
setlocal DisableDelayedExpansion
set "ANIM_GUI_SCRIPT=%~f0"
set "ANIM_GUI_DROP=%~1"
set "ANIM_GUI_MODE="
set "ANIM_GUI_DEFAULTS="
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$source=[IO.File]::ReadAllText($env:ANIM_GUI_SCRIPT); try { & ([scriptblock]::Create(($source -split '(?m)^# POWERSHELL\r?$',2)[1])) } catch { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Animation Tools') }"
exit /b
# POWERSHELL
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$appVersion = '1.12'
$appTitle = "Animation Tools v$appVersion"
$scriptDir = [IO.Path]::GetDirectoryName($env:ANIM_GUI_SCRIPT)
$ffmpeg = Join-Path $scriptDir 'ffmpeg.exe'

function Read-StartupYaml([string]$content, [string]$filename, $defaults) {
    # This file uses two levels of mappings with scalar values.
    $result = @{}
    $section = ''
    $lineNumber = 0
    foreach ($line in ($content -split '\r?\n')) {
        $lineNumber++
        if ($line -match '^\s*(#.*)?$') { continue }
        $location = "${filename}:$lineNumber"
        if ($line -match '^([a-z_][a-z0-9_]*):\s*(#.*)?$') {
            $section = $Matches[1]
            if ($defaults -and $section -ne 'demo_reel_profiles' -and -not $defaults.ContainsKey($section)) { throw "$location - Unknown section '$section'." }
            if ($result.ContainsKey($section)) { throw "$location - Duplicate section '$section'." }
            $result[$section] = @{}
            continue
        }
        if (-not $section -or $line -notmatch '^ {2}([a-z_][a-z0-9_]*):\s*(.*?)\s*$') {
            throw "$location - Expected a section or a setting indented by two spaces."
        }
        $key = $Matches[1]
        $raw = $Matches[2]
        if ($defaults -and $section -ne 'demo_reel_profiles' -and -not $defaults[$section].ContainsKey($key)) { throw "$location - Unknown setting '$section.$key'." }
        if ($result[$section].ContainsKey($key)) { throw "$location - Duplicate setting '$section.$key'." }
        if ($section -eq 'demo_reel_profiles') {
            # Profiles are YAML flow mappings saved and read by the Demo Reels window.
            $value = $raw
        } elseif ($raw -match "^'((?:[^']|'')*)'\s*(?:#.*)?$") {
            $value = $Matches[1].Replace("''", "'")
        } elseif ($raw -match '^("(?:[^"\\]|\\.)*")\s*(?:#.*)?$') {
            try { $value = (ConvertFrom-Json -InputObject ('{"value":' + $Matches[1] + '}')).value }
            catch { throw "$location - Invalid quoted value. Use single quotes for Windows paths." }
        } elseif ($raw -and $raw[0] -notin "'", '"', '#') {
            $value = ($raw -replace '\s+#.*$', '').Trim()
        } else { throw "$location - Expected a value for '$section.$key'." }
        $result[$section][$key] = @{ Value = $value; Location = $location }
    }
    return $result
}

$motionModes = [ordered]@{
    'Motion adaptive' = 'mi_mode=mci:mc_mode=aobmc:vsbmc=1'
    'Motion bidirectional' = 'mi_mode=mci:me_mode=bidir:mc_mode=aobmc:vsbmc=1'
    'Blend' = 'mi_mode=blend'
    'Repeat frames' = 'fps'
}
$gifPalettes = [ordered]@{ 'Auto' = ''; 'Per frame' = 'single'; 'Whole animation' = 'full' }
$gifColorLimits = [ordered]@{ 'Auto' = 256 }
foreach ($limit in 2,4,8,16,32,64,128,256) { $gifColorLimits[[string]$limit] = $limit }
$gifDithers = [ordered]@{
    'None' = '0'; 'Bayer' = 'bayer'; 'Heckbert' = 'heckbert'
    'Floyd-Steinberg' = 'floyd_steinberg'; 'Sierra 2' = 'sierra2'; 'Sierra Lite' = 'sierra2_4a'
    'Sierra 3' = 'sierra3'; 'Burkes' = 'burkes'; 'Atkinson' = 'atkinson'
}

$gridScaleModes = [ordered]@{
    'Off' = 'neighbor'; 'Area' = 'area'; 'Bilinear' = 'bilinear'
    'Bicubic' = 'bicubic'; 'Lanczos' = 'lanczos'; 'Spline' = 'spline'
}

function Get-EmbeddedSettings {
    return @"
# Animation Tools - startup defaults
# Keep this file next to animation_tools.bat.
# Relative paths are resolved from that folder. Quote paths and colors with
# single quotes so backslashes and # signs are read literally.
# With auto_name_from_input enabled, choosing an input suggests its name
# in the configured output folder. Set it to false to keep the configured name.
# Omitted settings use the built-in defaults.

frames:
  input: 'animation.gif'
  output: 'animation.png'
  auto_name_from_input: true

png_to_mp4:
  video_codec: 'Default' # Default or AV1.
  input: 'animation_0001.png'
  output: 'animation_for_telegram.mp4'
  auto_name_from_input: true
  background_color: '#151e27'
  output_size_px: 800
  padding_percent: 10
  fps: 5
  clone_last_frame: true
  clone_frames: 1

gif_to_mp4:
  video_codec: 'Default' # Default or AV1.
  input: 'animation.gif'
  output: 'animation_for_telegram.mp4'
  auto_name_from_input: true
  background_color: '#151e27'
  clone_last_frame: true
  clone_frames: 1

grid:
  video_codec: 'Default' # Default or AV1.
  input: 'GIF_input'
  output: 'animation_grid.mp4'
  auto_name_from_input: true
  output_format: 'MP4' # MP4, GIF or WEBM. This also sets the output file extension.
  background_color: '#151e27'
  detect_source_fps: true # Preserve the frame timing stored in the input GIFs.
  undock_preview: false # Open the grid preview in a separate window.
  show_overall_dimensions: true
  show_tile_dimensions: false
  show_background_swatch: true
  rendered_preview: true # Start with FFmpeg's rendered preview. Set to false to start with source images.
  fps: 4
  clone_last_frame: false
  clone_frames: 1
  columns: 3
  rows: 2
  gif_size_px: 200
  padding_px: 10
  interpolate_frames: false
  interpolation_fps: 24 # Target FPS when interpolation is enabled.
  interpolation_method: 'Motion adaptive' # Motion adaptive, Motion bidirectional, Blend, Repeat frames
  gif_palette: 'Auto' # Auto, Per frame, Whole animation
  gif_color_limit: 'Auto' # Auto expands the largest input table to fit the combined palette colors, up to 256. Or 2, 4, 8, 16, 32, 64, 128, 256.
  video_compression: 'Lossless' # Lossless, Constant quality, Target bitrate
  video_crf: 28 # 1-51. Higher values allow more compression.
  video_bitrate_kbps: 1000
  antialias: 'Off' # Off, Area, Bilinear, Bicubic, Lanczos, Spline
  antialias_gifs: false
  fill_still_tiles: false # Crop PNG and JPEG files to fill the square image area.
  repeat_video: false # Repeat the complete cycle in MP4 and WebM.
  loop_count: 3
  gif_dither: 'Floyd-Steinberg' # None, Bayer, Heckbert, Floyd-Steinberg, Sierra 2, Sierra Lite, Sierra 3, Burkes, Atkinson
  keep_original_grid_numbers: true # Keep gaps when grids are unchecked.
  individual_gif_settings: false # Edit GIF encoding and the grid background separately for each grid.
  split_into_numbered_grids: true # Use all input images and number the output files.
  match_outer_padding_to_gap: true # Match the outer edge to the gap between GIFs.
  horizontal_alignment: 'Center' # Left, Center, Right
  vertical_alignment: 'Center' # Top, Center, Bottom
  reel_loop_warning_seconds: 120 # Ask before exporting a longer perfect loop.
  reel_fps: 30
  reel_height: '1080' # 1080 or 720.
  reel_format: 'MP4' # MP4 or WebM.
  reel_speed_px_per_second: 420 # Legacy setting kept for older settings files.
  reel_speed_mode: 'First GIF loops' # First GIF loops, Seconds per revolution or Slow to fast.
  reel_speed_value: '1' # GIF loops or seconds per revolution. Fractions use a decimal point.
  reel_speed_slider: 50 # Slider 0-100. Manual input accepts -200 to 300.
  reel_frame_scale: 100 # Center frame size in percent of the strip height.
  reel_glow_enabled: false
  reel_glow_style: 'Even outline' # Even outline, Rounded outline, Soft blur, Even outline + blur or Rounded outline + blur.
  reel_glow_color: '#000000'
  reel_glow_intensity: 70
  reel_glow_radius_px: 24
  reel_video_filter: 'None' # Legacy default filter. Used when reel_filter_chain is empty.
  reel_video_filter_strength: 100 # Slider runs from 0 to 200 percent. The field accepts higher values.
  reel_crt_transparent_border: false # WebM only. Apply transparency to the space outside the curved picture.
  reel_filter_chain: '' # Optional ordered JSON array, e.g. '[{"Style":"CRT"},{"Style":"Amber terminal"}]'.
  reel_production: '{}' # Optional JSON overrides for Reel production settings and the default template.
  reel_clone_last_frame: false
  reel_clone_frames: 1
  reel_duration: 'Perfect loop' # Perfect loop, Full revolutions or Seconds.
  reel_strip_passes: 1
  reel_seconds: 15
  reel_background_color: '#151e27'
  reel_frame_color: '#d9a83b'
  reel_show_frame: true
 
meta:
  version: '$appVersion'

demo_reel_profiles:
"@
}

function Get-StartupSettings([string]$mode,[string]$settingsContent = $script:startupConfig) {
    $section = switch ($mode) {
        'telegram' { 'png_to_mp4' }
        'gif' { 'gif_to_mp4' }
        default { $mode }
    }
    $defaults = Read-StartupYaml (Get-EmbeddedSettings) 'Built-in defaults' $null
    $filename = Join-Path $scriptDir 'env.yaml'
    $custom = if ($settingsContent) { Read-StartupYaml $settingsContent $filename $defaults } else { @{} }

    $values = @{}
    $ranges = @{
        reel_loop_warning_seconds = @(1,[int]::MaxValue); reel_fps = @(1,1000); reel_speed_px_per_second = @(1,20000)
        reel_speed_slider = @(-200,300); reel_frame_scale = @(1,10000); reel_glow_intensity = @(0,[int]::MaxValue); reel_glow_radius_px = @(1,[int]::MaxValue)
        reel_clone_frames = @(0,[int]::MaxValue); reel_video_filter_strength = @(0,[int]::MaxValue)
        reel_strip_passes = @(1,[int]::MaxValue); reel_seconds = @(1,[int]::MaxValue)
        output_size_px = @(2, 32766); padding_percent = @(0,1000); padding_px = @(0,16383)
        fps = @(1,[int]::MaxValue); columns = @(1,[int]::MaxValue); rows = @(1,[int]::MaxValue)
        loop_count = @(1,2147483647); video_crf = @(1,51); video_bitrate_kbps = @(1,2147483); gif_size_px = @(1,32767); clone_frames = @(0,[int]::MaxValue); interpolation_fps = @(1,[int]::MaxValue)
    }
    $choices = @{
        reel_height = @('1080','720')
        reel_format = @('MP4','WebM')
        reel_duration = @('Perfect loop','Full revolutions','Strip passes','Seconds')
        reel_speed_mode = @('First GIF loops','Seconds per revolution','Slow to fast')
        reel_glow_style = @('Even outline','Rounded outline','Soft blur','Even outline + blur','Rounded outline + blur')
        reel_video_filter = @('None','CRT','VHS','Handheld LCD','Amber terminal','Arcade RGB','Synthwave','Comic print','Grayscale','Sepia','Pixelate','90s home video','Oscilloscope','Lens refraction','Bloom','Glitch','Laboratory oscilloscope','Laser Show','LED wall','Brightness and contrast')
        video_codec = @('Default','AV1')
        output_format = @('MP4','GIF','WEBM')
        video_compression = @('Lossless','Constant quality','Target bitrate')
        antialias = $gridScaleModes.Keys
        interpolation_method = $motionModes.Keys
        gif_palette = $gifPalettes.Keys
        gif_color_limit = $gifColorLimits.Keys
        gif_dither = $gifDithers.Keys
        horizontal_alignment = @('Left','Center','Right')
        vertical_alignment = @('Top','Center','Bottom')
    }
    foreach ($key in $defaults[$section].Keys) {
        $entry = $defaults[$section][$key]
        if ($custom.ContainsKey($section) -and $custom[$section].ContainsKey($key)) { $entry = $custom[$section][$key] }
        $value = $entry.Value
        $requirement = ''
        if ($ranges.ContainsKey($key)) {
            $min, $max = $ranges[$key]
            $parsed = 0
            if (-not [int]::TryParse($value, [ref]$parsed) -or $parsed -lt $min -or $parsed -gt $max) {
                $requirement = "a whole number from $min to $max"
            } elseif ($key -eq 'output_size_px' -and $parsed % 2 -ne 0) {
                $requirement = 'an even pixel size'
            } else { $value = $parsed }
        } elseif ($choices.ContainsKey($key)) {
            if ($value -notin $choices[$key]) { $requirement = $choices[$key] -join ', ' }
        } elseif ($key -in 'clone_last_frame','auto_name_from_input','match_outer_padding_to_gap','split_into_numbered_grids','keep_original_grid_numbers','individual_gif_settings','detect_source_fps','undock_preview','show_overall_dimensions','show_tile_dimensions','show_background_swatch','rendered_preview','reel_show_frame','reel_glow_enabled','reel_crt_transparent_border','reel_clone_last_frame','antialias_gifs','fill_still_tiles','repeat_video','interpolate_frames') {
            if ($value -notin 'true','false') { $requirement = 'true or false' }
            else { $value = $value -eq 'true' }
        } elseif ($key -eq 'reel_production') {
            if ($value -notmatch '^\s*\{.*\}\s*$') { $requirement = 'a JSON object in a quoted YAML value' }
        } elseif ($key -eq 'reel_filter_chain') {
            if ($value -and $value -notmatch '^\s*\[.*\]\s*$') { $requirement = 'an ordered JSON array or an empty quoted string' }
        } elseif ($key -eq 'reel_speed_value') {
            $number = [decimal]0
            if (![decimal]::TryParse($value,[Globalization.NumberStyles]::AllowDecimalPoint,
                [Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or $number -lt 0.001 -or $number -gt [int]::MaxValue) {
                $requirement = 'a decimal from 0.001 to 2147483647'
            } else { $value = $number }
        } elseif ($key -in 'reel_background_color','reel_frame_color','reel_glow_color') {
            if ($value -notmatch '^#?[0-9a-f]{6}$') { $requirement = 'a quoted six-digit HEX color' }
            else { $value = $value.TrimStart('#') }
        } elseif ($key -eq 'background_color') {
            $pattern = if ($section -eq 'grid') { '^#?[0-9a-f]{6}([0-9a-f]{2})?$' } else { '^#?[0-9a-f]{6}$' }
            if ($value -notmatch $pattern) {
                $requirement = if ($section -eq 'grid') { 'a quoted HEX color in RRGGBB or RRGGBBAA format' }
                    else { 'a quoted six-digit HEX color, e.g. ''#151e27''' }
            } else { $value = $value.TrimStart('#') }
        } elseif ([string]::IsNullOrWhiteSpace($value)) { $requirement = 'a nonempty path' }
        if ($requirement) { throw "$($entry.Location) - '$section.$key' must be $requirement." }
        $values[$key] = $value
    }
    if ($section -eq 'grid') {
        if ($values.output_format -eq 'GIF' -and $values.fps -gt 100) {
            throw "$filename - grid.fps must be 100 or less for GIF output."
        }
        if ($values.interpolate_frames) {
            if (!$values.detect_source_fps -and $values.interpolation_fps -le $values.fps) {
                throw "$filename - grid.interpolation_fps must be higher than grid.fps when interpolation is enabled."
            }
            if ($values.output_format -eq 'GIF' -and $values.interpolation_fps -gt 100) {
                throw "$filename - grid.interpolation_fps must be 100 or less for GIF output."
            }
        }
    }
    return $values
}
function Get-Integer($field, $name, [int]$minimum, [int]$maximum) {
    $value = 0
    if (-not [int]::TryParse($field.Text.Trim(), [ref]$value) -or $value -lt $minimum -or $value -gt $maximum) {
        throw "$name must be a whole number between $minimum and $maximum."
    }
    return $value
}

function Get-Color($field) {
    $value = $field.Text.Trim() -replace '^#', ''
    if ($field.Tag -eq 'AllowAlpha') {
        if ($value -notmatch '^[a-f0-9]{6}([a-f0-9]{2})?$') { throw 'Enter HEX as RRGGBB or RRGGBBAA.' }
    } elseif ($value -notmatch '^[a-f0-9]{6}$') { throw 'Enter a six-digit HEX color, such as 151e27.' }
    return "0x$value"
}

function ConvertFrom-GridHex([string]$value) {
    $value = $value.TrimStart('#')
    $rgb = [Drawing.ColorTranslator]::FromHtml('#' + $value.Substring(0,6))
    if ($value.Length -ne 8) { return $rgb }
    return [Drawing.Color]::FromArgb([Convert]::ToInt32($value.Substring(6),16),$rgb)
}

function Get-BackgroundFilter([string]$color,[int]$alpha = 255) {
    $red = [Convert]::ToInt32($color.Substring(2, 2), 16)
    $green = [Convert]::ToInt32($color.Substring(4, 2), 16)
    $blue = [Convert]::ToInt32($color.Substring(6, 2), 16)
    $format = if ($alpha -eq 255) { 'rgb' } else { 'auto' }
    "format=rgba,split[fg][base];[base]lutrgb=r=$red`:g=$green`:b=$blue`:a=$alpha[bg];[bg][fg]overlay=shortest=1:format=$format"
}

function Get-SortedGridImageNames([string]$folder) {
    if (-not ('GifNameOrder' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class GifNameOrder
{
    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int StrCmpLogicalW(string first, string second);

    public static void Sort(string[] names)
    {
        Array.Sort(names, (first, second) => {
            int order = StrCmpLogicalW(first, second);
            return order != 0 ? order : String.CompareOrdinal(first, second);
        });
    }
}
"@
    }
    [string[]]$names = @(Get-ChildItem -LiteralPath $folder -File |
        Where-Object Extension -in '.gif','.png','.jpg','.jpeg' | Select-Object -ExpandProperty Name)
    [GifNameOrder]::Sort($names)
    $names
}

function Get-GridImageInfo([string]$path, [bool]$keepImage) {
    $stream = [IO.File]::Open($path, 'Open', 'Read', ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $image = $null
    $retained = $false
    try {
        $image = [Drawing.Image]::FromStream($stream)
        $isGif = [IO.Path]::GetExtension($path) -eq '.gif'
        $expectedFormat = switch ([IO.Path]::GetExtension($path)) {
            '.gif' { [Drawing.Imaging.ImageFormat]::Gif }
            '.png' { [Drawing.Imaging.ImageFormat]::Png }
            default { [Drawing.Imaging.ImageFormat]::Jpeg }
        }
        if ($image.RawFormat.Guid -ne $expectedFormat.Guid) { throw "Image format does not match the filename: $path" }
        $frames = if ($isGif) { $image.GetFrameCount([Drawing.Imaging.FrameDimension]::Time) } else { 1 }
        if ($frames -lt 1) { throw "No image frames in $path." }
        $info = @{ Frames = $frames; Width = $image.Width; Height = $image.Height }
        if ($keepImage) {
            $info.Timing = (Get-GridPaletteInfo ([IO.FileInfo]$path)).Timing
            $info.Length = ([IO.FileInfo]$path).Length
            $info.Stamp = ([IO.FileInfo]$path).LastWriteTimeUtc.Ticks
            $info.Image = $image
            $info.Stream = $stream
            $info.Frame = 0
            $retained = $true
        }
        return $info
    } finally {
        if (-not $retained) {
            if ($image) { $image.Dispose() }
            $stream.Dispose()
        }
    }
}

function Get-GridPaletteInfo([IO.FileInfo]$file) {
    $cached = $paletteCache[$file.FullName]
    if ($cached -and $cached.Time -eq $file.LastWriteTimeUtc -and $cached.Length -eq $file.Length) { return $cached }
    if ($file.Extension -ne '.gif') {
        $info = Get-GridStillPaletteInfo $file
        $paletteCache[$file.FullName] = $info
        return $info
    }
    $stream = $file.OpenRead()
    try {
        $reader = [IO.BinaryReader]::new($stream)
        $header = [Text.Encoding]::ASCII.GetString($reader.ReadBytes(6))
        if ($header -notin 'GIF87a','GIF89a') { throw "Invalid GIF header: $($file.Name)" }
        $screen = $reader.ReadBytes(7)
        $colors = [Collections.Generic.HashSet[int]]::new()
        $readTable = {
            param($flags)
            $size = 2 -shl ($flags -band 7)
            $bytes = $reader.ReadBytes(3 * $size)
            if ($bytes.Length -ne 3 * $size) { throw 'Incomplete GIF color table.' }
            for ($i=0; $i -lt $bytes.Length; $i+=3) {
                [void]$colors.Add(([int]$bytes[$i] -shl 16) -bor ([int]$bytes[$i+1] -shl 8) -bor $bytes[$i+2])
            }
            return $size
        }
        $globalSize = if ($screen[4] -band 128) { & $readTable $screen[4] } else { 0 }
        $largest = $globalSize; $local = $false
        $delays = [Collections.Generic.List[int]]::new()
        $width = [BitConverter]::ToUInt16($screen,0)
        $height = [BitConverter]::ToUInt16($screen,2)
        $mayExposeBackground = $false
        $delay = 10
        while ($true) {
            $marker = $reader.ReadByte()
            if ($marker -eq 0x3B) { break }
            if ($marker -eq 0x21) {
                $extension = $reader.ReadByte()
                if ($extension -eq 0xF9) {
                    if ($reader.ReadByte() -ne 4) { throw 'Invalid GIF graphic control extension.' }
                    if ($reader.ReadByte() -band 1) { $mayExposeBackground = $true }
                    $delay = $reader.ReadUInt16()
                    if (!$delay) { $delay = 10 }
                    [void]$reader.ReadByte()
                }
            } elseif ($marker -eq 0x2C) {
                $descriptor = $reader.ReadBytes(9)
                if ([BitConverter]::ToUInt16($descriptor,4) -lt $width -or [BitConverter]::ToUInt16($descriptor,6) -lt $height) { $mayExposeBackground = $true }
                if ($descriptor[8] -band 128) {
                    $local = $true
                    $largest = [Math]::Max($largest,(& $readTable $descriptor[8]))
                } elseif (!$globalSize) { throw 'Missing active GIF color table.' }
                $delays.Add($delay); $delay = 10
                [void]$reader.ReadByte()
            } else { throw "Invalid GIF block in $($file.Name)." }
            while (($length = $reader.ReadByte()) -gt 0) { [void]$stream.Seek($length,'Current') }
        }
        if (!$delays.Count) { throw 'Missing GIF frames.' }
        if (-not $largest) { throw 'Missing GIF frames.' }
        $info = @{ Colors = $largest; Local = $local; Entries = $colors; Width = $width; Height = $height; MayExposeBackground = $mayExposeBackground
            Time = $file.LastWriteTimeUtc; Length = $file.Length }
        $total = [int](($delays | Measure-Object -Sum).Sum)
        $rate = 100.0 * $delays.Count / $total
        $nominal = [int][Math]::Round($rate)
        $regular = $nominal -gt 0 -and $total * $nominal -eq 100 * $delays.Count
        $elapsed = 0; $frameNumber = 0; $unit = 0
        foreach ($d in $delays) {
            $elapsed += $d
            $frameNumber++
            if ([Math]::Abs($elapsed * $nominal - 100 * $frameNumber) -gt $nominal / 2) { $regular = $false }
            $unit = Get-GreatestCommonDivisor $unit $d
        }
        $divisor = Get-GreatestCommonDivisor 100 $unit
        $clock = if ($regular) { @{ Numerator=$nominal; Denominator=1 } }
            else { @{ Numerator=[long](100/$divisor); Denominator=[long]($unit/$divisor) } }
        $info.Timing = @{ Rate = $rate; Nominal = $(if ($regular) { $nominal } else { 0 }); Clock = $clock
            Period = $total; Delays = $delays; Frames = $delays.Count }
        $paletteCache[$file.FullName] = $info
        return $info
    } finally { $stream.Dispose() }
}

function Update-GridColorNotice {
    $box = $grid.Settings.GifColorLimit
    $index = [int]$previewCache.Selected
    $text = ''
    if ($index -ge 0 -and $paletteMatch.Count -gt 0) {
        $count = $paletteMatch.Count
        $auto = $box.SelectedIndex -eq 0
        $limit = if ($auto) { $paletteMatch.Colors } else { [int]$box.SelectedItem }
        if ($auto) { $box.Tag.Text = $paletteMatch.Hint }
        if ($auto -and $paletteMatch.Colors -gt $paletteMatch.Largest) {
            $box.Tag.Text = "Auto raised from $($paletteMatch.Largest) to $limit"
        }
        $batch = $previewCache.Batches[$index]
        $selectedMatch = if ($individualGif.Checked -or $previewCache.Batches.Count -eq 1) { $paletteMatch }
            else { Get-BatchPaletteMatch $previewCache.Folder $batch.Names }
        $prefix = if ($selectedMatch.Truncated) { 'at least ' } else { '' }
        $lines = @("Grid $($index + 1): $prefix$($selectedMatch.InputCount) distinct input palette colors.")
        if ($grid.Extension -eq '.gif') {
            if ($selectedMatch.Count -gt $limit) { $lines += "Above $limit colors. Dithering recommended." }
        }
        $extra = $selectedMatch.Count - $selectedMatch.InputCount
        if ($extra -gt 0) {
            $noun = if ($extra -eq 1) { 'color' } else { 'colors' }
            $lines += "Backgrounds add $extra $noun ($($selectedMatch.Count) total)."
        }
        $text = $lines -join [Environment]::NewLine
        $grid.Settings.GifDither.Enabled = $grid.Extension -eq '.gif' -and $count -ge $limit
        if ($batchSession.Active) {
            $batchSession.SyncDither = $true
            try { $grid.Settings.GifDither.SelectedItem = if ($count -lt $limit) { 'None' } else { $batchSession.Active.GifDither } }
            finally { $batchSession.SyncDither = $false }
        }
    }
    $range = if ($batchSession.Active) { $batchSession.Active.ColorRange }
    if ($grid.Extension -eq '.gif' -and $range) {
        $bg = ConvertFrom-GridHex $batchSession.Active.Background
        $limit = Get-GifPaletteLimit $batchSession.Active $paletteMatch ($bg.A -lt 128)
        if ($box.SelectedIndex -eq 0) { $box.Tag.Text = "Custom range: up to $limit palette entries" }
        $text += [Environment]::NewLine + "Custom range: $($range.Colors.Count) sampled colors."
        $grid.Settings.GifDither.Enabled = $true
        $batchSession.SyncDither = $true
        try { $grid.Settings.GifDither.SelectedItem = $batchSession.Active.GifDither }
        finally { $batchSession.SyncDither = $false }
    }
    Update-GridGifPaletteChoice
    $colorNotice.Text = $text.TrimStart()
    $colorNotice.Visible = [bool]$text
    $colorNotice.Top = $scopeRow.Bottom + 2
    $colorNotice.Width = $encodingTopic.ClientSize.Width - $colorNotice.Left - 6
    $flags = [Windows.Forms.TextFormatFlags]'WordBreak, NoPrefix, TextBoxControl'
    $size = [Drawing.Size]::new($colorNotice.Width,0)
    $colorNotice.Height = if ($text) {
        [Windows.Forms.TextRenderer]::MeasureText($text,$colorNotice.Font,$size,$flags).Height + 4
    } else { 0 }
    $height = $colorNotice.Bottom + 5
    $height = [Math]::Max($height,$encodingTopic.MinimumSize.Height)
    if ($colorNotice.Parent.Height -ne $height) {
        $colorNotice.Parent.Height = $height
        if ($layoutState -and $form.Visible) { Update-OptionLayout }
    }
}

function Update-GridGifPaletteChoice {
    $box = $grid.Settings.GifPalette
    $choice = if ($batchSession.Active) { $batchSession.Active } else { $batchDefaults }
    $withDither = $grid.Extension -eq '.gif' -and $grid.Settings.GifDither.Enabled -and $grid.Settings.GifDither.Text -ne 'None'
    $selection = if ($withDither) { 'Whole animation' } else { $choice.GifPalette }
    $wasSyncing = $batchSession.SyncDither
    $batchSession.SyncDither = $true
    try {
        $box.SelectedIndex = if ($selection -eq 'Auto') { 0 } else { $box.FindStringExact($selection) }
    } finally { $batchSession.SyncDither = $wasSyncing }
    $box.Enabled = $grid.Extension -eq '.gif' -and !$choice.ColorRange -and !$withDither
}

function Get-GifBackground($folder,$name) {
    $file = [IO.FileInfo](Get-GridInputPath $folder $name)
    $key = Get-GridInputKey $folder $name
    $stamp = "$($file.Length)/$($file.LastWriteTimeUtc.Ticks)"
    $value = $gifBackgrounds[$key]
    if (!$value -or $value.Stamp -ne $stamp) {
        $original = if (Get-GridInputParts $name) { $gifBackgrounds[$file.FullName] }
        $enabled = $file.BaseName -match '([a-f0-9]{6})$'
        $hex = if ($enabled) { $Matches[1].ToUpperInvariant() } else { 'FFFFFF' }
        $value = @{ Enabled = $enabled; Hex = $hex; Stamp = $stamp }
        if ($original -and $original.Stamp -eq $stamp) { $value = $original.Clone() }
        $gifBackgrounds[$key] = $value
    }
    return $value
}

function Get-PaletteEntries($folder,$groups,[bool]$allColors = $false) {
    $result = $null
    foreach ($group in $groups) {
        $entries = [Collections.Generic.HashSet[int]]::new()
        foreach ($name in $group.Names) {
            $file = [IO.FileInfo](Get-GridInputPath $folder $name)
            $info = Get-GridPaletteInfo $file
            if (Get-GridInputParts $name) { $info = Get-GridVisiblePaletteInfo $file $info $grid.Settings $name }
            $entries.UnionWith($info.Entries)
        }
        if ($null -eq $result) { $result = $entries } elseif ($allColors) { $result.UnionWith($entries) } else { $result.IntersectWith($entries) }
    }
    $result | Sort-Object @{Expression={
        $c = [Drawing.Color]::FromArgb([int]$_ -bor [int]::MinValue)
        if ($c.GetSaturation() -eq 0) { -1 } else { [Math]::Floor($c.GetHue() / 15) }
    }}, @{Expression={ ([Drawing.Color]::FromArgb([int]$_ -bor [int]::MinValue)).GetBrightness() }}, @{Expression={ $_ }}
}

function Limit-PaletteSwatches($entries,[int]$limit) {
    if (!$limit -or $entries.Count -le $limit) { return $entries }
    # Keep samples across the full sorted hue and lightness range.
    for ($i=0; $i -lt $limit; $i++) {
        $entries[[int][Math]::Round($i * ($entries.Count - 1) / ($limit - 1))]
    }
}

function Select-PaletteColor($owner,$entries,$shared = $null,[int]$limit = 0) {
    if (!$entries.Count) {
        [void][Windows.Forms.MessageBox]::Show($owner,'No input palette colors are available.','Background color')
        return
    }
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = if ($limit) { "Input palette colors (up to $limit)" } else { 'Choose an input palette color' }; $dialog.StartPosition = 'CenterParent'; $dialog.ShowIcon = $false
    $dialog.ClientSize = [Drawing.Size]::new(384,260)
    $list = New-Object Windows.Forms.ListBox
    $list.Dock = 'Fill'; $list.MultiColumn = $true; $list.DrawMode = 'OwnerDrawFixed'
    $list.ItemHeight = 24; $list.ColumnWidth = 24; $list.IntegralHeight = $false
    $list.AccessibleName = 'Input palette colors'
    $dialog.Controls.Add($list)
    $scope = New-Object Windows.Forms.CheckBox
    $scope.Text = "Only colors shared by all grids ($(@($shared).Count))"
    $scope.Dock = 'Top'; $scope.Height = 28
    $scope.Visible = $null -ne $shared
    if ($limit -ge 2) {
        $entries = @(Limit-PaletteSwatches $entries $limit)
        if ($null -ne $shared) { $shared = @(Limit-PaletteSwatches $shared $limit) }
    }
    $dialog.Controls.Add($scope)
    $populate = {
        $list.BeginUpdate()
        try {
            $list.Items.Clear()
            $values = if ($scope.Checked) { $shared } else { $entries }
            foreach ($v in $values) { [void]$list.Items.Add(('{0:X6}' -f $v)) }
            if ($list.Items.Count) { $list.SelectedIndex = 0 }
        } finally { $list.EndUpdate() }
    }.GetNewClosure()
    $scope.Add_CheckedChanged($populate)
    & $populate
    $list.Add_DrawItem({ param($sender,$e)
        if ($e.Index -lt 0) { return }
        $e.DrawBackground()
        $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $sender.Items[$e.Index]))
        try { $e.Graphics.FillRectangle($brush,$e.Bounds.X+2,$e.Bounds.Y+2,20,20) } finally { $brush.Dispose() }
        $e.DrawFocusRectangle()
    })
    $list.Add_MouseClick({ param($sender,$e)
        if ($sender.IndexFromPoint($e.Location) -ge 0) { $dialog.DialogResult = 'OK' }
    }.GetNewClosure())
    $ok = New-Object Windows.Forms.Button
    $ok.Text = 'Use selected color'; $ok.Dock = 'Bottom'; $ok.DialogResult = 'OK'
    $dialog.Controls.Add($ok); $dialog.AcceptButton = $ok
    try { if ($dialog.ShowDialog($owner) -eq 'OK' -and $list.SelectedIndex -ge 0) { return $list.SelectedItem } }
    finally { $dialog.Dispose() }
}

function Initialize-GridPixelScanner {
    if (!('GifAlphaScan' -as [type])) {
        $scanSource = @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

public static class GifAlphaScan {
    public static bool CollectStillColors(Image source, System.Collections.Generic.HashSet<int> colors, out bool truncated) {
        return CollectStillRegion(source,new Rectangle(0,0,source.Width,source.Height),colors,out truncated);
    }
    public static bool CollectStillRegion(Image source,Rectangle region,System.Collections.Generic.HashSet<int> colors,out bool truncated) {
        var bounds = new Rectangle(0, 0, region.Width, region.Height);
        bool hasAlpha = false;
        truncated = false;
        using (var bitmap = new Bitmap(bounds.Width, bounds.Height, PixelFormat.Format32bppArgb)) {
            using (var graphics = Graphics.FromImage(bitmap)) {
                graphics.CompositingMode = CompositingMode.SourceCopy;
                graphics.DrawImageUnscaled(source, -region.X, -region.Y);
            }
            var pixels = bitmap.LockBits(bounds, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try {
                byte[] row = new byte[bounds.Width * 4];
                for (int y = 0; y < bounds.Height; y++) {
                    Marshal.Copy(IntPtr.Add(pixels.Scan0, y * pixels.Stride), row, 0, row.Length);
                    for (int x = 0; x < row.Length; x += 4) {
                        int alpha = row[x + 3];
                        if (alpha < 255) hasAlpha = true;
                        if (alpha == 0 || truncated) continue;
                        colors.Add((row[x + 2] << 16) | (row[x + 1] << 8) | row[x]);
                        truncated = colors.Count > 4096;
                    }
                    if (truncated && hasAlpha) break;
                }
            } finally { bitmap.UnlockBits(pixels); }
        }
        return hasAlpha;
    }

    public static bool HasClearPixels(Image gif) {
        var bounds = new Rectangle(0, 0, gif.Width, gif.Height);
        using (var bitmap = new Bitmap(bounds.Width, bounds.Height, PixelFormat.Format32bppArgb))
        using (var graphics = Graphics.FromImage(bitmap)) {
            graphics.CompositingMode = CompositingMode.SourceCopy;
            byte[] row = new byte[bounds.Width * 4];
            int frames = gif.GetFrameCount(FrameDimension.Time);
            for (int i = 0; i < frames; i++) {
                gif.SelectActiveFrame(FrameDimension.Time, i);
                graphics.DrawImageUnscaled(gif, 0, 0);
                var pixels = bitmap.LockBits(bounds, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try {
                    for (int y = 0; y < bounds.Height; y++) {
                        Marshal.Copy(IntPtr.Add(pixels.Scan0, y * pixels.Stride), row, 0, row.Length);
                        for (int x = 3; x < row.Length; x += 4)
                            if (row[x] == 0) return true;
                    }
                } finally { bitmap.UnlockBits(pixels); }
            }
        }
        return false;
    }
}
"@
        Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition $scanSource
    }
}

function Get-GridStillPaletteInfo([IO.FileInfo]$file) {
    Initialize-GridPixelScanner
    $stream = $file.OpenRead()
    try {
        $image = [Drawing.Image]::FromStream($stream)
        try {
            $entries = [Collections.Generic.HashSet[int]]::new()
            $truncated = $false
            $alpha = [GifAlphaScan]::CollectStillColors($image,$entries,[ref]$truncated)
            $colors = 2
            while ($colors -lt 256 -and $colors -lt $entries.Count) { $colors *= 2 }
            return @{ Colors = $colors; Local = $false; Entries = $entries; Width = $image.Width; Height = $image.Height
                MayExposeBackground = $alpha; HasClearPixels = $alpha; Truncated = $truncated
                Time = $file.LastWriteTimeUtc; Length = $file.Length; Timing = @{ Frames = 1; Still = $true } }
        } finally { $image.Dispose() }
    } finally { $stream.Dispose() }
}

function Get-GridImageSourceRectangle($settings,[int]$width,[int]$height,[bool]$still,[string]$name) {
    $part = Get-GridInputRectangle $name $width $height
    if (!$still -or !$settings.FillStillTiles.Checked) { return $part }
    $width = $part.Width
    $height = $part.Height
    $side = [Math]::Min($width,$height)
    $x = [int][Math]::Floor(($width-$side)*$settings.Horizontal.Tag/2)
    $y = [int][Math]::Floor(($height-$side)*$settings.Vertical.Tag/2)
    return [Drawing.Rectangle]::new(($part.X+$x),($part.Y+$y),$side,$side)
}

function Get-GridVisiblePaletteInfo([IO.FileInfo]$file,$info,$settings,[string]$name) {
    $rect = Get-GridImageSourceRectangle $settings $info.Width $info.Height ([bool]$info.Timing.Still) $name
    if ($rect.Width -eq $info.Width -and $rect.Height -eq $info.Height) { return $info }
    if (!$info.Crops) { $info.Crops = @{} }
    $key = $rect.ToString()
    if (!$info.Crops.ContainsKey($key)) {
        Initialize-GridPixelScanner
        $stream = $file.OpenRead()
        try {
            $image = [Drawing.Image]::FromStream($stream)
            try {
                $entries = [Collections.Generic.HashSet[int]]::new()
                $truncated = $false
                $alpha = $false
                $frames = if ($info.Timing.Still) { 1 } else { $info.Timing.Frames }
                for ($i=0; $i -lt $frames; $i++) {
                    if ($frames -gt 1) { [void]$image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time,$i) }
                    $frameTruncated = $false
                    if ([GifAlphaScan]::CollectStillRegion($image,$rect,$entries,[ref]$frameTruncated)) { $alpha = $true }
                    if ($frameTruncated) { $truncated = $true }
                    if ($alpha -and $truncated) { break }
                }
                $colors = 2
                while ($colors -lt 256 -and $colors -lt $entries.Count) { $colors *= 2 }
                $info.Crops[$key] = @{ Width=$rect.Width; Height=$rect.Height; Colors=$colors; Entries=$entries
                    Local=$info.Local; Truncated=$truncated; MayExposeBackground=$alpha; HasClearPixels=$alpha }
            } finally { $image.Dispose() }
        } finally { $stream.Dispose() }
    }
    return $info.Crops[$key]
}

function Test-GifExposesBackground([IO.FileInfo]$file,$info) {
    if (!$info.MayExposeBackground) { return $false }
    if ($info.ContainsKey('HasClearPixels')) { return $info.HasClearPixels }
    Initialize-GridPixelScanner
    $stream = $file.OpenRead()
    try {
        $gif = [Drawing.Image]::FromStream($stream)
        try { $info.HasClearPixels = [GifAlphaScan]::HasClearPixels($gif) } finally { $gif.Dispose() }
    } finally { $stream.Dispose() }
    return $info.HasClearPixels
}

function Initialize-GridColorHistogram {
    if ('GridHueSlider' -as [type]) { return }
    $source = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class GridHueSlider : Control {
    private const int Last = 360;
    private const int Edge = 15;
    private int low;
    private int high = Last;
    private bool moving;
    private bool leftHandle = true;
    private readonly List<CheckBox> colorChecks = new List<CheckBox>();
    private readonly ToolTip colorNames = new ToolTip();
    private bool placingChecks;
    private double frequencyCutoff;
    private long strongest;
    private readonly Dictionary<int,long> colorFrequency = new Dictionary<int,long>();
    public bool ColorMode { get; private set; }
    public long[] Bins = new long[Last+1];
    public int[] Distinct = new int[Last+1];
    public int[] Swatches = new int[Last+1];
    public int Low { get { return low; } }
    public int High { get { return high; } }
    public event EventHandler RangeChanged;

    public GridHueSlider() {
        BackColor = SystemColors.Window;
        TabStop = true;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                 ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
    }
    public static int Bin(int rgb) {
        Color color = Color.FromArgb(unchecked((int)0xff000000) | rgb);
        return (color.R == color.G && color.G == color.B) ? 0 : 1 + (int)color.GetHue();
    }
    public void LoadHistogram(Dictionary<int,long> colors) {
        var largest = new long[Last+1];
        foreach (var color in colors) {
            int bin = Bin(color.Key);
            Bins[bin] += color.Value;
            Distinct[bin]++;
            if (color.Value > largest[bin]) {
                largest[bin] = color.Value;
                Swatches[bin] = color.Key;
            }
        }
        Invalidate();
    }
    public void SetRange(int first, int last) {
        low = Math.Max(0, Math.Min(Last, first));
        high = Math.Max(low, Math.Min(Last, last));
        Invalidate();
        if (RangeChanged != null) RangeChanged(this, EventArgs.Empty);
    }
    public int ColorCount() {
        int count = 0;
        for (int i = low; i <= high; i++) count += Distinct[i];
        return count;
    }
    private double PlotWidth { get { return Math.Max(1, ClientSize.Width - 2*Edge - 1); } }
    private float X(int index) { return (float)(Edge + PlotWidth * index / Last); }
    private int RailY { get { return ColorMode ? 125 : ClientSize.Height - 26; } }
    public void BuildColorChecks(int[] colors,int[] active,bool transparent,Dictionary<int,long> samples) {
        var selected = new HashSet<int>(active);
        var ordered = new List<int>(colors);
        ordered.Sort((a,b) => {
            int byHue = Bin(a).CompareTo(Bin(b));
            return byHue != 0 ? byHue : a.CompareTo(b);
        });
        if (transparent) ordered.Insert(0,-1);
        foreach (int color in ordered) {
            var check = new CheckBox();
            check.Size = new Size(17,17);
            check.Tag = color;
            long count;
            if (color>=0 && samples.TryGetValue(color,out count)) {
                colorFrequency[color]=count;
                strongest=Math.Max(strongest,count);
            }
            check.AccessibleName = color < 0 ? "Reserved transparency" : "#" + color.ToString("X6");
            colorNames.SetToolTip(check,check.AccessibleName);
            check.Checked = color < 0 || selected.Contains(color);
            check.Enabled = color >= 0;
            check.Visible = false;
            check.CheckedChanged += delegate { PlaceColorChecks(); Invalidate(); NotifyRangeChanged(); };
            colorChecks.Add(check);
            Controls.Add(check);
        }
    }
    public void SetColorMode(bool enabled) {
        ColorMode = enabled;
        if (enabled) PlaceColorChecks();
        else foreach (var check in colorChecks) check.Visible = false;
        Invalidate();
        NotifyRangeChanged();
    }
    public void SetFrequencyCutoff(double fraction) {
        frequencyCutoff=Math.Max(0,Math.Min(1,fraction));
        PlaceColorChecks();
        Invalidate();
    }
    private bool IsColorVisible(CheckBox check) {
        if (check.Checked || frequencyCutoff==0) return true;
        long count;
        return colorFrequency.TryGetValue((int)check.Tag,out count) && count>=strongest*frequencyCutoff;
    }
    public int VisibleColorCount() {
        int count=0;
        foreach(var check in colorChecks) if(IsColorVisible(check)) count++;
        return count;
    }
    public int CheckedColorCount() {
        int count=0;
        foreach(var check in colorChecks) if(check.Checked) count++;
        return count;
    }
    public Dictionary<int,long> SelectedColors(Dictionary<int,long> samples) {
        var result=new Dictionary<int,long>();
        foreach(var check in colorChecks) {
            int rgb=(int)check.Tag;
            if(!check.Checked || rgb<0) continue;
            long value;
            result[rgb]=samples.TryGetValue(rgb,out value) ? value : 1;
        }
        return result;
    }
    private void NotifyRangeChanged() {
        if (RangeChanged != null) RangeChanged(this, EventArgs.Empty);
    }
    private int HueOfCheck(CheckBox check) {
        int color=(int)check.Tag;
        return color<0 ? 0 : Bin(color);
    }
    private void PlaceColorChecks() {
        if (placingChecks || !ColorMode) return;
        placingChecks=true;
        try {
            var rightmost=new List<int>();
            foreach(var check in colorChecks) {
                bool show=IsColorVisible(check);
                check.Visible=show;
                if(!show) continue;
                int x=Math.Max(0,Math.Min(ClientSize.Width-29,(int)X(HueOfCheck(check))-8));
                int lane=0;
                while(lane<rightmost.Count && rightmost[lane]+3>x) lane++;
                if(lane==rightmost.Count) rightmost.Add(x+29);
                else rightmost[lane]=x+29;
                check.Location=new Point(x,RailY+13+lane*22);
            }
            int expectedHeight=RailY+22+rightmost.Count*22;
            if(Height!=expectedHeight) Height=expectedHeight;
        } finally { placingChecks=false; }
    }
    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        PlaceColorChecks();
        Invalidate();
    }
    protected override void Dispose(bool disposing) {
        if(disposing) colorNames.Dispose();
        base.Dispose(disposing);
    }
    private void MoveHandle(int x) {
        int index = (int)Math.Round((x-Edge)*Last/PlotWidth);
        if (leftHandle) SetRange(Math.Min(index,high),high);
        else SetRange(low,Math.Max(index,low));
    }
    protected override void OnPaint(PaintEventArgs e) {
        int floor = RailY - 16;
        int height = Math.Max(1,floor - 8);
        long max = 1;
        foreach (long count in Bins) max = Math.Max(max,count);
        if (!ColorMode) {
            e.Graphics.FillRectangle(SystemBrushes.ControlLight, X(low), 8, Math.Max(1,X(high)-X(low)), height);
        }
        float barWidth = (float)Math.Max(1,PlotWidth/Last);
        for (int i=0; i<=Last; i++) {
            if (Bins[i] == 0) continue;
            float tall = (float)(height * Math.Sqrt((double)Bins[i]/max));
            Color color = (ColorMode || (i >= low && i <= high))
                ? Color.FromArgb(unchecked((int)0xff000000) | Swatches[i]) : Color.Gray;
            using (var brush = new SolidBrush(color)) e.Graphics.FillRectangle(brush,X(i)-barWidth/2,floor-tall,barWidth,tall);
        }
        e.Graphics.DrawLine(SystemPens.ControlDark,X(0),floor,X(Last),floor);
        if (ColorMode) {
            foreach (var check in colorChecks) {
                if(!IsColorVisible(check)) continue;
                float x=X(HueOfCheck(check));
                float center=check.Left+8;
                e.Graphics.DrawLines(SystemPens.ControlDark,new[] {
                    new PointF(x,floor+1),new PointF(x,check.Top-3),new PointF(center,check.Top-3),new PointF(center,check.Top)
                });
                int rgb=(int)check.Tag;
                var chip=new Rectangle(check.Right+1,check.Top+3,9,10);
                using (var brush = new SolidBrush(rgb<0 ? Color.White : Color.FromArgb(unchecked((int)0xff000000)|rgb)))
                    e.Graphics.FillRectangle(brush,chip);
                e.Graphics.DrawRectangle(SystemPens.ControlDark,chip);
                if(rgb<0) e.Graphics.DrawLine(SystemPens.ControlDark,chip.Left,chip.Bottom,chip.Right,chip.Top);
            }
        } else {
            e.Graphics.DrawLine(SystemPens.ControlDarkDark,X(0),RailY,X(Last),RailY);
            using (var rail = new Pen(SystemColors.Highlight,3))
                e.Graphics.DrawLine(rail,X(low),RailY,X(high),RailY);
            DrawHandle(e.Graphics,low,leftHandle);
            DrawHandle(e.Graphics,high,!leftHandle);
        }
        base.OnPaint(e);
    }
    private void DrawHandle(Graphics graphics,int index,bool active) {
        float x = X(index);
        graphics.DrawLine(SystemPens.ControlDarkDark,x,8,x,RailY);
        var bounds = new Rectangle((int)x-6,RailY-6,12,13);
        graphics.FillRectangle(active && Focused ? SystemBrushes.Highlight : SystemBrushes.Window,bounds);
        graphics.DrawRectangle(SystemPens.ControlDarkDark,bounds);
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        base.OnMouseDown(e);
        if (ColorMode || e.Button != MouseButtons.Left) return;
        Focus();
        if (low == high) leftHandle = e.X <= X(low);
        else leftHandle = Math.Abs(e.X-X(low)) <= Math.Abs(e.X-X(high));
        Capture = true;
        moving = true;
        MoveHandle(e.X);
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        base.OnMouseMove(e);
        if (moving && Capture) MoveHandle(e.X);
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        base.OnMouseUp(e);
        moving=false;
        Capture=false;
    }
    protected override bool IsInputKey(Keys keyData) {
        Keys key=keyData & Keys.KeyCode;
        return key==Keys.Left || key==Keys.Right || key==Keys.Up || key==Keys.Down || base.IsInputKey(keyData);
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (ColorMode) { base.OnKeyDown(e); return; }
        if (e.KeyCode == Keys.Up || e.KeyCode == Keys.Down) {
            leftHandle = e.KeyCode == Keys.Up;
            Invalidate();
            e.Handled = true;
        } else if (e.KeyCode == Keys.Left || e.KeyCode == Keys.Right) {
            int step = (e.KeyCode == Keys.Left ? -1 : 1) * (e.Shift ? 10 : 1);
            if (leftHandle) SetRange(Math.Min(high,low+step),high);
            else SetRange(low,Math.Max(low,high+step));
            e.Handled = true;
        }
        base.OnKeyDown(e);
    }
}

public static class GridColorSamples {
    public static void Add(Dictionary<int,long> counts,int color,long weight) {
        long current;
        counts.TryGetValue(color,out current);
        counts[color]=current+weight;
    }
    public static void Scan(Image image,bool animated,Color background,int size,Dictionary<int,long> counts) {
        ScanRegion(image,animated,background,size,new Rectangle(0,0,image.Width,image.Height),counts);
    }
    public static void ScanRegion(Image image,bool animated,Color background,int size,Rectangle region,Dictionary<int,long> counts) {
        int frames=animated ? image.GetFrameCount(FrameDimension.Time) : 1;
        int samples=Math.Min(frames,12);
        // Keep still images and animated inputs equally represented per tile.
        int weight=12/samples;
        double scale=(double)size/Math.Max(region.Width,region.Height);
        int width=Math.Max(1,(int)Math.Round(region.Width*scale,MidpointRounding.AwayFromZero));
        int height=Math.Max(1,(int)Math.Round(region.Height*scale,MidpointRounding.AwayFromZero));
        var bounds=new Rectangle(0,0,size,size);
        using (var bitmap=new Bitmap(size,size,PixelFormat.Format32bppArgb))
        using (var graphics=Graphics.FromImage(bitmap)) {
            graphics.InterpolationMode=InterpolationMode.NearestNeighbor;
            graphics.PixelOffsetMode=PixelOffsetMode.Half;
            byte[] row=new byte[size*4];
            for(int sample=0;sample<samples;sample++) {
                if(animated) image.SelectActiveFrame(FrameDimension.Time,sample*frames/samples);
                graphics.Clear(background);
                graphics.DrawImage(image,new Rectangle((size-width)/2,(size-height)/2,width,height),region,GraphicsUnit.Pixel);
                var pixels=bitmap.LockBits(bounds,ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
                try {
                    for(int y=0;y<size;y++) {
                        Marshal.Copy(IntPtr.Add(pixels.Scan0,y*pixels.Stride),row,0,row.Length);
                        for(int x=0;x<row.Length;x+=4) {
                            if(row[x+3]<128) continue;
                            Add(counts,(row[x+2]<<16)|(row[x+1]<<8)|row[x],weight);
                        }
                    }
                } finally { bitmap.UnlockBits(pixels); }
            }
        }
    }

    private sealed class Bucket {
        public readonly List<KeyValuePair<int,long>> Colors;
        public readonly int Shift;
        public readonly double Score;
        public Bucket(List<KeyValuePair<int,long>> colors) {
            Colors=colors;
            long total=0;
            int[] shifts={16,8,0}, lo={255,255,255}, hi={0,0,0};
            foreach(var pair in colors) {
                total+=pair.Value;
                for(int c=0;c<3;c++) {
                    int value=(pair.Key>>shifts[c])&255;
                    lo[c]=Math.Min(lo[c],value); hi[c]=Math.Max(hi[c],value);
                }
            }
            int span=0;
            for(int c=0;c<3;c++) if(hi[c]-lo[c]>span) { span=hi[c]-lo[c]; Shift=shifts[c]; }
            Score=span*Math.Sqrt(total);
        }
        public Bucket[] Split() {
            Colors.Sort((x,y) => {
                int cmp=((x.Key>>Shift)&255).CompareTo((y.Key>>Shift)&255);
                return cmp!=0 ? cmp : x.Key.CompareTo(y.Key);
            });
            long weight=0, seen=0;
            foreach(var item in Colors) weight+=item.Value;
            int index=0;
            while(index<Colors.Count-1 && seen*2<weight) seen+=Colors[index++].Value;
            return new[] {new Bucket(Colors.GetRange(0,index)),new Bucket(Colors.GetRange(index,Colors.Count-index))};
        }
        public int Representative() {
            long sumR=0,sumG=0,sumB=0,total=0;
            foreach(var item in Colors) {
                total+=item.Value;
                sumR+=((item.Key>>16)&255)*item.Value;
                sumG+=((item.Key>>8)&255)*item.Value;
                sumB+=(item.Key&255)*item.Value;
            }
            double r=(double)sumR/total,g=(double)sumG/total,b=(double)sumB/total;
            double best=Double.MaxValue;
            int chosen=0;
            foreach(var item in Colors) {
                double dr=((item.Key>>16)&255)-r,dg=((item.Key>>8)&255)-g,db=(item.Key&255)-b;
                double distance=dr*dr+dg*dg+db*db;
                if(distance<best || (distance==best && item.Key<chosen)) {best=distance;chosen=item.Key;}
            }
            return chosen;
        }
    }

    public static Dictionary<int,long> Select(Dictionary<int,long> colors,int low,int high) {
        var result=new Dictionary<int,long>();
        foreach(var item in colors) {
            int bin=GridHueSlider.Bin(item.Key);
            if(bin>=low && bin<=high) result.Add(item.Key,item.Value);
        }
        return result;
    }
    public static int[] Candidates(Dictionary<int,long> colors,GridHueSlider slider,int[] active,int required) {
        var candidates=new HashSet<int>(active);
        if(colors.Count<=16) candidates.UnionWith(colors.Keys);
        else {
            for(int i=0;i<slider.Bins.Length;i++) {
                long n=slider.Bins[i];
                long left=i>1 ? slider.Bins[i-1] : 0;
                long right=i>0 && i+1<slider.Bins.Length ? slider.Bins[i+1] : 0;
                if(n>0 && n>left && n>=right) candidates.Add(slider.Swatches[i]);
            }
            if(candidates.Count<required) candidates.UnionWith(Reduce(colors,required));
        }
        var result=new List<int>(candidates);
        return result.ToArray();
    }
    public static int[] Reduce(Dictionary<int,long> colors,int limit) {
        if(colors.Count<=limit) {
            var values=new List<int>(colors.Keys);
            values.Sort();
            return values.ToArray();
        }
        var buckets=new List<Bucket> {new Bucket(new List<KeyValuePair<int,long>>(colors))};
        while(buckets.Count<limit) {
            int index=-1;
            double best=-1;
            for(int i=0;i<buckets.Count;i++)
                if(buckets[i].Colors.Count>1 && buckets[i].Score>best) { best=buckets[i].Score; index=i; }
            if(index<0) break;
            var parts=buckets[index].Split();
            buckets[index]=parts[0];
            buckets.Add(parts[1]);
        }
        var palette=new List<int>();
        foreach(var bucket in buckets) palette.Add(bucket.Representative());
        palette.Sort();
        return palette.ToArray();
    }
}
"@
    Add-Type -ReferencedAssemblies System.Drawing,System.Windows.Forms -TypeDefinition $source
}

function Get-AutomaticRangeLimit([int]$count) {
    $limit = 2
    while ($limit -lt $count -and $limit -lt 256) { $limit *= 2 }
    return $limit
}

function Get-GifPaletteLimit($options,$match,[bool]$transparent = $false) {
    if ($options.GifColorLimit -ne 'Auto') { return [int]$options.GifColorLimit }
    if (!$options.ColorRange) { return [int]$match.Colors }
    return Get-AutomaticRangeLimit ($options.ColorRange.Colors.Count + [int]$transparent)
}

function Get-CustomGifPaletteFilter($range,[int]$limit,[bool]$transparent) {
    $key = "$limit/${transparent}"
    if ($range.Filters.ContainsKey($key)) { return $range.Filters[$key] }
    $colors = [GridColorSamples]::Reduce($range.Colors,$limit - [int]$transparent)
    $packed = [Collections.Generic.List[string]]::new()
    # Store two RGB entries in one exactly representable 48-bit number.
    for ($i=0; $i -lt $colors.Length; $i+=2) {
        $other = $colors[[Math]::Min($i+1,$colors.Length-1)]
        $code = [long]$colors[$i] + ([long]$other -shl 24)
        $packed.Add($code.ToString([Globalization.CultureInfo]::InvariantCulture))
    }
    $nodes = @(for ($i=0; $i -lt $packed.Count; $i++) { @{ Start=2*$i; Expr=$packed[$i] } })
    while ($nodes.Count -gt 1) {
        $nodes = @(for ($i=0; $i -lt $nodes.Count; $i+=2) {
            $left = $nodes[$i]
            if ($i+1 -eq $nodes.Count) { $left; continue }
            $right = $nodes[$i+1]
            @{ Start=$left.Start; Expr="if(lt(ld(0),$($right.Start)),$($left.Expr),$($right.Expr))" }
        })
    }
    $lookup = $nodes[0].Expr
    $channels = foreach ($channel in @(@('r',16),@('g',8),@('b',0))) {
        "$($channel[0])='st(0,min(X+16*Y,$($colors.Length-1)));st(1,$lookup);mod(floor(ld(1)/pow(2,$($channel[1])+24*mod(ld(0),2))),256)'"
    }
    $alpha = if ($transparent) { 'if(eq(X+16*Y,255),0,255)' } else { '255' }
    $filter = "nullsrc=s=16x16,trim=end_frame=1,format=rgba,geq=$($channels -join ':'):a='$alpha'[palette]"
    $range.Filters[$key] = $filter
    return $filter
}

function Show-GridColorRangeDialog($owner) {
    if (!$batchSession.Active -or !$previewCache.Batches.Count) { throw 'Select a grid with input images first.' }
    Initialize-GridColorHistogram
    $groups = if ($individualGif.Checked) { ,$previewCache.Batches[$previewCache.Selected] } else { $previewCache.Batches }
    $counts = [Collections.Generic.Dictionary[int,long]]::new()
    $scopeOptions = $batchSession.Active
    $range = $scopeOptions.ColorRange
    $globalColor = ConvertFrom-GridHex $scopeOptions.Background
    $alpha = $globalColor.A -lt 128
    $gridBackdrop = [Drawing.Color]::FromArgb($(if ($alpha) { 0 } else { 255 }),$globalColor)
    $tileSize = Get-Integer $grid.Settings.Size 'Image size (px)' 1 32767
    $padding = Get-Integer $grid.Settings.Padding 'Padding (px)' 0 16383
    $columns = Get-Integer $grid.Settings.Columns 'Columns' 1 2147483647
    $rows = Get-Integer $grid.Settings.Rows 'Rows' 1 2147483647
    $sampleSize = [Math]::Min(96,$tileSize)
    $owner.UseWaitCursor = $true
    try {
        foreach ($group in $groups) {
            foreach ($name in $group.Names) {
                $choice = Get-GifBackground $previewCache.Folder $name
                $color = if ($choice.Enabled) { [Drawing.ColorTranslator]::FromHtml('#' + $choice.Hex) } else { $gridBackdrop }
                $path = Get-GridInputPath $previewCache.Folder $name
                $stream = [IO.File]::OpenRead($path)
                try {
                    $image = [Drawing.Image]::FromStream($stream)
                    try {
                        $animated = [IO.Path]::GetExtension($path) -eq '.gif'
                        $region = Get-GridImageSourceRectangle $grid.Settings $image.Width $image.Height (!$animated) $name
                        [GridColorSamples]::ScanRegion($image,$animated,$color,$sampleSize,$region,$counts)
                    }
                    finally { $image.Dispose() }
                } finally { $stream.Dispose() }
            }
            if (!$alpha) {
                $tile = $tileSize+2*$padding
                $extra = Get-GridOuterExtra $grid.Settings $padding
                $pixels = ([double]$columns*$tile+2*$extra)*([double]$rows*$tile+2*$extra) - [double]$group.Names.Count*$tileSize*$tileSize
                if ($pixels -gt 0) {
                    $rgb = $globalColor.ToArgb() -band 0xffffff
                    [GridColorSamples]::Add($counts,$rgb,[long][Math]::Min(1e14,12*$pixels*[Math]::Pow($sampleSize/$tileSize,2)))
                }
            }
        }
    } finally { $owner.UseWaitCursor = $false }

    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = if ($individualGif.Checked) { "Custom color range - Grid $($previewCache.Selected+1)" } else { 'Custom color range - All grids' }
    $dialog.StartPosition = 'CenterParent'; $dialog.ShowIcon = $false
    $dialog.Padding = '12,10,12,10'
    $dialog.ClientSize = [Drawing.Size]::new(730,286)
    $dialog.MinimumSize = [Drawing.Size]::new(470,260)
    $rangePane = New-Object Windows.Forms.Panel
    $rangePane.Dock = 'Fill'
    $dialog.Controls.Add($rangePane)
    $histogramViewport = New-Object Windows.Forms.Panel
    $histogramViewport.Dock = 'Fill'
    $histogramViewport.AutoScroll = $true
    $rangePane.Controls.Add($histogramViewport)
    $slider = New-Object GridHueSlider
    $slider.AccessibleName = 'Hue histogram and range slider'
    $slider.AccessibleDescription = 'Use Up to select the left handle or Down to select the right handle. Move the handle with Left and Right.'
    $slider.Dock = 'Fill'
    $slider.LoadHistogram($counts)
    $histogramViewport.Controls.Add($slider)
    $guide = New-Object Windows.Forms.Label
    $guide.Text = 'Sampled hues run from red through the spectrum to red. Grayscale is at the far left.'
    $guide.Dock = 'Top'; $guide.Height = 23
    $thresholdRow = New-Object Windows.Forms.Panel
    $thresholdRow.Dock = 'Top'; $thresholdRow.Height = 45; $thresholdRow.Visible = $false
    $threshold = New-Object Windows.Forms.TrackBar
    $threshold.Dock = 'Bottom'; $threshold.Height = 24
    $threshold.Minimum = 0; $threshold.Maximum = 100; $threshold.TickStyle = 'None'
    $threshold.AccessibleName = 'Minimum frequency for unchecked colors'
    $thresholdRow.Controls.Add($threshold)
    $thresholdLabel = New-Object Windows.Forms.Label
    $thresholdLabel.Dock = 'Fill'
    $thresholdRow.Controls.Add($thresholdLabel)
    $rangePane.Controls.Add($thresholdRow)
    $rangePane.Controls.Add($guide)
    $footer = New-Object Windows.Forms.FlowLayoutPanel
    $footer.Dock = 'Bottom'; $footer.Height = 35; $footer.WrapContents = $true
    $footer.Add_SizeChanged({
        param($sender,$eventArgs)
        $width = ($sender.Controls | ForEach-Object { $_.PreferredSize.Width + $_.Margin.Horizontal } | Measure-Object -Sum).Sum
        $sender.Height = if ($width -gt $sender.ClientSize.Width) { 66 } else { 35 }
    })
    $statusBar = New-Object Windows.Forms.Panel
    $statusBar.Dock = 'Bottom'; $statusBar.Height = 25
    $summary = New-Object Windows.Forms.Label
    $summary.Dock = 'Fill'; $summary.TextAlign = 'MiddleLeft'
    $countBadge = New-Object Windows.Forms.Label
    $countBadge.Dock = 'Right'; $countBadge.Width = 85; $countBadge.TextAlign = 'MiddleRight'
    $statusBar.Controls.Add($summary)
    $statusBar.Controls.Add($countBadge)
    $rangePane.Controls.Add($statusBar)
    $rangePane.Controls.Add($footer)
    $applyColor = New-Object Windows.Forms.Button
    $applyColor.Text = 'Apply range'; $applyColor.AutoSize = $true; $applyColor.DialogResult = 'OK'
    $automatic = New-Object Windows.Forms.Button
    $automatic.Text = 'Use automatic palette'; $automatic.AutoSize = $true; $automatic.DialogResult = 'Retry'
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'; $cancel.AutoSize = $true; $cancel.DialogResult = 'Cancel'
    $live = New-Object Windows.Forms.CheckBox
    $live.Text = 'Live preview'; $live.AutoSize = $true; $live.Margin = '4,7,5,0'
    $previewOnce = New-Object Windows.Forms.Button
    $previewOnce.Text = 'Preview selection'; $previewOnce.AutoSize = $true
    $chooseColors = New-Object Windows.Forms.CheckBox
    $chooseColors.Text = 'Select colors individually'
    $chooseColors.AutoSize = $true
    $chooseColors.Margin = '4,7,5,0'
    $sampledCount = if ($range) { $range.Colors.Count } else { $counts.Count }
    $required = if ($scopeOptions.GifColorLimit -eq 'Auto') {
        $currentLimit = Get-GifPaletteLimit $scopeOptions $paletteMatch $alpha
        [Math]::Min($currentLimit,$sampledCount+[int]$alpha)
    } else { [int]$scopeOptions.GifColorLimit }
    $enableIndividual = $required -le 16 -and $required -gt [int]$alpha
    $chooseColors.Visible = $enableIndividual
    $footer.Controls.AddRange(@($chooseColors,$live,$previewOnce,$applyColor,$automatic,$cancel))
    $requestEncoded = ${function:Request-EncodedPreview}
    $trial = $paletteTrial
    $dialogState = @{ Valid=$false; ChecksBuilt=$false; RangeViewHeight=0 }
    $showTrial = {
        if (!$dialogState.Valid) { return }
        $trial.Scope = $scopeOptions
        $selection = @{ Counts=$counts; Low=$slider.Low; High=$slider.High; Range=$null }
        if ($slider.ColorMode) {
            $selection.Range = @{ Low=$slider.Low; High=$slider.High; Explicit=$true; Filters=@{}
                Colors=$slider.SelectedColors($counts) }
        }
        $trial.Selection = $selection
        & $requestEncoded
    }.GetNewClosure()
    $previewOnce.Add_Click($showTrial)
    $live.Add_CheckedChanged({
        $previewOnce.Enabled = !$live.Checked -and $dialogState.Valid
        if ($live.Checked) { & $showTrial }
    }.GetNewClosure())
    $dialog.AcceptButton = $applyColor; $dialog.CancelButton = $cancel
    $automaticLimit = ${function:Get-AutomaticRangeLimit}
    $slider.Add_RangeChanged({
        if ($slider.ColorMode) {
            $checked = $slider.CheckedColorCount()
            $dialogState.Valid = $checked -eq $required
            $countBadge.Text = "$checked / $required"
            $summary.Text = if ($dialogState.Valid) { 'The selected colors are ready to preview or apply.' }
                elseif ($slider.Controls.Count -lt $required) { 'Fewer colors are available. Lower the color limit to use individual selection.' }
                else { "Select exactly $required colors to preview or apply." }
        } else {
            $count = $slider.ColorCount()
            $dialogState.Valid = $count -gt 0
            $countBadge.Text = ''
            $first = if ($slider.Low -eq 0) { 'grayscale' } else { [string]($slider.Low-1) + ' deg' }
            $last = if ($slider.High -eq 0) { 'grayscale' } else { [string]($slider.High-1) + ' deg' }
            $limit = if ($scopeOptions.GifColorLimit -eq 'Auto') { & $automaticLimit ($count + [int]$alpha) }
                else { [int]$scopeOptions.GifColorLimit }
            $summary.Text = "$first to $last  |  $count sampled colors  |  $([Math]::Min($count,$limit-[int]$alpha)) palette colors"
        }
        $applyColor.Enabled = $dialogState.Valid
        $previewOnce.Enabled = !$live.Checked -and $dialogState.Valid
        if ($live.Checked) { & $showTrial }
    }.GetNewClosure())
    $updateThreshold = {
        $fraction = [Math]::Pow($threshold.Value/100.0,3)
        $slider.SetFrequencyCutoff($fraction)
        $thresholdLabel.Text = 'Min. frequency: {0:0.##}% of the most common color  |  {1} shown  |  Checked colors stay visible' -f
            (100*$fraction),$slider.VisibleColorCount()
    }.GetNewClosure()
    $threshold.Add_ValueChanged($updateThreshold)
    $slider.Add_RangeChanged({ if ($slider.ColorMode) { & $updateThreshold } }.GetNewClosure())
    $encodedPreview = $encoded
    $mayUsePreviewPalette = ($individualGif.Checked -or @($groups).Count -eq 1)
    $chooseColors.Add_CheckedChanged({
        if ($chooseColors.Checked -and !$dialogState.ChecksBuilt) {
            $target = $required - [int]$alpha
            $colors = if ($range) { $range.Colors } else { $counts }
            $sample = $null
            if (!$range -and $mayUsePreviewPalette -and $encodedPreview.Image -and !$encodedPreview.Updated -and !$encodedPreview.Process) {
                $sample = [Collections.Generic.Dictionary[int,long]]::new()
                [GridColorSamples]::Scan($encodedPreview.Image,$true,[Drawing.Color]::Transparent,96,$sample)
            }
            $active = [Collections.Generic.HashSet[int]]::new()
            if ($sample -and $sample.Count) { $active.UnionWith([GridColorSamples]::Reduce($sample,$target)) }
            foreach ($color in [GridColorSamples]::Reduce($colors,$target)) {
                if ($active.Count -ge $target) { break }
                [void]$active.Add($color)
            }
            if (!$range.Explicit -and $active.Count -lt $target) {
                foreach ($color in [GridColorSamples]::Reduce($counts,$target)) {
                    if ($active.Count -ge $target) { break }
                    [void]$active.Add($color)
                }
            }
            $activeColors = [int[]]@($active)
            $candidates = [GridColorSamples]::Candidates($counts,$slider,$activeColors,$target)
            $slider.BuildColorChecks($candidates,$activeColors,$alpha,$counts)
            $dialogState.ChecksBuilt = $true
        }
        $histogramViewport.AutoScrollPosition = [Drawing.Point]::Empty
        if ($chooseColors.Checked) { $dialogState.RangeViewHeight = $dialog.Height }
        elseif ($dialogState.RangeViewHeight) { $dialog.Height = $dialogState.RangeViewHeight }
        $thresholdRow.Visible = $chooseColors.Checked
        if ($chooseColors.Checked) {
            $histogramViewport.AutoScroll = $true
            $slider.Dock = 'Top'
        } else {
            $slider.Dock = 'None'
            $histogramViewport.AutoScroll = $false
            $histogramViewport.AutoScrollMinSize = [Drawing.Size]::Empty
            $slider.SetBounds(0,0,$histogramViewport.ClientSize.Width,$histogramViewport.ClientSize.Height)
            $slider.Dock = 'Fill'
        }
        $guide.Text = if ($chooseColors.Checked) {
            if ($alpha) { 'Choose hue peaks for the palette. The transparent entry is reserved.' }
            else { 'Choose hue peaks for the palette.' }
        } else { 'Sampled hues run from red through the spectrum to red. Grayscale is at the far left.' }
        $slider.SetColorMode($chooseColors.Checked)
        $rangePane.PerformLayout()
        $histogramViewport.PerformLayout()
        if ($chooseColors.Checked) {
            $area = [Windows.Forms.Screen]::FromControl($dialog).WorkingArea
            $height = $dialog.Height + [Math]::Max(0,$slider.Height - $histogramViewport.ClientSize.Height)
            $height = [Math]::Min($area.Height,$height)
            $dialog.Top = [Math]::Max($area.Top,[Math]::Min($dialog.Top,$area.Bottom-$height))
            $dialog.Height = $height
        }
        $slider.Invalidate()
    }.GetNewClosure())
    $occupied = @(0..360 | Where-Object { $slider.Bins[$_] -gt 0 })
    if ($range) { $slider.SetRange($range.Low,$range.High) }
    elseif ($occupied.Count) { $slider.SetRange($occupied[0],$occupied[-1]) }
    else { $slider.SetRange(0,360) }
    if ($range.Explicit -and $enableIndividual) { $chooseColors.Checked = $true }
    try {
        switch ($dialog.ShowDialog($owner)) {
            'OK' {
                if (!$dialogState.Valid) { return }
                $selectedColors = if ($slider.ColorMode) { $slider.SelectedColors($counts) }
                    else { [GridColorSamples]::Select($counts,$slider.Low,$slider.High) }
                return @{ Range = @{ Low=$slider.Low; High=$slider.High; Explicit=$slider.ColorMode
                    Colors=$selectedColors; Filters=@{} } }
            }
            'Retry' { return @{ Range = $null } }
        }
    } finally {
        if ([object]::ReferenceEquals($paletteTrial.Scope,$scopeOptions)) {
            $paletteTrial.Scope = $null
            $paletteTrial.Selection = $null
            Request-EncodedPreview
        }
        $dialog.Dispose()
    }
}

function Get-BatchPaletteMatch($folder, $names, $background = $grid.Settings.Color.Text) {
    $largest = 0
    $local = $false
    $combined = [Collections.Generic.HashSet[int]]::new()
    $match = @{ Colors = 256; Mode = 'Per frame'; Hint = 'Waiting for input images'; Largest = 0; Count = 0 }
    try {
        if (!$names.Count) { return $match }
        $size = Get-Integer $grid.Settings.Size 'Image size (px)' 1 32767
        $columns = Get-Integer $grid.Settings.Columns 'Columns' 1 2147483647
        $rows = Get-Integer $grid.Settings.Rows 'Rows' 1 2147483647
        $layout = Get-GridTileLayout $grid.Settings $columns $rows
        $globalVisible = $layout.Blocked.Count -gt 0 -or $names.Count % $layout.Capacity -ne 0 -or (Get-Integer $grid.Settings.Padding 'Padding (px)' 0 16383) -gt 0
        $visibleColors = [Collections.Generic.HashSet[int]]::new()
        foreach ($name in $names) {
            $file = [IO.FileInfo](Get-GridInputPath $folder $name)
            $info = Get-GridVisiblePaletteInfo $file (Get-GridPaletteInfo $file) $grid.Settings $name
            $fit = $size * [Math]::Min($info.Width,$info.Height) / [Math]::Max($info.Width,$info.Height)
            $exposed = [Math]::Round($fit,[MidpointRounding]::AwayFromZero) -lt $size -or (Test-GifExposesBackground $file $info)
            if ($exposed) {
                $bg = Get-GifBackground $folder $name
                if ($bg.Enabled) { [void]$visibleColors.Add([Convert]::ToInt32($bg.Hex,16)) }
                else { $globalVisible = $true }
            }
            $largest = [Math]::Max($largest, $info.Colors)
            $combined.UnionWith($info.Entries)
            if ($info.Local) { $local = $true }
            if ($info.Truncated) { $match.Truncated = $true }
        }
        if ($largest) {
            $match.InputCount = $combined.Count
            $value = $background.TrimStart('#')
            $transparentEntry = 0
            if ($globalVisible -and $value -match '^[a-f0-9]{6}([a-f0-9]{2})?$') {
                if ($value.Length -eq 8 -and [Convert]::ToInt32($value.Substring(6),16) -lt 128 -and $grid.Extension -eq '.gif') {
                    $transparentEntry = 1
                } else { [void]$visibleColors.Add([Convert]::ToInt32($value.Substring(0,6),16)) }
            }
            $combined.UnionWith($visibleColors)
            $limit = $largest
            while ($limit -lt 256 -and $limit -lt ($combined.Count + $transparentEntry)) { $limit *= 2 }
            $match.Colors = $limit
            $match.Largest = $largest
            $match.Count = $combined.Count + $transparentEntry
            $match.Mode = if ($local) { 'Per frame' } else { 'Whole animation' }
            $match.Hint = 'Matched from input images'
        }
    } catch { $match.Hint = 'Metadata unavailable' }
    return $match
}

function Show-BatchGifOptions($batch) {
    $batchSession.Active = $null
    $encodingTopic.Text = if (!$individualGif.Checked) { 'Encoding and background - All grids' }
    elseif ($batch -and $previewCache.Batches.Count -gt 1) {
        "Encoding and background - Grid $($previewCache.Selected + 1)"
    } else { 'GIF encoding' }
    $choices = if (!$individualGif.Checked) { $batchSession.Shared }
               elseif ($batch) { $batch.Options } else { $batchDefaults }
    $grid.Settings.Color.Text = $choices.Background
    Update-GridOutputFormat
    foreach ($key in 'GifPalette','GifColorLimit','GifDither') {
        $box = $grid.Settings[$key]
        if ($choices[$key] -eq 'Auto') { $box.SelectedIndex = 0 }
        else { $box.SelectedIndex = $box.FindStringExact([string]$choices[$key]) }
    }
    if (!$individualGif.Checked) {
        if (!$batchSession.SharedMatch) {
            $batchSession.SharedMatch = Get-BatchPaletteMatch $previewCache.Folder @($previewCache.Batches | ForEach-Object { $_.Names })
        }
        $match = $batchSession.SharedMatch
    } else {
        $match = Get-BatchPaletteMatch $previewCache.Folder $batch.Names
    }
    foreach ($key in $match.Keys) { $paletteMatch[$key] = $match[$key] }
    if ($choices.ColorRange) {
        $background = ConvertFrom-GridHex $choices.Background
        $paletteMatch.Colors = Get-AutomaticRangeLimit ($choices.ColorRange.Colors.Count + [int]($background.A -lt 128))
        $paletteMatch.Mode = 'Custom range'
    }
    foreach ($box in $grid.Settings.GifPalette,$grid.Settings.GifColorLimit) {
        $auto = $box.SelectedIndex -eq 0
        $value = if ($box -eq $grid.Settings.GifPalette) { $paletteMatch.Mode } else { "$($paletteMatch.Colors) colors" }
        if ($box.Items[0] -ne "Auto ($value)") {
            if ($auto) { $box.SelectedIndex = -1 }
            $box.Items[0] = "Auto ($value)"
        }
        if ($auto) { $box.SelectedIndex = 0 }
        $box.Tag.Text = if ($auto) { $match.Hint } else { '' }
    }
    if ($choices -ne $batchDefaults) { $batchSession.Active = $choices }
    $resetGif.Enabled = $null -ne $batchSession.Active
    $customRangeButton.Enabled = $grid.Extension -eq '.gif' -and [bool]$batch
    Update-GridColorNotice
}

function Get-GreatestCommonDivisor([long]$a, [long]$b) {
    while ($b -ne 0) {
        $remainder = $a % $b
        $a = $b
        $b = $remainder
    }
    return $a
}

function Get-GridCycle($frameCounts) {
    $cycle = [long]1
    foreach ($frames in $frameCounts) {
        $cycle = [long]($cycle / (Get-GreatestCommonDivisor $cycle $frames)) * $frames
        if ($cycle -gt [int]::MaxValue) { throw 'The shared loop exceeds the maximum supported frame count.' }
    }
    return $cycle
}

function Get-GridInputNames([string]$folder, [string]$output, [long]$limit, [bool]$numbered = $false) {
    $excludeName = $null
    $numberedPattern = $null
    if ($output -and [IO.Path]::GetDirectoryName($output).TrimEnd('\') -eq $folder.TrimEnd('\')) {
        $excludeName = [IO.Path]::GetFileName($output)
        if ($numbered -and [IO.Path]::GetExtension($output) -eq '.gif') {
            $numberedPattern = '^' + [regex]::Escape([IO.Path]::GetFileNameWithoutExtension($output)) + '_[0-9]+\.gif$'
        }
    }
    Get-SortedGridImageNames $folder | Where-Object { $_ -ne $excludeName -and (-not $numberedPattern -or $_ -notmatch $numberedPattern) } |
        Select-Object -First ([Math]::Min($limit, [int]::MaxValue))
}

function Get-NumberedGridFilename([string]$target,[int]$index,[int]$total) {
    $base = [IO.Path]::GetFileNameWithoutExtension($target)
    $number = Format-GridNumber $index $total
    return "${base}_${number}$([IO.Path]::GetExtension($target))"
}

function Format-GridNumber([int]$index, [int]$total) {
    return $index.ToString('D' + $total.ToString().Length, [Globalization.CultureInfo]::InvariantCulture)
}

function Get-GridInputParts([string]$name) {
    if ($name -match '^(?<Source>.+) <(?<X>[0-9]+)/(?<Columns>[0-9]+), (?<Y>[0-9]+)/(?<Rows>[0-9]+)>$') {
        return @{ Source=$Matches.Source; X=([int]$Matches.X-1); Y=([int]$Matches.Y-1)
            Columns=[int]$Matches.Columns; Rows=[int]$Matches.Rows }
    }
}

function Get-GridInputOriginal([string]$name) {
    $part = Get-GridInputParts $name
    if ($part) { return $part.Source }
    return $name
}

function Get-GridInputPath([string]$folder,[string]$name) {
    Join-Path $folder (Get-GridInputOriginal $name)
}

function Get-GridInputKey([string]$folder,[string]$name) {
    $original = Get-GridInputOriginal $name
    (Join-Path $folder $original) + $name.Substring($original.Length)
}

function Expand-GridInputNames($names,$splits) {
    foreach ($name in $names) {
        $split = if ($splits) { $splits[$name] }
        if (!$split) { $name; continue }
        for ($y=1; $y -le $split.Rows; $y++) {
            for ($x=1; $x -le $split.Columns; $x++) {
                "$name <$x/$($split.Columns), $y/$($split.Rows)>"
            }
        }
    }
}

function Get-GridInputRectangle([string]$name,[int]$width,[int]$height) {
    $part = Get-GridInputParts $name
    if (!$part) { return [Drawing.Rectangle]::new(0,0,$width,$height) }
    if ($part.Columns -gt $width -or $part.Rows -gt $height) { throw "The selected split no longer fits $($part.Source)." }
    $left = [int][Math]::Floor($part.X*[double]$width/$part.Columns)
    $right = [int][Math]::Floor(($part.X+1)*[double]$width/$part.Columns)
    $top = [int][Math]::Floor($part.Y*[double]$height/$part.Rows)
    $bottom = [int][Math]::Floor(($part.Y+1)*[double]$height/$part.Rows)
    return [Drawing.Rectangle]::new($left,$top,($right-$left),($bottom-$top))
}

function Get-GridSourceOrder($names,$order) {
    $available = [Collections.Generic.HashSet[string]]::new([string[]]$names,[StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $order) { if ($available.Remove($name)) { $name } }
    foreach ($name in $names) { if ($available.Remove($name)) { $name } }
}

function Get-GridSelectedNames($panel, [string]$folder, [string]$output, [long]$limit) {
    $selection = $panel.Settings.GifSelection
    $physical = @(Get-GridInputNames $folder $output ([int]::MaxValue) $panel.Settings.SplitIntoGrids.Checked)
    if ($selection.Folder -eq $folder.TrimEnd('\')) {
        $physical = @(Get-GridSourceOrder $physical $selection.Order)
        $excluded = $selection.Excluded
        $splits = $selection.Splits
    }
    Expand-GridInputNames $physical $splits |
        Where-Object { -not $excluded -or -not $excluded.Contains($_) } |
        Select-Object -First ([Math]::Min($limit, [int]::MaxValue))
}

function Get-GridTileLayout($settings,[int]$columns,[int]$rows) {
    $blocked = $settings.TileMasks["$columns/$rows"]
    $area = [long]$columns * $rows
    return @{ Columns=$columns; Rows=$rows; Blocked=$blocked; Capacity=$area-$blocked.Count; Area=$area }
}

function Get-GridTileIndices($layout,[int]$count) {
    $used = 0
    for ($slot = [long]0; $slot -lt $layout.Area -and $used -lt $count; $slot++) {
        if ($layout.Blocked -and $layout.Blocked.Contains($slot)) { continue }
        $slot
        $used++
    }
}

function Show-CustomGridLayout($owner,$settings) {
    $columns = Get-Integer $settings.Columns 'Columns' 1 32767
    $rows = Get-Integer $settings.Rows 'Rows' 1 32767
    $current = Get-GridTileLayout $settings $columns $rows
    $blocked = [Collections.Generic.HashSet[long]]::new()
    if ($current.Blocked) { $blocked.UnionWith($current.Blocked) }
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Custom Layout'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.StartPosition = 'CenterParent'
    $dialog.ShowIcon = $false
    $dialog.Padding = '12,8,12,8'
    $canvas = New-Object Windows.Forms.Panel
    $canvas.AutoScroll = $true
    $canvas.Dock = 'Fill'
    $canvas.BackColor = [Drawing.SystemColors]::Window
    $step = [int][Math]::Max(15,[Math]::Min(34,[Math]::Floor(360/[Math]::Max($columns,$rows))))
    $gridWidth = $columns * $step - 3
    $gridHeight = $rows * $step - 3
    $canvas.AutoScrollMinSize = [Drawing.Size]::new(($gridWidth+8),($gridHeight+8))
    $getGridOrigin = {
        param($viewport)
        $scroll = $viewport.AutoScrollPosition
        $x = [Math]::Max(4,[Math]::Floor(($viewport.ClientSize.Width-$gridWidth)/2))
        $y = [Math]::Max(4,[Math]::Floor(($viewport.ClientSize.Height-$gridHeight)/2))
        return [Drawing.Point]::new(($x+$scroll.X),($y+$scroll.Y))
    }.GetNewClosure()
    $available = [Windows.Forms.Screen]::FromControl($owner).WorkingArea
    $width = [Math]::Min([Math]::Max(275,$canvas.AutoScrollMinSize.Width+24),$available.Width-24)
    $height = [Math]::Min($canvas.AutoScrollMinSize.Height+92,$available.Height-60)
    $dialog.ClientSize = [Drawing.Size]::new($width,$height)
    $dialog.Controls.Add($canvas)
    $note = New-Object Windows.Forms.Label
    $note.Dock = 'Top'
    $note.Height = 40
    $dialog.Controls.Add($note)
    $actions = New-Object Windows.Forms.FlowLayoutPanel
    $actions.Dock = 'Bottom'
    $actions.Height = 36
    $dialog.Controls.Add($actions)
    $apply = New-Object Windows.Forms.Button
    $apply.Text = 'Apply'
    $apply.DialogResult = 'OK'
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'
    $cancel.DialogResult = 'Cancel'
    $resetLayout = New-Object Windows.Forms.Button
    $resetLayout.Text = 'Reset'
    $actions.Controls.AddRange(@($apply,$cancel,$resetLayout))
    $dialog.AcceptButton = $apply
    $dialog.CancelButton = $cancel
    $area = $current.Area
    $refreshCount = {
        $available = $area - $blocked.Count
        $note.Text = "Blue tiles are used. Black tiles stay empty.`r`n$available / $area usable tiles"
        $apply.Enabled = $available -gt 0
    }.GetNewClosure()
    & $refreshCount
    $resetLayout.Add_Click({
        $blocked.Clear()
        & $refreshCount
        $canvas.Invalidate()
    }.GetNewClosure())
    $canvas.Add_Paint({
        param($sender,$eventArgs)
        $origin = & $getGridOrigin $sender
        $clip = $eventArgs.ClipRectangle
        $left = [Math]::Max(0,[Math]::Floor(($clip.Left-$origin.X)/$step))
        $top = [Math]::Max(0,[Math]::Floor(($clip.Top-$origin.Y)/$step))
        $right = [Math]::Min($columns,[Math]::Ceiling(($clip.Right-$origin.X)/$step))
        $bottom = [Math]::Min($rows,[Math]::Ceiling(($clip.Bottom-$origin.Y)/$step))
        for ($row=$top; $row -lt $bottom; $row++) {
            for ($column=$left; $column -lt $right; $column++) {
                $slot = [long]$row*$columns+$column
                $brush = if ($blocked.Contains($slot)) { [Drawing.Brushes]::Black } else { [Drawing.Brushes]::RoyalBlue }
                $eventArgs.Graphics.FillRectangle($brush,[int]($origin.X+$column*$step),
                    [int]($origin.Y+$row*$step),($step-3),($step-3))
            }
        }
    }.GetNewClosure())
    $canvas.Add_MouseClick({
        param($sender,$eventArgs)
        if ($eventArgs.Button -ne 'Left') { return }
        $origin = & $getGridOrigin $sender
        $x = $eventArgs.X-$origin.X
        $y = $eventArgs.Y-$origin.Y
        if ($x -lt 0 -or $y -lt 0 -or $x%$step -ge $step-3 -or $y%$step -ge $step-3) { return }
        $column = [Math]::Floor($x/$step)
        $row = [Math]::Floor($y/$step)
        if ($row -ge $rows -or $column -ge $columns) { return }
        $slot = [long]$row*$columns+$column
        if (!$blocked.Add($slot)) { [void]$blocked.Remove($slot) }
        & $refreshCount
        $sender.Invalidate()
    }.GetNewClosure())
    try {
        if ($dialog.ShowDialog($owner) -ne 'OK' -or !$apply.Enabled) { return $false }
        $settings.TileMasks["$columns/$rows"] = $blocked
        return $true
    } finally { $dialog.Dispose() }
}

function Get-GridPackedParts($layout,[string[]]$names) {
    if (-not ('GridPartPacking2D' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;

public static class GridPartPacking2D
{
    private sealed class Tile
    {
        public int Input;
        public bool Group;
    }

    private sealed class Planner
    {
        private readonly int columns, rows;
        private readonly long area;
        private readonly HashSet<long> blocked;
        private readonly Dictionary<long, Tile> used = new Dictionary<long, Tile>();
        private readonly long[] positions;
        private long cursor;

        public Planner(int columns, int rows, long[] masked, int count)
        {
            this.columns = columns;
            this.rows = rows;
            area = (long)columns * rows;
            blocked = new HashSet<long>(masked);
            positions = new long[count];
        }

        public long[] Place(int[] lengths, int[] xs, int[] ys)
        {
            int start = 0;
            foreach (int length in lengths)
            {
                if (length == 1) AddSingle(start);
                else
                {
                    int minX = xs.Skip(start).Take(length).Min(), minY = ys.Skip(start).Take(length).Min();
                    var pieces = Enumerable.Range(start, length).GroupBy(i =>
                        new Point((xs[i] - minX) / columns, (ys[i] - minY) / rows));
                    foreach (var piece in pieces)
                        PlaceBlock(piece.ToArray(), xs, ys, piece.Key.X == 0 && piece.Key.Y == 0);
                }
                start += length;
            }
            return positions;
        }

        private void AddSingle(int input)
        {
            cursor = Next(cursor);
            used[cursor] = new Tile { Input = input };
            positions[input] = cursor;
        }

        private long Next(long slot)
        {
            while (blocked.Contains(slot % area) || used.ContainsKey(slot)) slot++;
            return slot;
        }

        private void PlaceBlock(int[] inputs, int[] xs, int[] ys, bool canMoveEarlier)
        {
            int minX = inputs.Min(i => xs[i]), minY = inputs.Min(i => ys[i]);
            int width = inputs.Max(i => xs[i]) - minX + 1, height = inputs.Max(i => ys[i]) - minY + 1;
            var offsets = inputs.Select(i => (long)(ys[i] - minY) * columns + xs[i] - minX).ToArray();
            cursor = Next(cursor);
            long board = cursor / area * area;
            long anchor = canMoveEarlier ? Find(cursor, board, -1, width, height, offsets, true) : -1;
            if (anchor < 0) anchor = Find(cursor, board + area - 1, 1, width, height, offsets, false);
            if (anchor < 0) anchor = Find(board + area, board + 2 * area - 1, 1, width, height, offsets, false);
            if (anchor < 0)
            {
                // A custom mask can make the rectangle impossible even on an empty grid.
                if (height > 1)
                    foreach (var row in inputs.GroupBy(i => ys[i])) PlaceBlock(row.ToArray(), xs, ys, false);
                else
                    foreach (int input in inputs) AddSingle(input);
                return;
            }

            var displaced = new List<Tile>();
            for (int i = 0; i < inputs.Length; i++)
            {
                long slot = anchor + offsets[i];
                Tile prior;
                if (used.TryGetValue(slot, out prior)) displaced.Add(prior);
                used[slot] = new Tile { Input = inputs[i], Group = true };
                positions[inputs[i]] = slot;
            }
            foreach (var tile in displaced) AddSingle(tile.Input);
        }

        private long Find(long from, long to, int step, int width, int height, long[] offsets, bool moveSingles)
        {
            for (long slot = from; step > 0 ? slot <= to : slot >= to; slot += step)
            {
                long local = slot % area;
                if (local % columns + width > columns || local / columns + height > rows) continue;
                bool available = true;
                foreach (long offset in offsets)
                {
                    long part = slot + offset;
                    Tile occupied;
                    if (blocked.Contains(part % area) ||
                        (used.TryGetValue(part, out occupied) && (!moveSingles || occupied.Group)))
                    {
                        available = false;
                        break;
                    }
                }
                if (available) return slot;
            }
            return -1;
        }
    }

    public static long[] Place(int columns, int rows, long[] masked, int[] lengths, int[] xs, int[] ys)
    {
        return new Planner(columns, rows, masked, xs.Length).Place(lengths, xs, ys);
    }
}
"@ -ReferencedAssemblies 'System.dll','System.Core.dll','System.Drawing.dll'
    }
    $lengths = [Collections.Generic.List[int]]::new()
    $xs = [Collections.Generic.List[int]]::new()
    $ys = [Collections.Generic.List[int]]::new()
    $previous = $null
    foreach ($name in $names) {
        $part = Get-GridInputParts $name
        if ($part -and $previous -and $part.Source -eq $previous.Source) { $lengths[$lengths.Count-1]++ }
        else { $lengths.Add(1) }
        $xs.Add([int]$part.X)
        $ys.Add([int]$part.Y)
        $previous = $part
    }
    $mask = [long[]]@(if ($layout.Blocked) { $layout.Blocked })
    [GridPartPacking2D]::Place($layout.Columns,$layout.Rows,$mask,$lengths.ToArray(),$xs.ToArray(),$ys.ToArray())
}

function Move-GridInputOrder($state,[string]$name,[int]$direction) {
    $index = [Array]::IndexOf($state.Order,(Get-GridInputOriginal $name))
    $neighbor = $index + $direction
    if ($index -lt 0 -or $neighbor -lt 0 -or $neighbor -ge $state.Order.Count) { return $false }
    $state.Order[$index] = $state.Order[$neighbor]
    $state.Order[$neighbor] = Get-GridInputOriginal $name
    return $true
}

function Get-GridBatches($panel, [string]$folder, [string]$output) {
    $columns = Get-Integer $panel.Settings.Columns 'Columns' 1 2147483647
    $rows = Get-Integer $panel.Settings.Rows 'Rows' 1 2147483647
    $layout = Get-GridTileLayout $panel.Settings $columns $rows
    $capacity = $layout.Capacity
    if ($capacity -lt 1) { return }
    $numbered = $panel.Settings.SplitIntoGrids.Checked
    $limit = if ($numbered) { [int]::MaxValue } else { $capacity }
    $selection = $panel.Settings.GifSelection
    $hasSplits = $selection.Folder -eq $folder.TrimEnd('\') -and $selection.Splits.Count
    $names = @(Get-GridSelectedNames $panel $folder $output $(if ($hasSplits) { [int]::MaxValue } else { $limit }))
    $placements = if ($hasSplits) {
        $packed = @(Get-GridPackedParts $layout $names)
        $boards = [ordered]@{}
        for ($i=0; $i -lt $packed.Count; $i++) {
            $board = [long][Math]::Floor($packed[$i] / $layout.Area)
            if (!$numbered -and $board -ne 0) { continue }
            if (!$boards.Contains([string]$board)) { $boards[[string]$board] = [Collections.Generic.List[object]]::new() }
            $boards[[string]$board].Add(@{ Name=$names[$i]; Slot=([long]$packed[$i] % $layout.Area) })
        }
        foreach ($board in ($boards.Keys | Sort-Object { [long]$_ })) {
            $tiles = @($boards[$board] | Sort-Object { $_.Slot })
            @{ Names=@($tiles | ForEach-Object Name); Slots=@($tiles | ForEach-Object Slot) }
        }
    } else {
        for ($start=0; $start -lt $names.Count; $start += $capacity) {
            $last = [Math]::Min($start + $capacity,$names.Count)-1
            $members = @($names[$start..$last])
            @{ Names=$members; Slots=@(Get-GridTileIndices $layout $members.Count) }
        }
    }
    $previousIndex = -1
    foreach ($placement in $placements) {
        $previousIndex++
        $members = $placement.Names
        $key = $members -join "|"
        if ($batchSession.Folder -ne $folder) {
            $batchSession.Options.Clear()
            $batchSession.Folder = $folder
        }
        if (!$batchSession.Options.ContainsKey($key)) {
            $previous = if ($batchSession.Refresh -and $previewCache.Folder -eq $folder -and $previousIndex -lt $previewCache.Batches.Count) { $previewCache.Batches[$previousIndex] }
            $batchSession.Options[$key] = if ($previous) { $previous.Options.Clone() } else { $batchDefaults.Clone() }
        }
        $slots = $placement.Slots
        $slotToImage = @{}
        for ($i=0; $i -lt $slots.Count; $i++) { $slotToImage[$slots[$i]] = $i }
        @{ Names=$members; Slots=$slots; SlotToImage=$slotToImage; Options=$batchSession.Options[$key] }
    }
}

function Set-GifSelectionRow($state, [int]$index, [bool]$extend) {
    if ($index -lt 0 -or $index -ge $state.Checked.Count) { return }
    if ($extend -and $state.Anchor -ge 0) {
        $lo = [Math]::Min($state.Anchor, $index)
        $hi = [Math]::Max($state.Anchor, $index)
        for ($i = $lo; $i -le $hi; $i++) { $state.Checked[$i] = $true }
    } else {
        $state.Checked[$index] = -not $state.Checked[$index]
        $state.Anchor = $index
    }
}

function Close-GifSelectionImage($item) {
    if ($item) {
        $item.Image.Dispose()
        $item.Stream.Dispose()
    }
}

function Get-GifSelectionImage([string]$path) {
    $item = Get-GridImageInfo $path $true
    try {
        $endTimes = New-Object 'Collections.Generic.List[long]'
        $period = [long]0
        $delay = if (0x5100 -in $item.Image.PropertyIdList) { $item.Image.GetPropertyItem(0x5100).Value }
        for ($frame = 0; $frame -lt $item.Frames; $frame++) {
            $offset = $frame * 4
            $ms = [long]100
            if ($delay -and $offset + 3 -lt $delay.Length) {
                $ms = [long][BitConverter]::ToUInt32($delay, $offset) * 10
                if ($ms -eq 0) { $ms = 100 }
            }
            $period += $ms
            $endTimes.Add($period)
        }
        $item.EndTimes = $endTimes
        $item.Period = $period
        return $item
    } catch {
        Close-GifSelectionImage $item
        throw
    }
}

function Get-GifSelectionFrame($item, [long]$elapsedMilliseconds) {
    $time = $elapsedMilliseconds % $item.Period
    $frame = $item.EndTimes.BinarySearch($time)
    if ($frame -lt 0) { return (-bnot $frame) }
    return ($frame + 1)
}

function Select-CustomGifColor($owner,[string]$initial) {
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Custom background color'
    $dialog.StartPosition = 'CenterParent'; $dialog.ShowIcon = $false
    $dialog.FormBorderStyle = 'FixedDialog'; $dialog.MaximizeBox = $false; $dialog.MinimizeBox = $false
    $dialog.ClientSize = [Drawing.Size]::new(286,80)
    $label = New-Object Windows.Forms.Label
    $label.Text = 'HEX #'; $label.SetBounds(10,12,44,24); $label.TextAlign = 'MiddleLeft'
    $field = New-Object Windows.Forms.TextBox
    $field.Text = $initial; $field.SetBounds(56,12,98,24); $field.AccessibleName = 'HEX color'
    $pick = New-Object Windows.Forms.Button
    $pick.Text = 'Pick...'; $pick.SetBounds(164,10,110,27)
    $ok = New-Object Windows.Forms.Button
    $ok.Text = 'OK'; $ok.SetBounds(98,44,84,27); $ok.DialogResult = 'OK'
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'; $cancel.SetBounds(190,44,84,27); $cancel.DialogResult = 'Cancel'
    $field.Add_TextChanged({ $ok.Enabled = $field.Text.Trim() -match '^#?[a-f0-9]{6}$' }.GetNewClosure())
    $pick.Add_Click({
        $picker = New-Object Windows.Forms.ColorDialog
        $picker.FullOpen = $true
        $hex = $field.Text.Trim().TrimStart('#')
        if ($hex -match '^[a-f0-9]{6}$') { $picker.Color = [Drawing.ColorTranslator]::FromHtml('#' + $hex) }
        try {
            if ($picker.ShowDialog($dialog) -eq 'OK') {
                $field.Text = '{0:X2}{1:X2}{2:X2}' -f $picker.Color.R,$picker.Color.G,$picker.Color.B
            }
        } finally { $picker.Dispose() }
    }.GetNewClosure())
    $dialog.Controls.AddRange(@($label,$field,$pick,$ok,$cancel))
    $dialog.AcceptButton = $ok; $dialog.CancelButton = $cancel; $dialog.ActiveControl = $field
    try {
        if ($dialog.ShowDialog($owner) -eq 'OK') { return $field.Text.Trim().TrimStart('#').ToUpperInvariant() }
    } finally { $dialog.Dispose() }
}

function Show-GridSplitOptions($owner,[string]$path,[int]$width,[int]$height,$initial) {
    $preview = Get-GifSelectionImage $path
    $dialog = New-Object Windows.Forms.Form
    $timer = New-Object Windows.Forms.Timer
    try {
        $dialog.Text = 'Split selected images'
        $dialog.ShowIcon = $false
        $dialog.StartPosition = 'CenterParent'
        $dialog.Font = $owner.Font
        $dialog.ClientSize = [Drawing.Size]::new(622,510)
        $dialog.MinimumSize = [Drawing.Size]::new(490,400)
        $layout = New-Object Windows.Forms.TableLayoutPanel
        $layout.Dock = 'Fill'
        $layout.Padding = '10,8,10,8'
        $layout.ColumnCount = 2; $layout.RowCount = 3
        [void]$layout.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',124))
        [void]$layout.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
        [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',43))
        [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
        [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',41))
        $dialog.Controls.Add($layout)

        $canvas = New-Object Windows.Forms.UserControl
        $canvas.Dock = 'Fill'
        $canvas.AccessibleName = 'Animated split preview'
        $canvas.BackColor = [Drawing.Color]::FromArgb(45,48,54)
        $buffering = [Windows.Forms.Control].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic')
        $buffering.SetValue($canvas,$true,$null)
        $layout.Controls.Add($canvas,1,1)

        $topHost = New-Object Windows.Forms.Panel
        $topHost.Dock = 'Fill'
        $layout.Controls.Add($topHost,1,0)
        $top = New-Object Windows.Forms.FlowLayoutPanel
        $top.AutoSize = $true; $top.WrapContents = $false
        $topHost.Controls.Add($top)
        $leftHost = New-Object Windows.Forms.Panel
        $leftHost.Dock = 'Fill'
        $layout.Controls.Add($leftHost,0,1)
        $left = New-Object Windows.Forms.FlowLayoutPanel
        $left.AutoSize = $true; $left.WrapContents = $false
        $left.FlowDirection = 'TopDown'
        $leftHost.Controls.Add($left)
        $alignControls = {
            $top.Left = [Math]::Max(0,[Math]::Floor(($topHost.ClientSize.Width-$top.PreferredSize.Width)/2))
            $left.Top = [Math]::Max(0,[Math]::Floor(($leftHost.ClientSize.Height-$left.PreferredSize.Height)/2))
        }.GetNewClosure()
        $topHost.Add_SizeChanged($alignControls)
        $leftHost.Add_SizeChanged($alignControls)
        $vertical = New-Object Windows.Forms.Label
        $vertical.AutoSize = $true; $vertical.Margin = '6,8,3,3'
        $horizontal = New-Object Windows.Forms.Label
        $horizontal.AutoSize = $true; $horizontal.Margin = '3,8,3,3'

        $buttons = @{}
        foreach ($axis in 'Vertical','Horizontal') {
            foreach ($delta in -1,1) {
                $button = New-Object Windows.Forms.Button
                $button.Text = if ($delta -lt 0) { '-' } else { '+' }
                $button.AccessibleName = if ($delta -lt 0) { "Remove $($axis.ToLowerInvariant()) cut" } else { "Add $($axis.ToLowerInvariant()) cut" }
                $button.Size = [Drawing.Size]::new(44,29)
                $button.Tag = @{ Axis=$axis; Delta=$delta }
                $buttons["$axis/$delta"] = $button
            }
        }
        $top.Controls.AddRange(@($buttons['Vertical/-1'],$buttons['Vertical/1'],$vertical))
        $left.Controls.AddRange(@($horizontal,$buttons['Horizontal/-1'],$buttons['Horizontal/1']))

        $footer = New-Object Windows.Forms.FlowLayoutPanel
        $footer.Dock = 'Fill'; $footer.FlowDirection = 'RightToLeft'; $footer.WrapContents = $false
        $layout.Controls.Add($footer,0,2); $layout.SetColumnSpan($footer,2)
        $apply = New-Object Windows.Forms.Button
        $apply.Text = 'Apply'; $apply.DialogResult = 'OK'; $apply.Size = [Drawing.Size]::new(85,29)
        $cancel = New-Object Windows.Forms.Button
        $cancel.Text = 'Cancel'; $cancel.DialogResult = 'Cancel'; $cancel.Size = [Drawing.Size]::new(85,29)
        $reset = New-Object Windows.Forms.Button
        $reset.Text = 'Reset cuts'; $reset.Size = [Drawing.Size]::new(92,29)
        $pieces = New-Object Windows.Forms.Label
        $pieces.AutoSize = $true; $pieces.Margin = '6,8,7,3'
        $footer.Controls.AddRange(@($cancel,$apply,$reset,$pieces))
        $dialog.AcceptButton = $apply; $dialog.CancelButton = $cancel

        $state = @{
            Vertical=[Math]::Max(0,[Math]::Min($width-1,[int]$initial.Columns-1))
            Horizontal=[Math]::Max(0,[Math]::Min($height-1,[int]$initial.Rows-1))
        }
        $update = {
            $vertical.Text = "Vertical cuts: $($state.Vertical)"
            $horizontal.Text = "Horizontal cuts: $($state.Horizontal)"
            $pieces.Text = "$([long]($state.Vertical+1)*($state.Horizontal+1)) pieces"
            & $alignControls
            $buttons['Vertical/-1'].Enabled = $state.Vertical -gt 0
            $buttons['Vertical/1'].Enabled = $state.Vertical -lt $width-1
            $buttons['Horizontal/-1'].Enabled = $state.Horizontal -gt 0
            $buttons['Horizontal/1'].Enabled = $state.Horizontal -lt $height-1
            $canvas.Invalidate()
        }.GetNewClosure()
        foreach ($button in $buttons.Values) {
            $button.Add_Click({
                param($sender,$eventArgs)
                $state[$sender.Tag.Axis] += $sender.Tag.Delta
                & $update
            }.GetNewClosure())
        }
        $reset.Add_Click({ $state.Vertical=0; $state.Horizontal=0; & $update }.GetNewClosure())
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $frameAtTime = ${function:Get-GifSelectionFrame}
        $canvas.Add_Paint({
            param($sender,$eventArgs)
            $graphics = $eventArgs.Graphics
            $scale = [Math]::Min(([Math]::Max(1,$sender.Width-20))/$preview.Width,([Math]::Max(1,$sender.Height-20))/$preview.Height)
            $w = $preview.Width*$scale; $h = $preview.Height*$scale
            $x = ($sender.Width-$w)/2; $y = ($sender.Height-$h)/2
            $bounds = [Drawing.RectangleF]::new($x,$y,$w,$h)
            $graphics.FillRectangle([Drawing.Brushes]::White,$bounds)
            if ($preview.Frames -gt 1) {
                $frame = & $frameAtTime $preview $clock.ElapsedMilliseconds
                if ($preview.Frame -ne $frame) {
                    [void]$preview.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time,$frame)
                    $preview.Frame = $frame
                }
            }
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
            $graphics.DrawImage($preview.Image,$bounds)
            $shadow = [Drawing.Pen]::new([Drawing.Color]::FromArgb(195,0,0,0),3)
            $line = [Drawing.Pen]::new([Drawing.Color]::White,1)
            $line.DashStyle = 'Dash'
            try {
                for ($i=1; $i -le $state.Vertical; $i++) {
                    $cut = [single]($x+[Math]::Floor($i*[double]$preview.Width/($state.Vertical+1))*$scale)
                    $graphics.DrawLine($shadow,$cut,[single]$y,$cut,[single]($y+$h))
                    $graphics.DrawLine($line,$cut,[single]$y,$cut,[single]($y+$h))
                }
                for ($i=1; $i -le $state.Horizontal; $i++) {
                    $cut = [single]($y+[Math]::Floor($i*[double]$preview.Height/($state.Horizontal+1))*$scale)
                    $graphics.DrawLine($shadow,[single]$x,$cut,[single]($x+$w),$cut)
                    $graphics.DrawLine($line,[single]$x,$cut,[single]($x+$w),$cut)
                }
            } finally { $line.Dispose(); $shadow.Dispose() }
        }.GetNewClosure())
        if ($preview.Frames -gt 1) {
            $timer.Interval = 30
            $timer.Add_Tick({
                if ($preview.Frame -ne (& $frameAtTime $preview $clock.ElapsedMilliseconds)) { $canvas.Invalidate() }
            }.GetNewClosure())
            $timer.Start()
        }
        & $update
        if ($dialog.ShowDialog($owner) -eq 'OK') {
            return @{ Columns=($state.Vertical+1); Rows=($state.Horizontal+1) }
        }
    } finally {
        $timer.Dispose()
        $dialog.Dispose()
        Close-GifSelectionImage $preview
    }
}

function Show-GridGifSelection($panel, $owner) {
    $folder = (Get-FullPath $panel.Source.Text)
    if (-not [IO.Directory]::Exists($folder)) { throw 'Choose an existing input folder first.' }
    $output = try { Get-FullPath $panel.Target.Text } catch { $null }
    if ($output -and -not [IO.Path]::HasExtension($output)) { $output += $panel.Extension }
    $physicalNames = @(Get-GridInputNames $folder $output ([int]::MaxValue) $panel.Settings.SplitIntoGrids.Checked)
    if (-not $physicalNames.Count) { throw 'There are no GIF, PNG or JPEG files in this folder.' }
    $selection = $panel.Settings.GifSelection
    $splits = if ($selection.Folder -eq $folder.TrimEnd('\')) { $selection.Splits.Clone() } else { @{} }
    $order = if ($selection.Folder -eq $folder.TrimEnd('\')) { $selection.Order }
    $orderedNames = @(Get-GridSourceOrder $physicalNames $order)
    $state = @{ Order = $orderedNames; Names = @(Expand-GridInputNames $orderedNames $splits)
        Anchor = -1; Cache = @{}; FocusedIndex = 0; Columns = 1; CellWidth = 142; Hover = -1 }
    $state.Checked = [bool[]]::new($state.Names.Count)
    for ($i = 0; $i -lt $state.Names.Count; $i++) {
        $state.Checked[$i] = $selection.Folder -ne $folder.TrimEnd('\') -or -not $selection.Excluded.Contains($state.Names[$i])
    }

    $chooseSplit = ${function:Show-GridSplitOptions}
    $splitParts = ${function:Get-GridInputParts}
    $readDimensions = ${function:Get-GridImageInfo}
    $expandNames = ${function:Expand-GridInputNames}
    $inputPath = ${function:Get-GridInputPath}
    $inputCrop = ${function:Get-GridInputRectangle}
    $moveOrder = ${function:Move-GridInputOrder}
    $releaseImage = ${function:Close-GifSelectionImage}

    $selector = New-Object Windows.Forms.Form
    $selector.Text = "Manage input images - $appTitle"
    $selector.ShowIcon = $false
    $selector.ShowInTaskbar = $false
    $selector.StartPosition = 'CenterParent'
    $selector.Font = $owner.Font
    $selector.AutoScaleMode = 'Font'
    $selector.ClientSize = [Drawing.Size]::new(700, 557)
    $selector.MinimumSize = [Drawing.Size]::new(460, 340)
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Padding = '8,6,8,6'
    $layout.ColumnCount = 1
    $layout.RowCount = 3
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 49)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 39)))
    $selector.Controls.Add($layout)
    $draft = @{}
    foreach ($name in $state.Names) { $draft[$name] = (Get-GifBackground $folder $name).Clone() }
    $pickPalette = ${function:Select-PaletteColor}
    $pickCustom = ${function:Select-CustomGifColor}
    $getEntries = ${function:Get-PaletteEntries}
    $layoutColumns = Get-Integer $panel.Settings.Columns 'Columns' 1 2147483647
    $layoutRows = Get-Integer $panel.Settings.Rows 'Rows' 1 2147483647
    $gridCapacity = (Get-GridTileLayout $panel.Settings $layoutColumns $layoutRows).Capacity
    if ($gridCapacity -lt 1) { throw 'Enter positive grid dimensions first.' }
    $editBackground = {
        param([int]$index,[bool]$all)
        $name = $state.Names[$index]
        $dialog = New-Object Windows.Forms.Form
        $dialog.Text = if ($all) { 'Set all GIF backgrounds' } else { $name }
        $dialog.ClientSize = [Drawing.Size]::new(252,48); $dialog.StartPosition = 'CenterParent'
        $dialog.ShowIcon = $false; $dialog.FormBorderStyle = 'FixedDialog'; $dialog.MaximizeBox = $false
        $custom = New-Object Windows.Forms.Button
        $custom.Text = 'Custom color...'; $custom.SetBounds(7,8,115,30); $custom.DialogResult = 'Yes'
        $palette = New-Object Windows.Forms.Button
        $palette.Text = 'Input palette...'; $palette.SetBounds(128,8,115,30); $palette.DialogResult = 'No'
        $dialog.Controls.AddRange(@($custom,$palette))
        try { $answer = $dialog.ShowDialog($selector) } finally { $dialog.Dispose() }
        if ($answer -notin 'Yes','No') { return }
        try {
                if ($answer -eq 'No') {
                    $included = @(for ($k=0; $k -lt $state.Names.Count; $k++) { if ($state.Checked[$k] -or (!$all -and $state.Names[$k] -eq $name)) { $state.Names[$k] } })
                    $groups = @(for ($k=0; $k -lt $included.Count; $k += $gridCapacity) {
                        $last = [Math]::Min($k + $gridCapacity,$included.Count) - 1
                        $members = @($included[$k..$last])
                        if ($all -or $name -in $members) { @{ Names = $members } }
                        if ($all -and !$panel.Settings.SplitIntoGrids.Checked) { break }
                    })
                    $shared = if ($groups.Count -gt 1) { ,@(& $getEntries $folder $groups) }
                    $hex = & $pickPalette $selector @(& $getEntries $folder $groups $true) $shared
                } else {
                    $hex = & $pickCustom $selector $draft[$name].Hex
                }
                if ($hex) {
                    foreach ($key in $(if ($all) { $state.Names } else { $name })) { $draft[$key].Enabled = $true; $draft[$key].Hex = $hex }
                    $selector.Invalidate($true)
                }
            } catch { [void][Windows.Forms.MessageBox]::Show($selector,$_.Exception.Message,'Background color') }
    }.GetNewClosure()

    $summary = New-Object Windows.Forms.Label
    $summary.Dock = 'Fill'
    $summary.TextAlign = 'MiddleLeft'
    $layout.Controls.Add($summary, 0, 0)

    $files = New-Object Windows.Forms.UserControl
    $files.Dock = 'Fill'
    $files.TabStop = $true
    $files.BackColor = [Drawing.SystemColors]::Control
    $files.AccessibleName = 'GIF selection tiles'
    $buffering = [Windows.Forms.Control].GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic')
    $buffering.SetValue($files, $true, $null)
    $fileScroll = New-Object Windows.Forms.VScrollBar
    $fileScroll.Dock = 'Right'
    $fileScroll.TabStop = $false
    $files.Controls.Add($fileScroll)
    $layout.Controls.Add($files, 0, 1)
    $tileHeight = 141
    $tileToolTip = New-Object Windows.Forms.ToolTip
    $setTileLayout = {
        $width = [Math]::Max(1, $files.ClientSize.Width - $fileScroll.Width)
        $state.Columns = [Math]::Max(1, [int][Math]::Floor($width / 142))
        $state.CellWidth = [Math]::Max(1, [int][Math]::Floor($width / $state.Columns))
        $rows = [int][Math]::Ceiling($state.Names.Count / $state.Columns)
        $page = [Math]::Max(1, [int][Math]::Floor($files.ClientSize.Height / $tileHeight))
        $fileScroll.Maximum = $rows - 1
        $fileScroll.LargeChange = [Math]::Min($page, $rows)
        $fileScroll.Value = [Math]::Min($fileScroll.Value, [Math]::Max(0, $rows - $page))
        $fileScroll.Visible = $rows -gt $page
        $files.Invalidate()
    }.GetNewClosure()
    $files.Add_SizeChanged($setTileLayout)
    $fileScroll.Add_ValueChanged({ $files.Invalidate() }.GetNewClosure())
    $files.Add_MouseEnter({ [void]$files.Focus() }.GetNewClosure())
    $files.Add_MouseWheel({
        param($sender, $eventArgs)
        if (-not $fileScroll.Visible) { return }
        $limit = $fileScroll.Maximum - $fileScroll.LargeChange + 1
        $step = if ($eventArgs.Delta -lt 0) { 1 } else { -1 }
        $fileScroll.Value = [Math]::Max(0, [Math]::Min($limit, $fileScroll.Value + $step))
        if ($eventArgs -is [Windows.Forms.HandledMouseEventArgs]) { $eventArgs.Handled = $true }
    }.GetNewClosure())

    $actions = New-Object Windows.Forms.Panel
    $actions.Dock = 'Fill'
    $selectionActions = New-Object Windows.Forms.FlowLayoutPanel
    $selectionActions.Dock = 'Left'
    $imageActions = New-Object Windows.Forms.FlowLayoutPanel
    $imageActions.Dock = 'Right'
    foreach ($group in $selectionActions,$imageActions) {
        $group.WrapContents = $false
        $actions.Controls.Add($group)
    }
    $layout.Controls.Add($actions, 0, 2)
    $selectAll = New-Object Windows.Forms.Button
    $selectAll.Text = 'Select all'
    $selectAll.AutoSize = $true
    $clearSelection = New-Object Windows.Forms.Button
    $clearSelection.Text = 'Clear selection'
    $clearSelection.AutoSize = $true
    $applySelection = New-Object Windows.Forms.Button
    $applySelection.Text = 'Apply'
    $applySelection.DialogResult = 'OK'
    $cancelSelection = New-Object Windows.Forms.Button
    $cancelSelection.Text = 'Cancel'
    $cancelSelection.DialogResult = 'Cancel'
    $setAll = New-Object Windows.Forms.Button
    $setAll.Text = 'Set all backgrounds...'
    $setAll.Add_Click({ & $editBackground 0 $true; & $state.UpdateTiles }.GetNewClosure())
    $splitImages = New-Object Windows.Forms.Button
    $splitImages.Text = 'Split selected GIF(s)'
    foreach ($action in $selectAll,$clearSelection,$setAll,$splitImages,$applySelection,$cancelSelection) {
        $action.AutoSize = $false
        $width = [Math]::Max(72,[Windows.Forms.TextRenderer]::MeasureText($action.Text,$action.Font).Width + 18)
        $action.Size = [Drawing.Size]::new($width,28)
    }
    $selectionActions.Controls.AddRange(@($applySelection,$cancelSelection))
    $imageActions.Controls.AddRange(@($selectAll,$clearSelection,$setAll,$splitImages))
    foreach ($group in $selectionActions,$imageActions) {
        $group.Width = ($group.Controls | ForEach-Object { $_.Width + $_.Margin.Horizontal } | Measure-Object -Sum).Sum
    }
    $minimumWidth = $selectionActions.Width + $imageActions.Width + 54
    $selector.MinimumSize = [Drawing.Size]::new($minimumWidth,340)
    $selector.Width = [Math]::Max($selector.Width,$minimumWidth)
    $controlsByIndex = @{}
    $disposeTile = {
        param($row)
        foreach ($arrow in $row.Tag) { $arrow.Dispose() }
        $row.Dispose()
    }.GetNewClosure()
    $state.UpdateTiles = {
        $first = $fileScroll.Value * $state.Columns
        $limit = [Math]::Min($state.Names.Count,$first + [int][Math]::Ceiling($files.ClientSize.Height / $tileHeight) * $state.Columns)
        foreach ($idx in @($controlsByIndex.Keys)) {
            if ($idx -lt $first -or $idx -ge $limit) { & $disposeTile $controlsByIndex[$idx]; $controlsByIndex.Remove($idx) }
        }
        for ($idx=$first; $idx -lt $limit; $idx++) {
            $row = $controlsByIndex[$idx]
            if (!$row) {
                $row = New-Object Windows.Forms.Panel
                $check = New-Object Windows.Forms.CheckBox
                $check.Text = 'Background'; $check.Tag = @{ Background = $draft[$state.Names[$idx]]; Canvas = $files }; $check.Dock = 'Fill'
                $check.AccessibleName = 'Enable background for ' + $state.Names[$idx]
                $check.Add_Click({ param($sender,$e)
                    $sender.Tag.Background.Enabled = $sender.Checked; $sender.Tag.Canvas.Invalidate()
                })
                $button = New-Object Windows.Forms.Button
                $button.Text = 'Set...'; $button.Tag = @{ Index = $idx; Edit = $editBackground; State = $state }; $button.Dock = 'Right'; $button.Width = 45
                $button.AccessibleName = 'Set background for ' + $state.Names[$idx]
                $button.Add_Click({ param($sender,$e)
                    & $sender.Tag.Edit $sender.Tag.Index $false; & $sender.Tag.State.UpdateTiles
                })
                $row.Controls.AddRange(@($check,$button)); $files.Controls.Add($row)
                $name = $state.Names[$idx]
                $part = & $splitParts $name
                $row.Tag = @(foreach ($direction in -1,1) {
                    if ($part -and $direction -lt 0 -and ($part.X -ne 0 -or $part.Y -ne 0)) { continue }
                    if ($part -and $direction -gt 0 -and ($part.X -ne $part.Columns-1 -or $part.Y -ne $part.Rows-1)) { continue }
                    $arrow = New-Object Windows.Forms.Button
                    $arrow.Text = if ($direction -lt 0) { [string][char]0x25C0 } else { [string][char]0x25B6 }
                    $arrow.TabStop = $false
                    $arrow.UseVisualStyleBackColor = $true
                    $arrow.Size = [Drawing.Size]::new(22,24)
                    $edge = if ($direction -lt 0) { 'left' } else { 'right' }
                    $source = if ($part) { $part.Source } else { $name }
                    $arrow.AccessibleName = "Move $source $edge"
                    $arrow.Tag = @{ Index=$idx; Name=$name; Direction=$direction; State=$state }
                    $arrow.Enabled = if ($direction -lt 0) { $idx -gt 0 } else { $idx -lt $state.Names.Count-1 }
                    $arrow.Add_Click({
                        param($sender,$eventArgs)
                        $move = $sender.Tag
                        & $move.State.MoveTile $move.Index $move.Name $move.Direction
                    })
                    $files.Controls.Add($arrow)
                    $tileToolTip.SetToolTip($arrow,$arrow.AccessibleName)
                    $arrow
                })
                $controlsByIndex[$idx] = $row
            }
            $row.Controls[0].Checked = $draft[$state.Names[$idx]].Enabled
            $offset = $idx - $first
            $tileX = ($offset % $state.Columns)*$state.CellWidth
            $tileY = [int][Math]::Floor($offset/$state.Columns)*$tileHeight
            $row.SetBounds((7+$tileX),(105+$tileY),($state.CellWidth-15),25)
            foreach ($arrow in $row.Tag) {
                $x = if ($arrow.Tag.Direction -lt 0) { $tileX+4 } else { $tileX+$state.CellWidth-4-$arrow.Width }
                $y = $tileY+[int][Math]::Floor(($tileHeight-$arrow.Height)/2)
                $arrow.Location = [Drawing.Point]::new($x,$y)
            }
        }
    }.GetNewClosure()
    $files.Add_SizeChanged($state.UpdateTiles)
    $fileScroll.Add_ValueChanged($state.UpdateTiles)
    $selector.AcceptButton = $applySelection
    $selector.CancelButton = $cancelSelection

    $refresh = {
        $count = 0
        foreach ($included in $state.Checked) { if ($included) { $count++ } }
        $splitImages.Enabled = $count -gt 0
        $summary.Text = "$count of $($state.Names.Count) selected. Click to toggle or Shift-click for a range." +
            [Environment]::NewLine + 'Click a tile edge arrow to move an image. The outer arrows move an entire split group.'
        $summary.AutoEllipsis = $true
        $files.AccessibleDescription = $summary.Text + ' ' + $state.Names[$state.FocusedIndex]
        $files.Invalidate()
    }.GetNewClosure()
    $rebuildTiles = {
        param($included,$affected)
        $focused = $state.Names[$state.FocusedIndex]
        foreach ($row in $controlsByIndex.Values) { & $disposeTile $row }
        $controlsByIndex.Clear()
        $state.Names = @(& $expandNames $state.Order $splits)
        $state.Checked = [bool[]]::new($state.Names.Count)
        $state.FocusedIndex = 0; $state.Anchor = -1; $state.Hover = -1
        $firstAffected = -1
        for ($i=0; $i -lt $state.Names.Count; $i++) {
            $name = $state.Names[$i]
            $part = & $splitParts $name
            $original = if ($part) { $part.Source } else { $name }
            $changed = $affected -and $affected.Contains($original)
            if (!$draft.ContainsKey($name)) { $draft[$name] = $affected[$original].Clone() }
            $state.Checked[$i] = $changed -or $included.ContainsKey($name)
            if ($name -eq $focused) { $state.FocusedIndex = $i }
            if ($changed -and $firstAffected -lt 0) { $firstAffected = $i }
        }
        if ($firstAffected -ge 0) { $state.FocusedIndex = $firstAffected }
        & $setTileLayout
        & $state.UpdateTiles
    }.GetNewClosure()
    $ensureFocusedTile = {
        $row = [int][Math]::Floor($state.FocusedIndex / $state.Columns)
        if ($row -lt $fileScroll.Value) { $fileScroll.Value = $row }
        elseif ($row -ge $fileScroll.Value + $fileScroll.LargeChange) {
            $fileScroll.Value = $row - $fileScroll.LargeChange + 1
        }
    }.GetNewClosure()
    $state.MoveTile = {
        param($index,$name,$direction)
        if (!(& $moveOrder $state $name $direction)) { return }
        $included = @{}
        for ($i=0; $i -lt $state.Names.Count; $i++) {
            if ($state.Checked[$i]) { $included[$state.Names[$i]] = $true }
        }
        $state.FocusedIndex = $index
        & $rebuildTiles $included $null
        & $ensureFocusedTile
        & $refresh
    }.GetNewClosure()
    $changeRow = (Get-Command Set-GifSelectionRow).ScriptBlock
    $tileIndex = {
        param([int]$x, [int]$y)
        $column = [int][Math]::Floor($x / $state.CellWidth)
        if ($x -lt 0 -or $y -lt 0 -or $column -ge $state.Columns) { return -1 }
        return (($fileScroll.Value + [int][Math]::Floor($y / $tileHeight)) * $state.Columns + $column)
    }.GetNewClosure()
    $files.Add_MouseClick({
        param($sender, $eventArgs)
        $index = & $tileIndex $eventArgs.X $eventArgs.Y
        if ($index -ge 0 -and $index -lt $state.Names.Count -and $eventArgs.Button -eq 'Left') {
            $state.FocusedIndex = $index
            [void]$files.Focus()
            $shift = ([Windows.Forms.Control]::ModifierKeys -band [Windows.Forms.Keys]::Shift) -ne 0
            & $changeRow $state $index $shift
            & $refresh
        }
    }.GetNewClosure())
    $files.Add_MouseMove({
        param($sender, $eventArgs)
        $index = & $tileIndex $eventArgs.X $eventArgs.Y
        if ($index -ne $state.Hover) {
            $state.Hover = $index
            $tileToolTip.SetToolTip($files, $(if ($index -ge 0 -and $index -lt $state.Names.Count) { $state.Names[$index] } else { '' }))
        }
    }.GetNewClosure())
    $files.Add_PreviewKeyDown({
        param($sender, $eventArgs)
        if ($eventArgs.KeyCode -in 'Left','Right','Up','Down','Home','End') { $eventArgs.IsInputKey = $true }
    })
    $files.Add_KeyDown({
        param($sender, $eventArgs)
        $index = $state.FocusedIndex
        switch ($eventArgs.KeyCode) {
            'Space' { & $changeRow $state $index $eventArgs.Shift }
            'Left' { $index-- }
            'Right' { $index++ }
            'Up' { $index -= $state.Columns }
            'Down' { $index += $state.Columns }
            'Home' { $index = 0 }
            'End' { $index = $state.Names.Count - 1 }
            default { return }
        }
        $eventArgs.SuppressKeyPress = $true
        $state.FocusedIndex = [Math]::Max(0, [Math]::Min($state.Names.Count - 1, $index))
        & $ensureFocusedTile
        & $refresh
    }.GetNewClosure())
    $selectAll.Add_Click({
        for ($i = 0; $i -lt $state.Checked.Count; $i++) { $state.Checked[$i] = $true }
        $state.Anchor = -1
        & $refresh
    }.GetNewClosure())
    $clearSelection.Add_Click({
        [Array]::Clear($state.Checked, 0, $state.Checked.Count)
        $state.Anchor = -1
        & $refresh
    }.GetNewClosure())
    & $refresh

    $clock = [Diagnostics.Stopwatch]::StartNew()
    $loadImage = (Get-Command Get-GifSelectionImage).ScriptBlock
    $frameAtTime = (Get-Command Get-GifSelectionFrame).ScriptBlock
    $splitImages.Add_Click({
        $chosen = [ordered]@{}
        $included = @{}
        for ($i=0; $i -lt $state.Names.Count; $i++) {
            if (!$state.Checked[$i]) { continue }
            $name = $state.Names[$i]
            $part = & $splitParts $name
            $original = if ($part) { $part.Source } else { $name }
            $included[$name] = $true
            if (!$chosen.Contains($original)) { $chosen[$original] = $draft[$name] }
        }
        if (!$chosen.Count) { return }
        try {
            $width = [int]::MaxValue; $height = [int]::MaxValue
            foreach ($name in $chosen.Keys) {
                $size = & $readDimensions (& $inputPath $folder $name) $false
                $width = [Math]::Min($width,$size.Width)
                $height = [Math]::Min($height,$size.Height)
            }
            $firstSource = @($chosen.Keys)[0]
            $recipe = & $chooseSplit $selector (& $inputPath $folder $firstSource) $width $height $splits[$firstSource]
            if (!$recipe) { return }
            foreach ($name in $chosen.Keys) {
                if ($recipe.Columns -eq 1 -and $recipe.Rows -eq 1) { $splits.Remove($name) } else { $splits[$name] = $recipe }
            }
            & $rebuildTiles $included $chosen
            & $refresh
        } catch { [void][Windows.Forms.MessageBox]::Show($selector,$_.Exception.Message,'Split selected images') }
    }.GetNewClosure())
    $files.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $first = $fileScroll.Value * $state.Columns
        $visibleRows = [int][Math]::Ceiling($sender.ClientSize.Height / $tileHeight)
        $last = [Math]::Min($state.Names.Count, $first + $visibleRows * $state.Columns)
        for ($index = $first; $index -lt $last; $index++) {
            $offset = $index - $first
            $left = 4 + ($offset % $state.Columns) * $state.CellWidth
            $top = 4 + [int][Math]::Floor($offset / $state.Columns) * $tileHeight
            $width = [Math]::Max(20, $state.CellWidth - 8)
            $rect = [Drawing.Rectangle]::new($left, $top, $width, ($tileHeight - 8))
            $brush = if ($state.Checked[$index]) { [Drawing.SystemBrushes]::Window } else { [Drawing.SystemBrushes]::ControlLight }
            $graphics.FillRectangle($brush, $rect)
            $border = if ($index -eq $state.FocusedIndex) { [Drawing.SystemPens]::Highlight } else { [Drawing.SystemPens]::ControlDark }
            $graphics.DrawRectangle($border, $rect)
            $flag = if ($state.Checked[$index]) { [Windows.Forms.ButtonState]::Checked } else { [Windows.Forms.ButtonState]::Normal }
            [Windows.Forms.ControlPaint]::DrawCheckBox($graphics, [Drawing.Rectangle]::new(($left + 6), ($top + 6), 15, 15), $flag)
            $name = $state.Names[$index]
            if (-not $state.Cache.ContainsKey($name)) {
                try { $state.Cache[$name] = & $loadImage (& $inputPath $folder $name) }
                catch { $state.Cache[$name] = $null }
            }
            $item = $state.Cache[$name]
            if ($item) {
                try {
                    $frame = & $frameAtTime $item $clock.ElapsedMilliseconds
                    if ($item.Frame -ne $frame) {
                        [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                        $item.Frame = $frame
                    }
                    $crop = & $inputCrop $state.Names[$index] $item.Width $item.Height
                    $ratio = [Math]::Min(($width - 50) / $crop.Width, 60.0 / $crop.Height)
                    $w = $crop.Width * $ratio
                    $h = $crop.Height * $ratio
                    $imageRect = [Drawing.RectangleF]::new(($left + ($width - $w)/2),($top + 18 + (60 - $h)/2),$w,$h)
                    $bg = $draft[$state.Names[$index]]
                    if ($bg.Enabled) {
                        $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $bg.Hex))
                        try { $graphics.FillRectangle($fill,$imageRect) } finally { $fill.Dispose() }
                    }
                    $graphics.DrawImage($item.Image,$imageRect,[Drawing.RectangleF]$crop,[Drawing.GraphicsUnit]::Pixel)
                } catch {
                    & $releaseImage $item
                    $state.Cache[$name] = $null
                }
            }
            if (-not $state.Cache[$name]) {
                $graphics.DrawString('Unavailable', $sender.Font, [Drawing.SystemBrushes]::GrayText, [single]($left + 8), [single]($top + 38))
            }
            $textBounds = [Drawing.Rectangle]::new(($left + 5), ($top + 79), ($width - 10), 20)
            $flags = [Windows.Forms.TextFormatFlags]'HorizontalCenter, EndEllipsis, SingleLine, NoPrefix'
            [Windows.Forms.TextRenderer]::DrawText($graphics, $state.Names[$index], $sender.Font, $textBounds, [Drawing.SystemColors]::WindowText, $flags)
        }
    }.GetNewClosure())
    $animation = New-Object Windows.Forms.Timer
    $animation.Interval = 50
    $animation.Add_Tick({
        $first = $fileScroll.Value * $state.Columns
        $last = [Math]::Min($state.Names.Count, $first + [int][Math]::Ceiling($files.ClientSize.Height / $tileHeight) * $state.Columns)
        $visible = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        for ($i=$first; $i -lt $last; $i++) { [void]$visible.Add($state.Names[$i]) }
        $repaint = $false
        foreach ($name in @($state.Cache.Keys)) {
            $item = $state.Cache[$name]
            if (!$visible.Contains($name)) {
                & $releaseImage $item
                $state.Cache.Remove($name)
            } elseif ($item -and $item.Frames -gt 1 -and $item.Frame -ne (& $frameAtTime $item $clock.ElapsedMilliseconds)) {
                $repaint = $true
            }
        }
        if ($repaint) { $files.Invalidate() }
    }.GetNewClosure())
    $selector.Add_Shown({ & $setTileLayout; & $state.UpdateTiles; [void]$files.Focus() }.GetNewClosure())
    $animation.Start()
    try {
        if ($selector.ShowDialog($owner) -ne 'OK') { return $false }
        foreach ($name in $state.Names) { $gifBackgrounds[(Get-GridInputKey $folder $name)] = $draft[$name] }
        $selection.Folder = $folder.TrimEnd('\')
        $selection.Splits = $splits
        $selection.Order = $state.Order
        $selection.Excluded.Clear()
        for ($i = 0; $i -lt $state.Names.Count; $i++) {
            if (-not $state.Checked[$i]) { [void]$selection.Excluded.Add($state.Names[$i]) }
        }
        return $true
    } finally {
        $animation.Dispose()
        $tileToolTip.Dispose()
        foreach ($item in $state.Cache.Values) { Close-GifSelectionImage $item }
        $selector.Dispose()
    }
}
function Get-PngSequence($source) {
    $name = [IO.Path]::GetFileNameWithoutExtension($source)
    if ($name -notmatch '^(.*?)([0-9]+)$') {
        throw 'Select the first numbered PNG in the sequence, such as animation_0001.png.'
    }
    $prefix = $Matches[1]
    $digits = $Matches[2]
    $start = 0
    if (-not [int]::TryParse($digits, [ref]$start)) { throw 'The number in the first PNG filename is too large.' }
    $directory = [IO.Path]::GetDirectoryName($source)
    $extension = [IO.Path]::GetExtension($source)
    $padded = $digits.Length -gt 1 -and $digits.StartsWith('0')
    $format = if ($padded) { '%0' + $digits.Length + 'd' } else { '%d' }
    $numericFormat = if ($padded) { 'D' + $digits.Length } else { 'D' }
    $namePattern = '^' + [regex]::Escape($prefix) + '([0-9]+)$'
    $numbers = @(foreach ($file in (Get-ChildItem -LiteralPath $directory -File -Filter '*.png')) {
        if ($file.Extension -ne $extension -or $file.BaseName -notmatch $namePattern) { continue }
        $number = 0
        if ([int]::TryParse($Matches[1], [ref]$number) -and $number -ge $start -and
            $number.ToString($numericFormat) -eq $Matches[1]) { $number }
    })
    $expected = [long]$start
    foreach ($number in ($numbers | Sort-Object -Unique)) {
        if ($number -ne $expected) {
            $missing = $prefix + $expected.ToString($numericFormat) + $extension
            throw "The PNG sequence is missing $missing. Fill the gap or move the later images to another folder."
        }
        $expected++
    }

    $escapedPrefix = ($directory.TrimEnd('\') + '\' + $prefix).Replace('%','%%')
    return @{ Start = $start; Pattern = $escapedPrefix + $format + $extension }
}

function Get-GridOuterExtra($settings, [int]$padding) {
    if ($settings.MatchOuterPadding.Checked) { return $padding }
    return 0
}

function Get-NativeFrame($item,$tick,$clock) {
    $timing = $item.Timing
    if ($timing.Still) { return 0 }
    if ($timing.Nominal -and $clock.Numerator % ($clock.Denominator*$timing.Nominal) -eq 0) {
        return [int]([Math]::Floor([decimal]$tick*$clock.Denominator*$timing.Nominal/$clock.Numerator) % $item.Frames)
    }
    $position = [Math]::Floor([decimal]$tick*100*$clock.Denominator/$clock.Numerator) % $timing.Period
    $end = 0
    for ($i = 0; $i -lt $timing.Frames; $i++) {
        $end += $timing.Delays[$i]
        if ($position -lt $end) { return $i }
    }
    return 0
}

function Format-GifRate($timing) {
    $frames = [long]$timing.Frames * 100
    $divisor = Get-GreatestCommonDivisor $frames $timing.Period
    $numerator = [long]($frames / $divisor)
    $denominator = [long]($timing.Period / $divisor)
    if ($denominator -eq 1) { return [string]$numerator }
    return "$numerator/$denominator"
}

function New-DetectedRateButton([string]$rate) {
    $button = New-Object Windows.Forms.Button
    $button.Tag = $rate
    $button.AccessibleName = "$rate FPS"
    $button.Height = [Math]::Max(36,2*$button.Font.Height + 4)
    $parts = $rate.Split('/')
    if ($parts.Length -eq 1) {
        $button.Text = $rate
        $button.Width = [Math]::Max(45,[Windows.Forms.TextRenderer]::MeasureText($rate,$button.Font).Width + 16)
    } else {
        $width = ($parts | ForEach-Object { [Windows.Forms.TextRenderer]::MeasureText($_,$button.Font).Width } |
            Measure-Object -Maximum).Maximum
        $button.Width = [Math]::Max(45,$width + 16)
        $button.Add_Paint({
            param($sender,$eventArgs)
            $parts = $sender.Tag.Split('/')
            $font = $sender.Font
            $ink = if ($sender.Enabled) { [Drawing.SystemColors]::ControlText } else { [Drawing.SystemColors]::GrayText }
            $center = [int]($sender.ClientSize.Height / 2)
            $bounds = $sender.ClientSize
            $flags = [Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPadding, SingleLine'
            $top = [Drawing.Rectangle]::new(0,0,$bounds.Width,$center)
            $bottom = [Drawing.Rectangle]::new(0,($center + 1),$bounds.Width,($bounds.Height - $center - 1))
            [Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics,$parts[0],$font,$top,$ink,$flags)
            [Windows.Forms.TextRenderer]::DrawText($eventArgs.Graphics,$parts[1],$font,$bottom,$ink,$flags)
            $width = ($parts | ForEach-Object { [Windows.Forms.TextRenderer]::MeasureText($_,$font).Width } |
                Measure-Object -Maximum).Maximum
            $left = [int](($bounds.Width - $width) / 2)
            $eventArgs.Graphics.DrawLine([Drawing.SystemPens]::ControlText,$left,$center,($left + $width),$center)
        })
    }
    return $button
}

function Get-NativeClock($timings) {
    $timings = @($timings | Where-Object { !$_.Still })
    if (!$timings.Count) { return @{ Numerator=$startupSettings.fps; Denominator=1 } }
    $numerator = 1
    $denominator = 0
    foreach ($t in $timings) {
        $numerator = Get-GridCycle @($numerator,$t.Clock.Numerator)
        $denominator = Get-GreatestCommonDivisor $denominator $t.Clock.Denominator
        # The GIF time base is sufficient if a nominal clock would exceed 100 FPS.
        if ($numerator -gt 100*$denominator) { return @{ Numerator=100; Denominator=1 } }
    }
    return @{ Numerator=$numerator; Denominator=$denominator }
}

function Set-NativePreviewRates($rates,$batch) {
    if ($detect.Checked -and $batch.Clock) {
        Set-GridNativeRates $rates $batch.Clock $grid.Settings.Interpolate.Checked
    }
}

function Set-GridNativeRates($rates,$clock,[bool]$interpolate) {
    $rates.Numerator = $clock.Numerator
    $rates.Denominator = $clock.Denominator
    $rates.Source = $clock.Numerator / $clock.Denominator
    if (!$interpolate) { $rates.Target = $rates.Source }
}

function Get-TimingTicks($timing,$clock) {
    [long]([decimal]$timing.Period*$clock.Numerator/(100*$clock.Denominator))
}

function Get-TimingCycle($timings,$clock) {
    Get-GridCycle @(foreach ($t in $timings) { if (!$t.Still) { Get-TimingTicks $t $clock } })
}

function Get-GridFrameRates($settings, [string]$extension) {
    $maximum = if ($extension -eq '.gif') { 100 } else { [int]::MaxValue }
    $numerator = 0; $denominator = 1
    if ($settings.Detect.Checked -and $settings.NativeClock) {
        $numerator = $settings.NativeClock.Numerator
        $denominator = $settings.NativeClock.Denominator
        $sourceRate = $numerator / $denominator
    }
    else {
        $parts = $settings.Fps.Text.Trim().Split('/')
        if ($parts.Count -gt 2 -or ![int]::TryParse($parts[0],[ref]$numerator) -or
            ($parts.Count -eq 2 -and ![int]::TryParse($parts[1],[ref]$denominator)) -or
            $numerator -le 0 -or $denominator -le 0 -or $numerator -gt [long]$maximum * $denominator) {
            throw "Source FPS must be positive and at most $maximum. Enter a whole number or a fraction such as 10/3."
        }
        $sourceRate = $numerator / $denominator
    }
    $targetRate = $sourceRate
    if ($settings.Interpolate.Checked) {
        $targetRate = Get-Integer $settings.InterpolationFps 'Target FPS' 1 $maximum
        if (!$settings.Detect.Checked -and $targetRate -le $sourceRate) { throw 'Target FPS must be higher than Source FPS for interpolation.' }
    }
    $rates = @{ Source = $sourceRate; Target = $targetRate }
    if ($numerator -and $denominator -ne 1) {
        $gcd = Get-GreatestCommonDivisor $numerator $denominator
        $rates.Numerator = [long]($numerator / $gcd)
        $rates.Denominator = [long]($denominator / $gcd)
    }
    return $rates
}

function Get-GridFramePlan($rates, [long]$cycle) {
    if ($rates.Source -eq $rates.Target) { return @{ SourceFrames = $cycle; OutputFrames = $cycle } }

    # Repeat complete source loops until their duration is an integer number of output frames.
    $numerator = $rates.Source; $denominator = 1
    if ($rates.Numerator) { $numerator = $rates.Numerator; $denominator = $rates.Denominator }
    $divisor = $numerator / (Get-GreatestCommonDivisor $numerator ($rates.Target * $denominator))
    $loops = $divisor / (Get-GreatestCommonDivisor $divisor $cycle)
    $sourceFrames = [decimal]$cycle * [decimal]$loops
    $outputFrames = $sourceFrames * $rates.Target * $denominator / $numerator
    if ($outputFrames -gt [int]::MaxValue) { throw 'The interpolated shared loop exceeds the maximum supported frame count.' }
    return @{ SourceFrames = [long]$sourceFrames; OutputFrames = [long]$outputFrames }
}

function Get-GridVideoLoops($settings,[string]$extension) {
    if ($extension -eq '.gif' -or !$settings.RepeatVideo.Checked) { return 1 }
    return [int]$settings.LoopCount.Value
}

function Get-GridVideoFrames($plan,[long]$loops,[long]$copies) {
    $content = [long]$plan.OutputFrames * $loops
    if ($content -gt [int]::MaxValue - $copies) { throw 'The loop count and final frame copies exceed the supported frame count.' }
    return $content
}

function Format-GridDuration([double]$seconds) {
    $rounded = [Math]::Round($seconds,2)
    if ($rounded -lt 60) { return '{0:0.##} s' -f $rounded }
    $minutes = [Math]::Floor($rounded/60)
    return '{0} min {1:0.##} s' -f $minutes,($rounded-$minutes*60)
}

function Get-GridSourceFrame($rates, $plan, [long]$outputIndex,[long]$loops = 1) {
    $index = [Math]::Min($outputIndex, [long]$plan.OutputFrames*$loops - 1) % $plan.OutputFrames
    if ($rates.Source -eq $rates.Target) { return [long]$index }
    if ($rates.Numerator) { return [long][Math]::Floor([decimal]$index*$rates.Numerator/($rates.Denominator*$rates.Target)) }
    return [long][Math]::Floor([decimal]$index*$rates.Source/$rates.Target)
}

function Add-VideoCodec($panel) {
    $caption = New-Object Windows.Forms.Label
    $caption.Text = 'Video codec'
    $row = New-OptionCell $panel.Options $caption
    $panel.Settings.VideoCodec = Add-Choice $row 'Video codec' ([ordered]@{'Default'='';'AV1'='libaom-av1'}) $startupSettings.video_codec
}

function Get-Av1Options([string]$method,[int]$crf,[int]$bitrate,[bool]$webm,[bool]$odd) {
    @('-c:v','libaom-av1','-cpu-used','5','-pix_fmt',$(if($method -eq 'Lossless'){'gbrp'}elseif($odd){'yuv444p'}else{'yuv420p'}))
    switch ($method) {
        'Target bitrate' { @('-b:v',"$($bitrate)k") }
        'Lossless' { @('-crf','0','-b:v','0','-aom-params','lossless=1') }
        default { @('-crf',"$crf",'-b:v','0') }
    }
    if (!$webm) { @('-movflags','+faststart') }
}

function Get-GridVideoEncoding($settings,[bool]$webm,[bool]$transparent,[long]$width,[long]$height) {
    $method = $settings.VideoCompression.Text
    if ($settings.VideoCodec.Text -eq 'AV1' -and !$transparent) {
        $crf = if ($method -eq 'Constant quality') { Get-Integer $settings.VideoCrf 'CRF' 1 51 } else { 28 }
        $bitrate = if ($method -eq 'Target bitrate') { Get-Integer $settings.VideoBitrate 'Target bitrate' 1 2147483 } else { 1000 }
        Get-Av1Options $method $crf $bitrate $webm ($width % 2 -or $height % 2)
        return
    }
    if ($webm) {
        $pixelFormat = if ($transparent) { 'yuva420p' } else { 'yuv420p' }
        @('-c:v','libvpx-vp9','-pix_fmt',$pixelFormat,'-cpu-used','2')
        switch ($method) {
            'Constant quality' { @('-crf',(Get-Integer $settings.VideoCrf 'CRF' 1 51),'-b:v','0') }
            'Target bitrate' { @('-b:v',((Get-Integer $settings.VideoBitrate 'Target bitrate (kb/s)' 1 2147483).ToString() + 'k')) }
            default { @('-lossless','1') }
        }
        return
    }

    if ($method -in 'Constant quality','Target bitrate') {
        $pixelFormat = if ($width % 2 -or $height % 2) { 'yuv444p' } else { 'yuv420p' }
        @('-c:v','libx264','-pix_fmt',$pixelFormat)
        if ($method -eq 'Constant quality') { @('-crf',(Get-Integer $settings.VideoCrf 'CRF' 1 51)) }
        else { @('-b:v',((Get-Integer $settings.VideoBitrate 'Target bitrate (kb/s)' 1 2147483).ToString() + 'k')) }
    } else { @('-c:v','libx264rgb','-crf','0') }
    @('-preset','slow','-movflags','+faststart')
}

function Get-Arguments($panel, [string]$source, [string]$target, [string]$filterOutput = $target, [string[]]$gridNames, $batchOptions, $sharedMatch, [bool]$forPreview = $false, $previewEncoding = $null, [long[]]$gridSlots) {
    $settings = $panel.Settings
    $clone = 0
    if ($panel.Check -and $panel.Check.Checked) {
        $clone = Get-Integer $settings.Clone 'Frame copies' 0 2147483647
    }
    $tail = "tpad=stop=${clone}:stop_mode=clone"
    switch ($panel.Mode) {
        'gif' {
            $background = Get-BackgroundFilter (Get-Color $settings.Color)
            $filter = "[0:v]$background,$tail,format=rgb24[v]"
            @('-i', $source, '-filter_complex', $filter, '-map', '[v]', '-fps_mode', 'passthrough')
            if ($settings.VideoCodec.Text -eq 'AV1') { Get-Av1Options 'Lossless' 0 0 $false $true }
            else { @('-c:v','libx264rgb','-crf','0','-preset','slow','-movflags','+faststart') }
            $target
        }
        'frames' {
            @('-i', $source, '-fps_mode', 'passthrough', '-c:v', 'png',
                '-compression_level', '9', '-pix_fmt', 'rgba', '-start_number', '1',
                ($target.Substring(0, $target.Length - 4).Replace('%','%%') + '_%04d.png'))
        }
        'telegram' {
            $color = Get-Color $settings.Color
            $size = Get-Integer $settings.Size 'Output size (px)' 2 32766
            if ($size % 2) { throw 'Output size must be an even number for MP4.' }
            $fps = Get-Integer $settings.Fps 'Frames per second' 1 2147483647
            $padding = Get-Integer $settings.Padding 'Padding percentage' 0 1000
            # Keep rectangular inputs centered without stretching them to a square.
            $side = "max(iw,ih)+2*floor(min(iw,ih)*$padding/100+0.5)"
            $sequence = Get-PngSequence $source
            $filter = "color=c=${color}:s=${size}x${size}:r=$fps[bg];[0:v]format=rgba,pad='$side':'$side':(ow-iw)/2:(oh-ih)/2:color=$color,scale=${size}:${size}:flags=neighbor[fg];[bg][fg]overlay=shortest=1:format=auto,$tail,format=yuv420p[v]"
            @('-framerate', "$fps", '-start_number', "$($sequence.Start)", '-start_number_range', '1', '-i', $sequence.Pattern,
                '-filter_complex', $filter, '-map', '[v]')
            if ($settings.VideoCodec.Text -eq 'AV1') { Get-Av1Options 'Constant quality' 12 0 $false $false }
            else { @('-c:v','libx264','-crf','12','-preset','slow','-movflags','+faststart') }
            $target
        }
        'grid' {
            [void](Get-Color $settings.Color)
            $color = if ($batchOptions.Background) { Get-Color @{Text=$batchOptions.Background; Tag='AllowAlpha'} } else { Get-Color $settings.Color }
            $size = Get-Integer $settings.Size 'Image size (px)' 1 32767
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 16383
            $exportGif = $panel.Extension -eq '.gif'
            $exportWebm = $panel.Extension -eq '.webm'
            $alpha = if ($color.Length -eq 10) { [Convert]::ToInt32($color.Substring(8),16) } else { 255 }
            if ($alpha -lt 255 -and !$exportGif -and !$exportWebm) {
                throw 'MP4 does not support a transparent background. Select GIF or WEBM, or use an opaque color (FF alpha).'
            }
            # GIF has a single transparent index and no intermediate alpha levels.
            if ($exportGif) { $alpha = if ($alpha -lt 128) { 0 } else { 255 } }
            $transparent = $alpha -lt 255
            $color = $color.Substring(0,8)
            if ($transparent) { $color += $alpha.ToString('X2') }
            $outputFormat = if ($transparent) { 'rgba' } else { 'rgb24' }
            $rates = Get-GridFrameRates $settings $panel.Extension
            $fps = $rates.Source
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $tile = $size + 2 * $pad
            $outerExtra = Get-GridOuterExtra $settings $pad
            $width = [long]$columns * $tile + 2 * $outerExtra
            $height = [long]$rows * $tile + 2 * $outerExtra
            if ($width -gt 32767 -or $height -gt 32767) { throw 'Output width and height must each be 32,767 px or less.' }
            $layout = Get-GridTileLayout $settings $columns $rows
            if (!$gridNames) {
                $firstBatch = Get-GridBatches $panel $source $filterOutput | Select-Object -First 1
                if ($firstBatch) { $gridNames = $firstBatch.Names; $gridSlots = $firstBatch.Slots }
            }
            $names = @($gridNames | Where-Object { $_ })
            if (-not $names.Count) { throw 'No images are selected. Add GIF, PNG or JPEG files or change the selection.' }
            $slots = if ($gridSlots) { ,$gridSlots } else { ,@(Get-GridTileIndices $layout $names.Count) }
            if ($slots.Count -ne $names.Count) { throw 'The selected images do not fit the active tiles.' }
            $timings = @(foreach ($name in $names) {
                try { (Get-GridPaletteInfo ([IO.FileInfo](Get-GridInputPath $source $name))).Timing }
                catch { throw "Could not read image frames from $name." }
            })
            $frameCounts = @($timings | ForEach-Object { $_.Frames })
            if ($settings.Detect.Checked) {
                $clock = Get-NativeClock $timings
                Set-GridNativeRates $rates $clock $settings.Interpolate.Checked
                $cycle = Get-TimingCycle $timings $clock
            } else { $cycle = Get-GridCycle $frameCounts }
            $plan = Get-GridFramePlan $rates $cycle
            $loops = Get-GridVideoLoops $settings $panel.Extension
            $contentFrames = Get-GridVideoFrames $plan $loops $clone
            $targetRateText = if ($rates.Numerator -and $rates.Denominator -gt 1 -and !$settings.Interpolate.Checked) { "$($rates.Numerator)/$($rates.Denominator)" } else { [string]$rates.Target }
            $labels = for ($i = 0; $i -lt $names.Count; $i++) {
                "[tile$i]"
            }
            $filters = for ($i = 0; $i -lt $names.Count; $i++) {
                $bg = Get-GifBackground $source $names[$i]
                $tileColor = if ($bg.Enabled) { '0x' + $bg.Hex } else { $color }
                $x = @('0','(ow-iw)/2','ow-iw')[$settings.Horizontal.Tag]
                $y = @('0','(oh-ih)/2','oh-ih')[$settings.Vertical.Tag]
                $tileAlpha = if ($bg.Enabled) { 255 } else { $alpha }
                $flatten = (Get-BackgroundFilter $tileColor $tileAlpha).Replace('[fg]',"[fg$i]").Replace('[bg]',"[bg$i]").Replace('[base]',"[base$i]")
                $innerColor = if ($tileAlpha -in 0,255) { $tileColor } else { 'black@0' }
                $scaler = 'neighbor'
                $crop = ''
                $applyAntialias = $settings.Antialias.Text -ne 'Off' -and ($timings[$i].Still -or $settings.AntialiasGifs.Checked)
                if ((Get-GridInputParts $names[$i]) -or $applyAntialias -or ($timings[$i].Still -and $settings.FillStillTiles.Checked)) {
                    $inputInfo = Get-GridPaletteInfo ([IO.FileInfo](Get-GridInputPath $source $names[$i]))
                    $rect = Get-GridImageSourceRectangle $settings $inputInfo.Width $inputInfo.Height ([bool]$timings[$i].Still) $names[$i]
                    if ($rect.Width -ne $inputInfo.Width -or $rect.Height -ne $inputInfo.Height) {
                        $crop = "crop=$($rect.Width):$($rect.Height):$($rect.X):$($rect.Y):exact=1,"
                    }
                    if ($applyAntialias -and [Math]::Max($rect.Width,$rect.Height) -gt $size) {
                        $scaler = $gridScaleModes[$settings.Antialias.Text]
                    }
                }
                $tileFilter = "format=rgba,${crop}scale=${size}:${size}:flags=${scaler}:force_original_aspect_ratio=decrease,pad=${size}:${size}:${x}:${y}:color=$innerColor"
                if ($tileAlpha -gt 0) { $tileFilter += ",$flatten" }
                $tileFilter += ',setsar=1'
                $method = $motionModes[$settings.InterpolationMethod.Text]
                if ($settings.Interpolate.Checked -and $method -ne 'fps' -and !$timings[$i].Still) {
                    $side = [Math]::Max(32,$size)
                    $motion = "format=yuv444p,pad=${side}:${side}:0:0,minterpolate=fps=$($rates.Target):${method}:scd=none,crop=${size}:${size}:0:0"
                    if ($transparent) {
                        $tileFilter += ",format=rgba,split[rgb$i][alpha$i];[alpha$i]alphaextract,fps=fps=${targetRateText}:round=up[mask$i];[rgb$i]$motion[motion$i];[motion$i][mask$i]alphamerge"
                    } else { $tileFilter += ",$motion" }
                } else { $tileFilter += ",fps=fps=${targetRateText}:round=up" }
                if ($transparent) { $tileFilter += ',format=gbrap' }
                "[${i}:v]$tileFilter,pad=${tile}:${tile}:${pad}:${pad}:color=$color,trim=end_frame=$contentFrames[tile$i]"
            }
            $stack = ''
            $inputLabel = '[tile0]'
            $padX = $outerExtra
            $padY = $outerExtra
            if ($names.Count -eq 1) {
                $padX += ($slots[0] % $columns) * $tile
                $padY += [Math]::Floor($slots[0] / $columns) * $tile
            }
            if ($names.Count -gt 1) {
                $positions = for ($i = 0; $i -lt $names.Count; $i++) {
                    "$(($slots[$i] % $columns) * $tile)_$([Math]::Floor($slots[$i] / $columns) * $tile)"
                }
                $stack = ($labels -join '') + "xstack=inputs=$($names.Count):layout=$($positions -join '|'):shortest=1:fill=$color[stack];"
                $inputLabel = '[stack]'
            }
            $filter = ($filters -join ';') + ";${stack}${inputLabel}pad=${width}:${height}:${padX}:${padY}:color=$color,$tail,format=$outputFormat"
            if ($forPreview) {
                $totalFrames = $contentFrames + $clone
                $frameBudget = [long][Math]::Max(1,[Math]::Min(60,[Math]::Floor(24000000 / ($width * $height))))
                $sampleFrames = [Math]::Min($totalFrames,$frameBudget)
                if ($sampleFrames -lt $totalFrames) { $filter += ",trim=end_frame=$sampleFrames" }
                if ($null -ne $previewEncoding) {
                    $previewEncoding.TotalFrames = $totalFrames
                    $previewEncoding.SampleFrames = $sampleFrames
                    $previewEncoding.Decoder = if ($exportWebm -and ($transparent -or $settings.VideoCodec.Text -ne 'AV1')) { 'libvpx-vp9' }
                    $previewEncoding.Width = $width
                    $previewEncoding.Height = $height
                }
            }
            if ($exportGif) {
                if (!$batchOptions) {
                    $batchOptions = @{}
                    foreach ($key in 'GifPalette','GifColorLimit','GifDither') {
                        $box = $settings[$key]
                        $batchOptions[$key] = if ($key -ne 'GifDither' -and $box.SelectedIndex -eq 0) { 'Auto' } else { $box.Text }
                    }
                }
                $match = if ($sharedMatch) { $sharedMatch } else { Get-BatchPaletteMatch $source $names $color.Substring(2) }
                $palette = $batchOptions.GifPalette
                $maxColors = Get-GifPaletteLimit $batchOptions $match $transparent
                if ($palette -eq 'Auto') { $palette = $match.Mode }
                $dither = if ($match.Count -gt 0 -and $match.Count -lt [int]$maxColors) { '0' } else { $gifDithers[$batchOptions.GifDither] }
                if ($dither -ne '0') { $palette = 'Whole animation' }
                $stats = $gifPalettes[$palette]
                $perFrame = [int]($stats -eq 'single')
                $reserveAlpha = [int]$transparent
                if ($batchOptions.ColorRange) {
                    $customPalette = Get-CustomGifPaletteFilter $batchOptions.ColorRange $maxColors $transparent
                    $dither = $gifDithers[$batchOptions.GifDither]
                    $filter += "[frames];$customPalette;[frames][palette]paletteuse=dither=$dither[v]"
                } else {
                    $filter += ",split[frames][colors];[colors]palettegen=stats_mode=${stats}:max_colors=${maxColors}:reserve_transparent=${reserveAlpha}[palette];[frames][palette]paletteuse=new=${perFrame}:dither=$dither[v]"
                }
            } else {
                $filter += '[v]'
            }
            for ($i = 0; $i -lt $names.Count; $i++) {
                $filename = Get-GridInputPath $source $names[$i]
                if ($timings[$i].Still) {
                    @('-f','image2','-pattern_type','none','-loop','1','-framerate',$targetRateText,'-i',$filename)
                    continue
                }
                @('-ignore_loop','1','-min_delay','0','-default_delay','10','-stream_loop','-1')
                if (!$settings.Detect.Checked) {
                    $inputRate = if ($rates.Numerator) { "$($rates.Numerator)/$($rates.Denominator)" } else { [string]$fps }
                    @('-r',$inputRate)
                } elseif ($timings[$i].Nominal -and $clock.Numerator % ($clock.Denominator*$timings[$i].Nominal) -eq 0) { @('-r',"$($timings[$i].Nominal)") }
                @('-i',$filename)
            }
            @('-filter_complex', $filter, '-map', '[v]')
            if ($exportGif) {
                @('-c:v', 'gif', '-loop', '0', $target)
            } else {
                Get-GridVideoEncoding $settings $exportWebm $transparent $width $height
                $target
            }
        }
    }
}

# ProcessStartInfo on Windows PowerShell takes a single command-line string.
function Quote-Argument([string]$value) {
    '"' + (($value -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
}

function Set-Drop($control, $callback) {
    $control.AllowDrop = $true
    $control.Add_DragEnter({
        param($sender, $eventArgs)
        if ($eventArgs.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) {
            $eventArgs.Effect = [Windows.Forms.DragDropEffects]::Copy
        }
    })
    $control.Add_DragDrop({
        param($sender, $eventArgs)
        $items = @($eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop))
        if ($items.Count -eq 1) { & $callback $items[0] }
    }.GetNewClosure())
}

function Set-DefaultTarget($panel, $baseName) {
    $panel.SettingTarget = $true
    try { $panel.Target.Text = Join-Path $panel.DefaultTargetDirectory ($baseName + $panel.Extension) }
    finally { $panel.SettingTarget = $false }
}

function New-Panel($title, $mode, $sourceLabel, $extension) {
    $defaultSource = Get-FullPath $startupSettings.input
    $outputPath = Get-FullPath $startupSettings.output
    $outputBase = $outputPath -replace '\.(png|mp4|gif|webm)$', ''
    $defaultTarget = $outputBase + $extension
    Assert-OutputFilename $defaultTarget
    $group = New-Object Windows.Forms.GroupBox
    $group.Text = $title
    $group.Dock = 'Fill'
    $group.Margin = '4,2,4,2'
    $table = New-Object Windows.Forms.TableLayoutPanel
    $table.Dock = 'Fill'
    $table.Padding = '8,4,8,4'
    $table.ColumnCount = if ($mode -eq 'grid') { 4 } else { 3 }
    $table.RowCount = if ($mode -eq 'grid') { 7 } else { 5 }
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 102)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 110)))
    if ($mode -eq 'grid') { [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',105)) }
    $hintHeight = if ($mode -eq 'telegram') { 23 } else { 0 }
    $layoutHeight = if ($mode -eq 'grid') { 40 } else { 0 }
    $optionsRow = if ($mode -eq 'grid') { 4 } else { 3 }
    $rowHeights = if ($mode -eq 'grid') { 31,$hintHeight,31,31,34,$layoutHeight } else { 31,$hintHeight,31,34,$layoutHeight }
    foreach ($height in $rowHeights) {
        [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $height)))
    }
    if ($mode -eq 'grid') { [void]$table.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',0)) }
    $group.Controls.Add($table)

    if ($mode -eq 'telegram') {
        $hint = New-Object Windows.Forms.Label
        $hint.Text = 'Keep the PNGs in the same folder and use the same numbering pattern.'
        $hint.Dock = 'Fill'
        $hint.TextAlign = 'MiddleLeft'
        $table.Controls.Add($hint, 1, 1)
        $table.SetColumnSpan($hint, 2)
    }
    $panelHeight = 138 + $hintHeight + $layoutHeight
    if ($mode -eq 'grid') { $panelHeight += 31 }
    $source = New-Object Windows.Forms.TextBox
    $target = New-Object Windows.Forms.TextBox
    $source.Text = $defaultSource
    $target.Text = $defaultTarget
    $panel = @{ Mode = $mode; Source = $source; Target = $target; Extension = $extension
        TargetEdited = $false; SettingTarget = $false; Settings = @{}; Group = $group
        Height = $panelHeight; DefaultTargetDirectory = [IO.Path]::GetDirectoryName($defaultTarget)
        AutoNameFromInput = $startupSettings.auto_name_from_input }
    $setDefault = ${function:Set-DefaultTarget}
    $selectPath = ${function:Select-Path}
    $startConversion = ${function:Start-Conversion}
    $source.Add_TextChanged({
        if ($panel.TargetEdited -or -not $panel.AutoNameFromInput) { return }
        try {
            $path = $panel.Source.Text.Trim().TrimEnd('\')
            if (-not $path) { return }
            $base = if ($panel.Mode -eq 'grid') { [IO.Path]::GetFileName($path) } else { [IO.Path]::GetFileNameWithoutExtension($path) }
            if ($base) { & $setDefault $panel $base }
        } catch { }
    }.GetNewClosure())
    $target.Add_TextChanged({
        if (-not $panel.SettingTarget) { $panel.TargetEdited = -not [string]::IsNullOrWhiteSpace($panel.Target.Text) }
    }.GetNewClosure())

    foreach ($row in 0,1) {
        $label = New-Object Windows.Forms.Label
        $label.Text = if ($row -eq 0) { $sourceLabel } else { 'Output' }
        $label.TextAlign = 'MiddleLeft'
        $label.Dock = 'Fill'
        $field = if ($row -eq 0) { $source } else { $target }
        $field.Dock = 'Fill'
        $button = New-Object Windows.Forms.Button
        $button.Text = if ($row -eq 0) { 'Browse...' } else { 'Save as...' }
        $button.Dock = 'Fill'
        $layoutRow = $row * 2
        $table.Controls.Add($label, 0, $layoutRow)
        $table.Controls.Add($field,1,$layoutRow)
        if ($mode -eq 'grid' -and $row -eq 0) {
            $reload = New-Object Windows.Forms.Button
            $reload.Text = 'Refresh'; $reload.Dock = 'Fill'
            $reload.Add_Click({
                $batchSession.Refresh = $true
                try { Refresh-GridImages } finally { $batchSession.Refresh = $false }
            })
            $table.Controls.Add($reload,3,0)
        }
        $table.Controls.Add($button, 2, $layoutRow)
        $button.Add_Click({
            & $selectPath $panel ($row -eq 1)
        }.GetNewClosure())
    }
    $options = New-Object Windows.Forms.FlowLayoutPanel
    $options.Dock = 'Fill'
    $options.WrapContents = $true
    $table.Controls.Add($options, 0, $optionsRow)
    $table.SetColumnSpan($options, $(if ($mode -eq 'grid') { 4 } else { 2 }))
    $panel.Options = $options
    $run = New-Object Windows.Forms.Button
    $run.Text = 'Run'
    $actions = New-Object Windows.Forms.TableLayoutPanel
    $actions.Dock = 'Top'
    $actions.Margin = '0,0,0,0'
    $actions.Height = if ($mode -eq 'grid') { 31 } else { 34 }
    $actions.ColumnCount = 2
    [void]$actions.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$actions.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',36))
    if ($mode -eq 'grid') { $actions.Margin = '0,0,3,0'; $table.Controls.Add($actions,3,2) }
    else { $table.Controls.Add($actions,2,3) }
    $run.Dock = 'Fill'
    $actions.Controls.Add($run,0,0)
    $overwrite = New-Object Windows.Forms.Button
    $overwrite.Text = [string][char]0x23E9
    $overwrite.Dock = 'Fill'
    $overwrite.AccessibleName = 'Run and overwrite existing output'
    $validationTip.SetToolTip($overwrite, 'Run and overwrite existing output without asking')
    $actions.Controls.Add($overwrite,1,0)
    $overwrite.Add_Click({ & $startConversion $panel $true }.GetNewClosure())
    $run.Add_Click({ & $startConversion $panel }.GetNewClosure())
    $drop = {
        param($path)
        if ($panel.Mode -eq 'grid' -and [IO.File]::Exists($path)) { $path = [IO.Path]::GetDirectoryName($path) }
        $panel.Source.Text = $path
    }.GetNewClosure()
    Set-Drop $source $drop
    Set-Drop $group $drop
    Set-Drop $run {
        param($path)
        & $drop $path
        & $startConversion $panel
    }.GetNewClosure()
    return $panel
}

function New-OptionGroup($parent) {
    $group = New-Object Windows.Forms.FlowLayoutPanel
    $group.AutoSize = $true
    $group.AutoSizeMode = 'GrowAndShrink'
    $group.WrapContents = $false
    $group.Margin = '0,0,0,0'
    $parent.Controls.Add($group)
    return $group
}

function New-OptionCell($parent, $caption) {
    $cell = New-OptionGroup $parent
    $cell.AutoSize = $false
    $caption.Margin = '0,0,5,0'
    $caption.AutoSize = $false
    $caption.TextAlign = 'MiddleLeft'
    $caption.Height = [Math]::Max(25, $parent.Font.Height + 6)
    $caption.Add_Paint({
        param($sender, $eventArgs)
        $start = $sender.GetPreferredSize([Drawing.Size]::Empty).Width + 4
        $baseline = [int][Math]::Floor(($sender.Height + $sender.Font.Height) / 2) - 2
        for ($x = $sender.ClientSize.Width - 2; $x -ge $start; $x -= 4) {
            $eventArgs.Graphics.FillRectangle([Drawing.SystemBrushes]::GrayText, $x, $baseline, 1, 1)
        }
    })
    $cell.Controls.Add($caption)
    return (New-OptionGroup $cell)
}

function New-ExportTopic($parent, $title, $cells) {
    $group = New-Object Windows.Forms.GroupBox
    $group.Text = $title
    $group.Margin = '0,0,5,2'
    $parent.Controls.Add($group)
    $captionWidth = ($cells | ForEach-Object { $_.Controls[0].GetPreferredSize([Drawing.Size]::Empty).Width } | Measure-Object -Maximum).Maximum
    $top = $group.Font.Height + 5
    $width = 0
    foreach ($cell in $cells) {
        $group.Controls.Add($cell)
        $caption = $cell.Controls[0]
        $caption.Width = $captionWidth + 18
        $inputRow = $cell.Controls[1]
        $cell.Location = [Drawing.Point]::new(6,$top)
        $cell.Size = [Drawing.Size]::new(($caption.Width + $caption.Margin.Horizontal + $inputRow.PreferredSize.Width + 2),([Math]::Max($caption.Height,$inputRow.PreferredSize.Height) + 1))
        $top += $cell.Height
        $width = [Math]::Max($width,$cell.Right + 6)
    }
    $group.Size = [Drawing.Size]::new($width,($top + 4))
}

function Add-Choice($row, $name, $choices, $initial) {
    $box = New-Object Windows.Forms.ComboBox
    $box.DropDownStyle = 'DropDownList'
    $box.AccessibleName = $name
    $box.Width = 144
    foreach ($item in $choices.Keys) {
        $index = $box.Items.Add($item)
        if ($item -eq $initial) { $box.SelectedIndex = $index }
    }
    $row.Controls.Add($box)
    return $box
}

function Set-DitherExamples($box) {
    # Nine FFmpeg paletteuse results for the same 96 x 24 two-color gradient, in menu order.
    $bytes = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAGAAAADYCAYAAAAUAeYgAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAqiSURBVHhe7ZFRDiy5CkNnY7P4Wdl78gcSsgxJ9b0VE6k+jjAm1SHtf/7999//3cp///13Pf/wo26CH3MjXwBmvgDMfAGY+QIw8wVg5gvAzBeAmS8AM18AZr4AzHwBmPkCMPMFYOYLwMwXgJkvADNfAGa+AMx8AZj5AjDzBWDmC8DMlQFgca63cmUAgB9yK1cGgMW53sqVAQAsH/VmrgwAi3O9lSsDAPyQW7kyACzO9VauDABg+ag3c2UAWJzrrVwZAOCH3MqVAWBxrrdyZQAAy0e9mSsDwOJcb+XKAAA/5FauDACLc72VKwMAWD7qzVwZABbneitXBgD4IbdyZQBYnOutXBkAwPJRb+bKALA411u5MgDAD7mVKwPA4lxv5coAAJaPejOjA8CCrHcq68nYA8ASXd3RuVa6qm5sAeBy9tQ8n8sez9lj3bF77g0sAeDiqucZ++psPIa9VWXtwBJABRZiHYuyt6q3YA8AS+TaaXVeVfV9VxXd7G9iCQAX51qR57Gw+j5X1p1X8eTsn2IJoAIL5cqa+3yev1WVz628E4wJAMt0XizMs8rL55/0p7EFgMtz7Wb5TCzO84yadeec2AJgsEyujJorL/o8yyjPiS0AXM6emsei/A17/LDqW/bc2ALIYBFVWasz8RD2uHao3zmFPQAswZ6axcLZ5znXTDXj/jS2AHB55eUZn+Mz8ZCs2etmbmwBZLAIe+zHwjzLtZrnGf8BbuwBYAnVZ1/prnaae56dxhYALl950f9Sg9x3s857E1sAGSxS9SutKp/jmepd2APAElWvdCzOnprt9k5sAeDyzlO68+JB7OWZ6ndnb2ELIINFqn5npipT+avZ29gDwBJVzzp61lz5O/aVdmELAJfveOwrnSvrTOU7sQXQgcU63VXW07EGgAVYP/VUVV5V3VgCwMXsMXwm+q6uvIrV/E0sAWSwhKrVXHmqsq7OuLEHoMBiuVa+qpXOHs+q/gSWAHDxSrP3JzWjPCeWAFZgsVwr3dVg5bM+jS0AXM46ezxT51StPJ5N4XgAuJQ9Nc/n2FN1V2cq/yTHA2CwBHs8y2fY62qls8ez09gDCLCMqtVceaoG3E/BFgAuV1qdeVIz1Sz3PKu8t7AFoMBCubJWZ7ra6SlYAsDFSq/O/FIVeVbpU1gCUGCZXCtdeZXmOg1bALicPTVTeqeyVmd47sAWQIAlcmW/0ju18hSr+VscDwCXslfNle5q5WXY5/40xwNgsMSu7rxcg8qvPAe2AHA5e2qm9JMaVL4bWwAZLJJr57OXa6Wzl1FnT2MNAAuwV/nhPanMau7AEgAuXnnRc1VergH7PO94cvZPsQRQgYVyrfSTypr7Sp9iVAAZLNfpXDs9HXsAWOIX3XnxuDxXs9BO7AFksFCnVd3Vql/5J7AFgMuVVt6ujn6lVe/CFoACC+3o6FlzZa16N9YAsIDS3IdWXuh8ptPKU/NTWANgsNCOjj5r7ld6CtYAsEDn7eroc+206l1YAwiwSOeFzpXn3Zn8YO4r7xS2AHB55+3qql/pjt1zfwNbABkssqu5hs5+p5Wn5qcYEUAGS1V96FxXXqcnYAsAlyvNfWjl8ZzPssdU/klsATBYZkdHz7o7wz3PnFgDwAKdt6ujX2nFav421gACLNJ5Sne10lyZyn+TEQEALLOjuWe/8hTd7BS2AHB55610PCD7arbSbmwBBFii81Y6HpJ9NeOH78xOYA8gwDKdzrWa/6LdWAPAAp3Hc55Frypr1T/x3sIaQIBFOi9058WDdrTqXdgCwOWd1+nouao564qdM29gCyCDRf5ER/+rdjIigAyW6vROZa36KdgCwOVKc6/0TmXNPc9c2AJgsEzVK62q8vJspz/N8QBwqdKrPnTn5RpUPrOav8XxABRYpNOdl2vl8Yy1E2sAWIA95Ue/U5WXZxnlK+9NLAHg4pUXffbZ62qQ++pM5Z3AEkAFFtrVT2rHzpk3sQaABXLd0ZW3o7lO4HgAuJQ9Jp8J3Xmqslas5ic4HgCDJZTu+q5WmitT+W9jCwCXs6f86J/UTneeA1sAGSyi+uwr3VXWqq+8k9gCwOW7feiurryq3529xfEAcCl71Sz3SquqvDzjnmenOR4AgyWqPvQvlWGfexe2AHB51fOMvdCqKk/NKlbzv40tgBVYLlfl7dSAe/bU/ATWALAA687bqZWn+gkcDwCXssfwmdwrHY/JOvfVGT7v4HgAGSygaqV3a+iM8nZmb2MNQIGldrWqwVPfhSUAXNz12csz9nYq64qdM29gCSDAAl3P/pNaaeU5sQawCxZlnSvrmxgVABZSdUcrL3Q+Mw17AFiCPfZD57ryVF9pJ/YAAizzi86101OxBYDL2VN+7kMrT83jkWrO2oUtgABLsMd+6FxZc8+zit1zb2EPIMAyf6rjUSudPTe2AHB51e/q6FWtPJ5V/SlsAazAcqy5hmY/V55Pwx4AlniquWdfae555sIWAC5feblXOh7R+UpnKv8UtgAqsNRTHf1Kq96NPQAs0XmhY2HW3KszK636U9gCwOUr3REP4O+ynx/K/RRsAayIBZXeOcNaeWp+GnsAWELp7gz3VeVzFav5m1gCwMXsZZ+r0vlMp9nj6sYSAINFOi+08nje+RMZEUAFFmSdK3vZ5/muPo0tAFzOOpZif6Xzd+q3lJ6CLYAVWK7S3HczRTWr/DexB4AldjV72WfdfcNzJ7YAcPnKy73SufKcZ0+9U9gC6MBileZezZRW/QRGBhBgwU7nyvoWRgSARVRVms/wvNO5TsEaABZgT834XPS5PiF/88v3fxNrABks0+lYWPnsqZ5/Zwq2AHC50p0XfsxyZd3xyzdvYQtAgYVyDV35XNnr5hWr+d/GFgAuV7ryoq9q6OxnlNf5p7AFoMBCqs++0vEYpbOneje2AHD5LzpX5akZa+55dhJbAB1YbFd3lbXq3dgCwOW/aK6hg9xXuvNOYwtAgYU6L3SuPFez/GDuV/7b2ALA5UrnnmvnsZ8fyX3lObAFUIGlVJ/97LHP59lj7cYWAC5Xuuu5hmY/P/BJz7MT2AJgsIzqV/5OZT0JWwC4fOVF/6QGud/RLmwBZLBI12fvSWU9EVsAuLzzQiuP553m32GP9WlsAWSwyE5fVfZ4zo+ehC0AXN55obmy91Qrr+pPYAsgg0XYU3702WcvV9YTsQWAyysvz9jLdeVxz5W1A1sAGSzSeTxXs1wrbyIjAliBRSsdPT/sFsYFgKV29Kpnnx8+hTEBYJlVn73c58r+ynMzJgAGy+UaerdXeiIjAsAiSquevfwY9na0mxEBKLBc1ru90pMZEwCWUTp7fEb14a30FMYEkMFiUUPzTM1znx/J/co/yYgAsAh71TwWf9pnnz0nIwIIsFCn2ct+1a98N6MCyGC5zlM6HlXpiYwIAItU+tf+iXYyIoAVWDTr6J/oqYwJAMtkzf2Ts9Gv9ATGBFCBJSsd/UpPZkQAWGRH7/b5gd1sAiMCYLBY1cfiql/pTOWfZkwAWKbzOl31+aHcT2FMAAGW2tEBe5XuPCcjAsAinRc6ls6+mik9lREBBFjoqRcPUb3SqncyKoAAi7FmT/XZ3/EmMCIALLLyYuGuzz7Pspd7NyMCCLDQUx298m/g/zF2+CBtYLHTAAAAAElFTkSuQmCC')
    Set-FilterExamples $box $bytes 96 24 100 176 220 1
    $validationTip.SetToolTip($box,'Same gradient reduced to two colors with each FFmpeg dithering method')
}

function Set-AntialiasExamples($box) {
    # Six FFmpeg downscaling results from the same 504 x 144 line pattern.
    $bytes = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAFQAAACQCAYAAACWEkxjAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAADd0SURBVHhe7X13VFzplSedWyIJqKKgiEXOOQmBACEJlEMrIJCEJAQKKCOEhMgIlCWUu9VR6hzd3ba72x3c7rbdbbsdxmHsGXvGntmZOT67s2HOztmz4Y/97fndrz549agCJBUzsz7DOfe8qvtepd+7+d7vwyckphD/Tt4jH5cnn0Idi7dNG+9PnVwArXr5F4rpBGI6eHdK//S/MCGZr3f3Wj7OT/SRI37jejTSnZz7w88Pjp7T700aBXQyyfI2bzKaCmCk/+oBXPPziYCYClhTuYY0BqibHz1dvInIHThTJf26yV4/FZA0ma9xd61bQN2p53TxPNFkQExGWlrNfE1mUNyBo8kT6BO9huRiQ4WhJcsAhLd57mgiIKZCfL01JmvC93IHggZuMgDNR3fvRXL18m7Uczp5mihZGoy7IXcAuuORzMDc6VEDaT5qchs2kSZSWW/xNHn68VMhT6/lTTLzSGaAPB3NgE121PQvHja5s6N3I51TcV6ezpvV3OhUzGQGztNR0zgbKkw36ultniZPkjQRGe3lROQJULM0mo8TAW0GUr9Gk1tAJ5Isb/E0efrRnuhOrp/sWjMono5GYO8Y0MmA8DZvsh9tpDu5drLrzaCRzCCZj0Zgzec0eQR0MpX1Bo80FZWfir10RxO9xhN4BG2ic/r15nOaxgHqToqmi6dpoh8+0bnJaDI7awTDDNBEwHrikcYBqmkiILzF0+QJNE/8qdBUXusOlHvhkdwC6k49p5NHMgIwWQo5GfG1k0mnJkqiO3AmklTj46kBavjRZsnyNs9I2lbeC5h3ejOMwBlBmghE47Xm0MotoO5+9HTxjHSvYN7L66cCnKfHxvdxC+joSTfq6W2eJiMQdwrMnUqlmcwS6e6xGcQ7BnQyILzFmwgMowkwX+OJfzdkBNAdaPqcO3DN5BlQN+o5nbx/bTKCqZ+bATQ/N78HaVJAPUmWN3l/SuQR0H+nu6N/B9TLJID6behBUO4SzGy9iuCUSvhuOz1tPPMXmG6KSa8cx5tOEkAD526E/5qjmLH/JoLj52BG23PTxjN/gYlo7qKN6D97E9/6/Mf46ld/7ULf/+lf4Oozr2P91jaEJ84Z91ryeJ5UVZ2OgSORwn/tWogcrw+FITkrFzW1qdi/I9bl3PMXrXJcszoJ2zbGu/D0sX1PDApmZwl1HYwa/dxRleePD1iyF4HV2+TxdPH0501EBImAvfHeZ2ja24OM4vGSTclbvHaHAPbz3/4djg9dHQU2MXchPv3BL4Snr//khUA5EkiC0LA+UUCJTc0bBfLtm8FyPH3cLjeBYGuw9DnjNaVzM4T4WH+OC6Cini0X4bfphKjndPCMoJiJIL309scCpDsQPRGBbO+9KJK7q+2EHFc27HW5huBR2gjUxb5w2BMK8P6zs+ScPhJsAkSwd26NEwl++kyonPMEqBF0kiugTvWcVbpebN508cyAkChVlEpKpPncVOnC4y/iP/33/y2gms+5A5CSSdAICIFZuzpJ1J8STHB5jRlIM6C8SdoskEYBpXoG1OwQAPicx+ni6c/URAmjipqlaqrE1z/32ntClGxKaEn1+nHXUTIJAqWVUqjVnlJLgAiutpFmAN2ZhQkBdaee08Uz/1DaulOXFfB3Snnlq0Sy9x87PcqjM+MNMl+bmZ8tgGm76U5qzUczsLwplGANKKWbN0R/hkscKupZuEpA0CHPdPCMn0m7SafizlNPRnRelMb5K8YXW+isNu0YH1UQSA2oPmrJNB5pO3mk6vNGEEAjkOajfn9XQI0eumaHUtlp4mnij74b6dThFG2v+RyJUkrnZuYvX5YiIRTtJaVLqz3Vlo6INlTz9DW0r2YA9ZESS8D1+7sASkmiRFGKKE2Uquni6c+kI6GkmX+4J6JEEyi+bjKppvSaeSQdQlGttdpTWimd2iFp7609PgHnYzOg2hRocgGUto4/mHZO1HP/zWnj6c9kmOTOgbgjXkeQphoJeAKUUkiAKF20f9quGu2nNgcaPO187ghQknhjqueSva4e2ss8/Xn0zFRP8/cwE02DJ+/tiTwBqqVSS6OWQoJEgAkSr9FHDSxNBa/j9dqpae+vyS2gEj/uvymxI2PI6eDpz2NA7i5u1ES1pnpTzT3ZS3dE00Dvb+Zr0iGUURqp5gSNqk5ba/T0Zkk1e39N4wB1p57TxePneXIeJAJIx0MHZD43GdEsTOTsdAil7aNWewKk7adZYgm6GdBJJZS5t6inwUNPF09/JkEzqz1DIUrYnTgsTZRqvnay9JVgUO151GqvwyZKp+YZTYAZ0EklVKsnK0OsEBlV1ts8/ZkEkwBor00TwOcM2s3fbypEyZyKVFOtKYUaWIKjwyajjTU6oDsGlMQfTfVkHZPqGZSxcFp4xs8kiF//+EtxUvT8k4VEnogZE9/HzPdEDKF0bEpwCCKDem1jydOOiI91KZCPaTZ4nfH93APqRj2ni6eJ6smM6Td/8x/Hqf9UiE6IN4P2+E5uhg6hCCyBI1E6GdQzuOdjAs7HBFE7J+Nj4/u5BdR/ZZuqYxrCnOni8TnrmgxxeNTqz9RxKsASSGPpznx+MqJtJJiUOhaUCRSljo6J9pTSSqmk6psBNRauNbkFlCop6rnttFJPeuhp4rEwwkKGOSRi3ElpI1A3X3hbQCOPROAYSulKPt/jXlodBJAqTQAJlE49CbROQTXQOlsy2lPje7kFlEQpogRRkoyS5W2epxaGJl2ZJ4h0NCSCy9dN5sWnSrSFdEwkmgASAaN0EkCGUHyu49C7A9RY2HDTyvAm798CUX2pzgyZ6JjMz/mYR/2cdpWPjYURkkdAdeDNI8McoWni/SmRABqcMAchcSUITiyTY0h86fTwHMXjvsCfGgmgAYt2Y1Z5PXzr+xA0e53YuWnhlU69sKHJEluEiKQyxGdVI2v2MmSXLkdyfg2iUufCOskNikguQ2rhIvHkkUn5sMYWIiYlT85FJ+chNK4A4QkFiEi8u3OhjgLY4gpgT8wf/UwF6LytCFhxEL6bBhE0twEztp9H4ILmaeGZf7Qnis2oEmfUffI6nnnlG3j+zW+50O03PsDZq7exccdRpBctGQduSkGtZEydJ65gYU0WDuyIQVx6AfoPhyMmtRDtrVGYU5GJRYtSsaUhHklZ+XLOnliMo3sjkF2Yi9Urk7HusSSk5uah60AYbPGz0bk/HBn5eWhujEdZRQbKKzOwY0ucK6DBnPJoHEbg0r0IZFW96SyCyuunhRcSWzQOPCNR8rbsPo7br78v4VLLwX6JR+nRCTK9PiW0qGot1m05hLPXnsfLb3+MY4OXkVa0GFZHEUoXbsCzr3wTRwcuw5E5D4mZ+bh5yoL0vDwMHQ3Hwpo0NNYn4ODOGBSWMtsJRWxaIa6dsCrwDkZi8eJUrFyRjLbdMcgqyMPl/hCEJ87Gpb4Q5BSNdUrdtpEt8aWY0XwBQRWb4LuhB/6rj2DWvK3TwgtJnjsORE05ZStx+alXcePWW5i3bAvsSWXjrjFTaFwJskqX40jfRbz41oc4OngZr777bZHcsIRSucYSW4gDO1WbY+nSVPS1RSC3OBePD1uQmFmAq4NWZBbkYfCIHbWL0kRiW7bEiQSfPBaG+Ix8XBuywZFeOA5QDbr+PqNe3nfjAIJYvGi+gMD52xGw8tD08ApWjgOFVDxvHZ5/41vYc2RYpNR8fjKiJPJG/PoPf0T3yWuinsbzOUU5AhzVlZJIAC/2hqK8MhPtrdFYsTwFm+oSsLspDvMXpONEh12uuTxgQUIGQbchPqNgHKBbGYtuctNGDliyB4GLdmPG9nMIKm/AjG1nEMh40cu8gJqd48BIyqsRO9m4u1Mkznx+MsqcvQwXHn9JaMm6nWICah9rdrnG6ihE3+EIkVDa000bEkfVfunSNFHzsoosXOgNRVZhHq4MWJGUnY/rQzYkZBZgpNeCrMICjPSFiHRrQCn1WxoSRj9nFNCgotXwq+uG/6rDmFW1RYCYNXfjtPBcf2ixpI4D526OquhUiREATcMLb34LB7vOIjqtQvjLN7Ti1mvvIyF7vsv1VdUZONUZhrLKLFzstaGwNEfUngBdH1LSe0OONAdWZBTk43K/BdmFBTjfw+vy0H84AvPmp48CenBXLJYtTRn9jLHAnlX1losIrG6C/+p2+Db0Y1bFpmnhMS7Vn5tbvkpsHu2gGbCJiOlq465OvPLOJ3hs834XyQ5LmC0RwJbW4y6vsScWiprPrVKAllVky/PK6iyc7bKhvDIL57vVedpOPqddrZiXge5DkS5Amo/6M0YB5d2eufW08sZbT4u6kqaDF5xVO/oFtrR2YejC0+PCnokoLnOehFNPvfQuZs+vk+9uvoaq/8TtryHcJPXr1yShY28U6tcl4dCuGGxpSBS137YpQcKfXdscaGxIwIEdsdiwLkkcDh3P0X0xEmIZgaytTUNvW4QArt/fJfWkJFGiKEWUJkrVtPAqNsvnEYjhkWfQ0NIxDhBPlFu2Etefe1NelzRB0y6taImYgoScBS58euzrQxbMrcrGjWELyqtYlbeicl4WznTZULuIJTk7Vq1MQXtrDDbWJWLH1jhs3xyPjXUJLoAuXpyOi73KSen3dwE0sLxBbB7tHO2d2L2qLdPC4+dRTW/cehMLVzWNA8RMoXHFEui/9LWPsLt9CBHJ5eOuMRLjVSYA7kzJ3uZYNG1OECe1ckUqzhwPQ1V1pgBbXpUtdrVqfiYu9loFNIK3uT5BvHnngWiR1O5DUVi0KEOcVHahyqJILoAGZy6UHy3qyar6tjPKQ08DzxJbLGp++clXsHjteM9vJILXcqBfWiMEleCarzETU1UCmu6mxKdDqFUrUzF01C5q37IlXjz9yhVpuNRvFUCvD4Wiaj7tqlUiAUospXVzfRLOdVtFyi/125CQ4QFQS1yJCsjnbpSYkbEjY8jp4IWkVslntvdeQGv70LgfrYlqTfV+/NZbyK94bNx5T6Ti2g9GPb+RdAi1fk2KAFu7KAMXemxY91gKju2PxtF90ahblyIevnpBJq6eCMWK5UoqGSZtb0ySeLS8Mlsq+Ww/6/ceV75jZsMMhz+a2Q2znGnhFStwate0SIrJQobxe9C+EhQ6HjogOiLzd52IdrYNSjGaqaj5HIkh1OnOcOxtZh+JReMwLFuWjiuDVtStTUbH3mh0H4zCmtUpAmhNbaZIZdPmxFFAGR1QQiOTCkbfdxygAQuaJQdn3k0PzTyc+bi3ebovH5NWKaAxdtTfgbb1sU37JZVkaDRRRd8dpeTXikMqn6AnxRDqcn8oNtYly7Fli8qSznaF4bHVqZJNkbdzWyJG+ixYuTJD8vnmxjFAlyzNEhsaaohQxgEalL9CqkSsDLFCxEoRK0bTwdOfyRCH4LE8x7STrWACwqDdXUg0ETH/P3HhKXQNXx2XfpqJIVTf4Uhc6AlDY0OSqP++HUpibwxZBGymoL1tUahbm4RrJ0LRuj0OzVsSBdBlyxjPhriEfOMADUmaixk7RpR6ru1U80iVjdPCC2HR2SmR+46ekjbwtWffkAIJwR333SYh3ozDPRdw47k3x2VJ7ogh1BMnLWjdnoCeQ1EilVs3Jokp6G+PlMdMQfe1xGPntjhJQ9ljOrrfIYBurEuVONR408cDygCfY9xl9Sr/Xtgi6jkdPJYN+Zn8QvNXbsPnX/05vvyz32JDUzvCE6eehvL1zLguPv6SxKiphYvHXeOJ9rXEomNvrKSax/bHoH1PrKSf+3fEyXPydzXFo601TgolBLmnLVYApeobS3ek8YDSji7bj8CFOzCj+byEObR/AcsPeJ0XMH+75O8EkPHlhu3tWFa3W6pO566/IKaAkma0UZoIYlTKXJRUr0Nbz3kJqfZ2nJSaqfnaiYghFKV06Ggkjux1iFoPH4vAnuZ4MQVnusKxc1sCho9G4lKfRdRdA7q7KQFH9oyV7khuAZ1VWge/dZ1Cop7MdCobvc4LbujFoa6zUgxmUVirDkFkHv7E828L0JeefEVUmWkqi88M7FmNZwHkhTc/xNGBSxJS3Un6qokh1EB7BLoOxuBCb7hIZMe+WPQejpKidH97FA5TOvstOHE0Ch17Y0YB7T4UiyZD6Y7kFtDg9GqRJkoVJUl56Aav8/x3XcbqzQekXWH+DiR69/y5q7F64z4BsefUDaHDPedR33xEvDjroHfquMzEEOryQJiEQANHotB3OFoen+0Kx5G9sehp4/MwDHZESpzadVAByqOxdEdyC6jFUazsXul6+K7vQuCiXZIyTgcv2Bng/2sSG25zq9Iwu1z13kvKMlFemY7ZZZnyvKg0a/RcwexMFJZmYd78VBTOzkJmfo7Le7kFlBSUPh8hCWUIyliA4KS5CE6umB5e3MShzf9vJIAGO1hLLEIIj1Qfkpd56jPGf4GpUHB0AYKi8jErMg+BkXnymDzzdWbiNXxNsDxWvCDnUT/n8a7OuXzO2GOfEHsWAlYfQQBt2sYBBJaul/SQnt6rPHr6snqERLiqiCciGH5hWXjUki6gMDVlV5PdT9pNXjPDmoGZoZmYFTnWF9fE18yKypcQKtSRD6ujQJp1YfEFCIouQni8eg177Oyv83FYPG+UuobXsh/PxzxHs6CuKRBHpj9HrnO+nuRjsWcjoHaXKrNtGZYSnl/LBfjTgXiZ57+uEyHhmeN+vJEI5IxQVbBdun6XtInf+fALvPfpj/DNb/9wlPj8yRfeQdO+HgGY4BJEOii/sGwJx5goDF9+CTUL49B1MBqW2HxcPRGOgIginOyMEHu4cnkydjXFISopD5cHw+EbXizDYImZeVL/3LwhAY60fJzrDsOjttkSRiVm5mDfjnjMmZuOuZXpaN/jwMwwJ6AhUXkIylkC362nELB0nyyB8WO+PacOfowXvcjzZZXJ7jpcZaTAiFz4h2dj+/4+fPS9n+JrH3wX+46dQllNvYw7MqNiaMRaZ97c1ajf3o6nXnwXn/3oVzh56VmJSx8ITELOnBX45IufCy84ughRSTl458kQkcDrw+GYW5kmgwoM3NPzsvDcBRsCIgrx8pVQ2BNycbY7UorIj61i4B6DhIxc3LpgwSOhs3HrQogAeup4NGpqUrBgYQrO9URhhk0DKj+mCL67rihpqu+F/2MdCKjaAj+GOl7k+e68pGac3Ng/SlVcVrX0l97+1vdQXtsgvBnWdPjbc5QtjC4YtacEn+pOk8C4deDckyK5bd3n8e0vf4HNuzrxqCVNrn00tBjdh6LRtDkeC2tScb4nArGpuXjtmlXOv3gpFNEpubjYZ0f1/DQpJDNnzyvJwpXBcFhi8vD8CEe/8/H0GasAOnQ0GvMXpGLl8iT0tsVghk2FbgrQ8Cz4UorK6kWKmMGIym4a9CrPd/MQggpXIiRyrH5IolTSPn73q1/L7KdvWJaAaQbdE/nasnB/QBKee/U98I+Bvo/vWMAdGFmEtNwcvHLFCltcHl6+YoU9IQ/PnLMhrzgT3YdisHSJ6svv3+FAWUUaLvYR9Dw8e86KUEcebl2wwxqb5wLovOo0GYho3e7ADJtyugKoJTxzdKDLlxX2ORvgu+2MUlkv8/yX7YclfGznREqILb4EH33vZ9i+vxcPBaVMyYMbwWQRmannUy99XUZ0Pv/Rn6N6+Ra5Mfq6GbZiXB4Ix/wFaTKVzF4R7SNTR0otU8/cokw8eToMjrRcPHfehrD4HDw/YhdAb54KFbv65GkDoPPTROr3mAENiczFrJI1UgkSj8xU0Smx0lv3Jm/zkGiE/qFU2VOXnsPVp1/Hw8Fj7dip0CMhaShdUIfv/vjX6Bq+Bv/wHLkhdGaffPFn0ioJilI3x99eJBJ1YzgMWflZIp2Jmdl45aoVjrQcvHg5VGzti5dsiE7OxkuXQ8UsPHPWKi2Ox09akZSVi9PHI1FewRV3MZhXnSL5/+qVieLMxgClXUosh+/uKwjg2PaaDvixZVG+EX4tF73K8229NhrDBUbkIa1wMb73k9+I/eRzM2juSOyiNR3b9nbjR7/4K6zauE/A1ZLNx0+//HXsODgwGjGQ6HieHwlFTmEmnj5rQ1ZBFp46E4bC2Rm4NhSO/GL2kfg807nRQCbOdkegpCwdg0eiUVaRiv72GFTPT5bjvOpkAXbZ0mT42Y2AkiJy4LtjRHnobacRsLhViI+9yaOtDsqsQUhUvoQ6u9oGpf75iCVtHHDuKMDpoM7f4KKFn0jdlI7LeA3NACtVb773udhnzZ8ZViwjOAyh1q5OxJE9sdi0IQGHW2OwdWOCNOB2NznEFBza5cD6NQkSEi1bmiiFECOQCtgUDHZEiSOjBvAzxgClHa3vFYkSyaKEbRwQ6fIu76jwGD4RUNYvWVmaaZAkT0SvHp9djbe/9X3cfP5tCaHcOS8G9JT497/zFaJTK0SiyWe2w4D+1Wscr8kS755TmIHnRziWkyFxaFU1NxuIxLKlHIhwoH6dKi6zqtSwPg69h2NHAaXtZWc0qyBHHJ8roBE5CKzcLDaPtk/sXdNZsX9e53G+KTxTnMYr735b+vJGSTITVZlqvGBlkxSgD3WdkxtASTVfq69nc45hVEbxUhdTwhCK8SdHFumIFi9OxqUBO4rnpOPWBRvySzJw66INs8vTcW0oDAsWpkq5rrGei2zj5PEYoGkCaHahO0Cj8qVwwaWD9M70yPTM4qG3n/Mqb+buK3IDZ9oycfv1D0Q93UkaiaBRMvd0nMQPfv5bAdVoL90Rz7HiT0A5nGsEfpaEUNm4fTEUtbUpYiMZLjH86TscJeHTjeFwlJan4emz4ZINsXTHQL9jnwM7tjhkao82lrb1iVN2xKTkSDrrCigpOh++u68qaWJjbdVhiSEZS3qVt/MSgpIq8GhImrR6GYzT25uBodRSrVlofvejL2XscSqmgUE/WyJUeaaiZvAZQo3022Vm6emzYaioSsXVE3bx1rSvnftjsG5Nojio8so0PH7SjuXLWKl3YGsDQY3HlUEbikrTceuiHREJOZKR8b1dAQ3Pgt+WkyrDaT4v2Q2zHGY73uX1YVbJWvhZ00U6mWLSkRi/C704pz7oeOiAKGV0SGbw3BEl+MDxM7j05Ktip83nJYSan4aR/nAJyil1zJ5qapLx+MlwrF2dIMNhPYeisXplAq4PM4NKxfnecElZOWVyecAm0nvztB22OFVU4Xu7AGph5WlRKwKW7ZNcXDw07R776Eu9zFvVjpCwTHEYVE3GjgxxtL1kKPTFT/8C2/b2CLjasUxGBJ7q/ukPfinbaXi6CQyhbl/ktEiChEzbNysPTxPAdJLAtjQ6sGtbPEb6bTIDNdJnEzAJKh8vWZKGJ05a4WcfK026SihrjQUr4MvCBjOnBc0qJ5eA/IRXebStLB3SMdWs3i6xKIsbBPPY4BUJ1tln4nMzGJ5I3wy2kc9cve1WOjWpECpB2hrM4TfVxeP6UDj2tSiJZQLQsF45rr7DMahbE4dLA1E4uDMKzY0JAjIHyW6essLfGYOSTDa0AMHxpfBtvarUc/1xUdmAis3w2zHiVZ4E+M6mGu3ngc4zslj25gvvyJIZppNmMzARBdhVsYQ2mWEVeRNJtQ6hXr5slZlQ9uVpM+n9Tx+PkOYcvTptLfP71qZoXB6MRv06B44fdOBCTyga6xMxfCwSM8Mm6svbs1X+zQ0AGZAvaEHA0r0iZV7lsVGXsxgsH1KquHvD7/7+P+Mf/sv/EPV/MChFpFenju6IEkkgmbKyvMd8/q0PvivNPTom8/VmYghFW3lsX5R49uMHonBkT7TUTDmEy+d0VnubY3C41YELvWFo2sRowCGTzrwRzOl16Y40DlAplDD4rtnh9NAb4LvlpIzSeJvnX7sbM2clSgfzy5/9pWwmOHfxJnz7y5/j2Ve/KQ6LE8hUXUoxbayQ8zntJW9E7+nH8b0f/wbtfRcl5pxqCqtDKC7rPsGO5r4oKdedOBopCxvOdtulEE3HReA4oSfS3ObAue5QGZLoPTxWunMLqAT4ZfXwX98lKioq23JBjnzuNd7cTZhR34eB4SsCIIvCdD5UcxY1uODrrfe/K1UoluXYPt5xaEDy87buczKy841PfiDnhy4+LeU/vt4cIk1Gj9qKcb6XKh6J8z12UXtKZv/hSHl8oiMCnfujcb7HJsF832E7ug46cOa4DaeOR2DntrFKE2k8oNH5CEqdJ7GieOMVh6SaL46EQHiNtwG+e65jc0uHVOCNgT3VnJJIHieQ67YdloVd564/LxMlfWeewLY93VKEZhWf0joVFXdHDKGqqtPw3PlQKe+d67bjXHe4SOr5XjsGjkTg5DG7ZFOnuyJkFQkldKQvVCSY0vvohICSIvPgp+0oq0SL90hALqGPN3lbT2OGYw6CJgCDQPnaMkfVXMiaLg6Ilfw7lUh3ZI1lXz4DRaXsw2eieE6m9Ob5nJUn9uHZk88rVn35vJJsVM5Lk3NZBdliOvR7uQeU3j51nnj84LRqBCeUqV56SpXXef8W+vIMyv0jiqR5NxExXw+IVEd9vc7hNSlAY51xlO6rs6c+Xbw7IKadrOYzfWQIxAIy01HV3VRjkCR3ozjkkRjYB/PznXyCZzH33g3njEd3POP17sjHEpqGgLXHnI6jS5a8+K88pHrrEjt6j8dqliUswwny+C+jSYPEcMjHL15UntkPl3FnlCxFbHqVmIL7AxKFCLB+DX8sb4QqqmTI8hprbL6AKDfBwUZfkaxzJzh8TpVXn6vO8ciePHn6OpuzPy/XO2jnWSNQ72kCNFX6PNKXp32b3wS/rafgv3gP/Fe1e4/H3n99LyyWFOdkyXggCQjBYCuY9nFF/R6M3HxZUlPm9B989uNR4nOGVjsPDYpT8/FPEClmDCr2NTwbb773KU5cegO1CyPQ1x6LgIgCPHPWhkesxZId5RRmYdXKZOxpjpN8/MnTNjwYUoKR/jDEpuVLoZmBPmfoOeboEzQHVwZs0jI5sDMOpXPTUV6Rjs4DsXgwpAihDqq8PVvSTW7yJ5K1aLfqWLIVXN/nPR4XfjWfR4gtw+1WGQyVKHUPzkqW8Ii9du4Qdqj7nEzZMXDXlSNmUQUVj2HTzqMSUn3xs78U78/pEp8ZscgsWSZ107PXbmOmLQdRyXn48HYQAiML8Ow5VevkqrnjB6ORnJWNV69a8Yi1CG/ftCAkOg+X+iOkDsq+PFvEMSm5eP1aMHwC58gxNjVHevELa1JkaOzqiQjcF0SpNzgltj+4s4Mf40U21ha2wK9xSFXcvcFb0CyABieWS2jmCmaJxJ/cCoNpI8tuZTUN0nC7zz9BPHxARO6oR6c683qCT8nk5AgnTCjJXB7OugDDKp8ZDtjiC+ETWCqBO0cPCcDlATvC4vPw7lMheDS0EG9ct8oQBEOlynnpsmR7b7NDdrxhkcTfno/XrnMYogC3LljhSM3B8DHVRmY/6URHFO4LKkaoAOooBu2opJtVjWriQ4/mbHC2RLzF4wLa2etUG9lpR3Ubgwu1fvLrP8jODBpE7XRYfTc6Hu1w+Fp70hx5vY+PRUZv+Hfw+Fn4+NhEYmnjGGuyL//GDYvMQb31hAWWmHy8cInti0z0tkVj8eIUGb05sMOB2WUZuDJoR0RiHl4YsSI4Oh8vXQnDrMgC3L6oAOXkSEVVOpobHZKm+gSViu1VgFpSVLrJxtrmIQRSUsUEHIC/5OJe4rEvv6odFivt6JjaU9UpVcyOfB6KktUbU5lG5qpjxqW8llkT1Z9Lan78q9+jesXW0XN0LPcFleDmKRaT02UKmYsPWG3iY/bqT3VGSBeUJiE6OVf6TdbYXLxyNQzBUfl45pxqJ7OtPArovHSxsYd3x+C+UUB5t8MzVZmN6smqOstsrLA7V254jcf+fOMw6AgJKEMievHz11+QppvPw9FTXqxA0Pnagso1+Olv/gZ9Zx6XIgsnRjinz/3zdPZEr8xCyMKFqi+flpMltVBHWjbeuGEVAGlHOdf06lXON+XIkbb3ufPs29NhWRGfniu2c055KgY7+A8FUtDW6kDd2kQ8ZKEmEVB+QfaTkuaq7iSn5B47IkMPAdVNUsH3r9npHd68rfDddVlCGx0jchyc+9dxSYyKLycOqShxvMbHN0768n/++z9KNEB7ycUN9PJ8zF4V7SnDKmU2CGoRXrtmQQYHxM7bkJ6rBh7YmGO1iZMjBLygJBOX+sORX5IplfziUm6ZEY05c9WAg7STj8Sgal6y1ErpvB6ycO2qBpRBN+ebuGFA5Wb4bRxUozSstPMxVdYbvCV7BWRO+9mi83FfQKJM17GVTGmbbKEWgWG5js7qylOviZlIzqvBA7OSRf014JRUlgDZh2IsSx7jx/uDS2SZNufk16xOFHVng0735bnVZatLXz4e7XvisHxpAroPOVDtHGyoYtdTgE0R+8vVyY+EFkvsqgB1lCg7yriR6snyGiWMozmPHREp8yaP+47Y7Jm4LzBJCsrb9/VK7DnRfiMEjOBwpdyH3/2JrABhvElvb7wRlF5KOj0/r4tMKZc+PZ2TBOhx+eKcaC91X57qzzbypX67RAGnOiOxXPrycdKXZxukaVMCNtWp0h0ltK89BrWLUnFlIBR5xdnwC6fmGFJPiy1dVgrT5tH2iWTR7i1o9i6PozkNfQgNS8dDlnS88c3PsGhNi0iVO0dEgMTW+sahalkjfvm7v5dVIHq6zt1rSAyx3v/sK9nghUG+vA+dxqwSqcbTITGUWrokGRd6I5xt4zDpZD5zLgzlFWmyMqSmNgVdhxzY0uBA0yYHutsc0pcXQGu5FDxUFi9wtmkMUOa6kbkIyl6kpuS4e82yA+KZxUNvHhKP7RVeZSN8d15GaGQuHgxOxYtf+0hsoFZNIyj6Oc0BTcMv/+ofMG9Zo4Crc3wzkBpMnv/gs6+kL09brUItVQTJyM+Wch2HHDglws0FGOizDbJiebLEqRVVKbhxkruEp+F8TxgWLUrBkT3sN8XK/OiZLruAfmPYLoH+rCj1XcaqTfxyUflSB5VMZ0Ov8tC1u1QsyZjSG7yanRLgWzMWwGdmLIYvPYuO/hGJPY0qTzVmfEm1Znz58fd/JhkS7ae2l+6IwPF1rORzCto8XaJDKE4yM+2kM+IUMqV03WOJsmPDsX3RaFifgJE+OxYsSMFIf4S0ljsPxGFLQ6wM457v4TBEKp67ECF9+fGDDrSjoalSo5QJZGY6C1vUKA0r7RKke4lX143gio14xM+B5fV7JcVk1mNzAkrAaFM5mUzHQwdEIClp+hpPpMMpDk88fvtr8PFzvVF0HAyhamtTca7HLrOdbB+z2bZyeaIM2rLbybnRzgMx2LA2Aed7lWngNXRcu7bFSXGZc1AcguCiiPGDDgxHrKnw5xpM9uUb+hSwDMjZq19+wHu82p3wX3sM1tBUzAzLlllO1ZhLlszHZ6ZDzAA3ueYG/1RxnRmZATSSNgHMhpjLcx0oJdy8CQFDKPaBONrI9jFDIwLFdJMr6Qgogd3dFIPW7fE4eSwcmzYkYfiYXcAksYq/dnWKLGXkYga9EsRF5TnoIBMdnJJb2SYVIlHZedvUrLy3eLSj288hNDwDj1gzZV6J4GnnwyD9Z7/5WxRWrZlSOKVAcjqvh6NklzKuTDabEU3GEGrwSCROHovErm2xONcTgYM7Y2WTF0og7SrX03MJYtOmWAwdZYc0QvryJzs5upMigw4zw1RQ7wooiZX6hDnw2zmiPPTaY1LTHA2lqLLe4FU3qQUMjhJRYbaM2Zd/873PcP3ZN/DyO59IxkTpmmy3MUolTQSzIgb0XFTL8h5fa77WSGo9Uj5eGGH30iEbXbFJRyklyFy2za4mI4FDu2LRtisSw50ENgZdh+Jw4kiYhFNDR6PwUIgqjPB9XQGlSoVlqAUMFZtUPbN2l5Th6FSkeOINngT9A5iVvwJhMfm4PzBJJpn/wz/+M/7b//y/IrE+j0RLgYQeWxdJjKS9vBRGZjqkJsoZqW9++qPRVXeeogCSDqE4HEYpPNOlOp/HD0Tj5DF2OqPQ2xaJk52RsnEWB28H2jn0wMW0Dgy229C2OxZDx2JwfzCL0m4BZYCfrKTIqZ4S+tAErDikiide4fWrXv3yg7jvfhs2tHTg17//o2whRDX/0S//SsIp2lXaTWZULNPxKOSfIM8Z1NObc0nNV7/6vVSqGH4R0MntrQqhMgsYQlkFTEqjBpYSSknl0m9mVGwhDx21yYIHtpEH2sNkSIJ9+QeCPUko7WhYhoRNUthga8TZseRRVNZLvMD5TXiorhcnhy/jh7/6PVILFokn58wo1ZdbD339kx/IHvfcf4SgcUZ0T8cwOvovSTGFdVMOhbEWyioTgda5vhlAd0QpvT+4WJwSx28omVR7BWQkzhy3C4+JwEB7OI4fjJUl3x374tB90C5t551bHbg/eLZUmsYDSuLAGAdvOX64aLf0gyhlgXQuBGdxq3d4VY2YsfMytu/uhD25XEptxrId1x09FJwifXlursodHNkOGbn5igw2sNRXsWSzmAQ6LrZMaAbG/Z4JSIdQCxam4aXLFgnWr54Iw7UTNokz6Zgu9NrlSMnlkfuOMHM6dcyGJ06GiZ1l6Y43h+85HlDe3Ygc1ZenHa3rllkkKRI39Emm4xUec/zGYdwfPRtB9mxYTd5YVYiK4ReePVqZJ3CKEqSKpKfr6NimKpXuiB6aeynrnnzRHPbiVV+ez9mXzy1WVDwnA7nF2bKenr179uXZTtbNuvGAkqLzVV8+gXvNV8n26WqNe6V3eSmVsCaWSUdy3HdwEoFiv0k7IqHRSv7EdvJOiLm4n73ISXzsfO7ks+pP4nMe5frwYhcwSc5qU7Gzh66PXOs+DTw3P8Qd6d4RQWNIRODUpB378mpZjSqazBbiY+MEiX7M16m+vOG9R69xfe7Cu6e+vC0dAVz+whUg6zrVShB6ZdYvWXUXXuM98g6qvnyFsy9PcD2M0KjChgKJFSg6Gq6bZ+GYfflM9uUzqgTUBwKTJUXlY/0aenjeCB7Zz08rVH152ktKkuqzq8oTP0/12dVjNdqtzunruT5exawFAqScc3DNvQKX11icfX0FKPvy0utRTTQJxBuH4b9kr+qte4O3ZRj+dHAbelQ/ifbSBCiBVOpdIjaTnn5Ffavsq8xcnx6da+T1kZWkZ17+BnYc7BeA9cADEwHeABaiX//Gxxi8+BpqF0ahr90Bf3uBrKB72FoszianKEsWLqi+fIH05R8w9OVZ4mPPKEL35WfNkdl6R2qu9OU5Y19m6MurNrI9S3bullolJYvxIuNEemZ2Ltlbv2fegEg+EwbZgEDU31VFqZ4EhHEkRxY54vj2h9+XbYi4j73uy/N63Zen92eayfHx01duSRuFDour68g7c+UW/MNzEZWcjw+eC8KsqAKpdZaWpzu3t4xGUqbqyz/s7MsHR+dJdWm0L384RnpOxr48l9Gc7Y6S9fLzqtmXj5S+fBhb1vxhHM2WcUMG3dJHb1cbB7CQwRhynbO3frc8VunZl99+TjZvYZlQarAGMFkEZnX9zfc/lw4mRxWp8pQ8jtQYxxVZ/OB0M1NWno/Lmicz9XwdY9XPv/o1tu7pgs/MeNgT2JefLbP07MtzNQdHE1378pbxffkW1Zd/4lQY/MLz8fp1G/zthbh9gf9dUfXl+V5LpS8fjfuDisUs+Eh2ZEuHb9MZVQfdPGTorfeoQJyLDqiy98Jb2WboyzullGruUM06bu37w1/8Tta60y4yF9dOic03Y1ikK0/0/myJ8PU+PmGyoZb05bvOwufBCOcuuAXiiTmpzAYde+xvPm4Ru8o8Xvryh1Vfnv2lAzsdMlmi+/IvXrKIPX75SphMnty+aBFATx2PEvC5eoR7OTMWVYAyhrOmqF0XluxRVXX2f5gyLmdvfZ8apbln3qCYAIJttKMEhz0fjt40H+iTHJ6FEe3ZNRntLUmvs2csyuO7H30hgLImwBXK/DeWTBYsUoApwP1BJSJtc6vSJWV07cuzj8S+fKZ0QaOcfXlLjOrL87PYl4/Xffm0HJzsjBZAG+vH+vJOCS1W6aaxL89RGhYyuGU6U0Zv8GijnRpAjQiOpYrMxn3+iZI68r8kcC6J0x4Trd7QZoLOh0UVlfv/tayXZ9rKDIs1AN4g9T4c4iqQriTXZl47ES5tZK7rjE/PxuvXrbI9BtfNsy//ytVQqcDzyP9M49KXz1C2c6ydnCLd0Q1rE2XITAouEiNyI5fkSvhxOwuW2bjajRkNPbQ2Aeyt3y1PqvTsy2+TGarg0dnNXMnhf/Dz34mjmQqQOtBnOMX5JdZRpS/vp/J46cv7xcsUCbd3o/lQIVWBFJW5TUZGvpoQIbD0+gWzM2SNErfLYGuE6+e5yo79edZI2REd7IhGmbEv71w3z8W0/OeA7MsrQPllGYBzOQ0XZTE9pITp3jpDH6ost0xneHW3PHp8Z18+MGcJwmIKcH9gsuyoyP+QyCoSJdademswaVMZCdBZMaf/zg9/KUWRh4JTZbWIjkG59p5SysEzPraK2udLUZmr4Kjm7B9NtF7+4C4H6tbE4zD78ssSJH8fWy+fIl1P9qK4OQz/sw1HJNUoDn+A2NFU+BMAmZxTFSLZ4oIemqU8Shul7p55HfBf2IKwiCzcH5SCJ26/hSZnX56S5A5QreK0iYwEGIcyXGItlJmT8XWUYC6r4Xp5Fpq5Oo9A6748vfmrVy0yJcIVyZwaefa8GnHkzCjt6fCxKKxYlogje/kPUtV6ef7jAPblOfAwf0GyjDkSSLaR80uyJRVla0UB6vT0qi/frspsTuciJkB6697gDaoB3Loe2MIz8LA1E699/VPVl7ekiXS5A5SenirOLYTZGuHMKCVae3t3r6F3J/CcFVVr8Z1hjbMvz0k7hlLLlyXjXHeErDrmMBljVG7kUlGlFteyfcyVc1yFLH15p6QyPl20KE3WfBbN4RJLDaiovKowcWUb/9cmvT29tATkBGLToFLje+U5h3FntlyUUZyHgtOk1il9+ZDUUUB1bq7HGBlr7j16Ej/7i78VUAmubiW7y6tFouNnC6DSl4/IlfehHWXRI7sgW2wnZztZkef6d/aPuK36qhXJzv2buDu4kljWQJcs4X+fjZO+PHfC4e5j3NHx2lAE4tLUBgSGQQcnRReofUcY4Os+OieQGUvSBHCU5m55dU5ezU7MbDqL0Kwa3DfTgaGRZ3Ckb8TFhpKoxowvWb5jikn1jU2vFEmm+ruTSnUTOG+aJfuO8h+pKnXXSYTKxR8ILpHlh8yEeFy0KFlWIdetTZDdHriPPWNSFpu5SQHbyJxzOrY/DlsbYiVV5VomburyzLkIRCblyMw9q2YK0FG1T1MNtSpOfJxQk3ir2yXbEVCY/dTcO497iIZUblJ9+Ya9spMYU06CqObkS6V6n5izQBwPHRAdER2SJ7OgAeV78OZwGw0OocmNSnDeKGcxhA6EA14sGO9pdmDP9ljZjGXNqkTx6ps3xMt/VSC4tKFnumhTk6RFwpVzbCOzGM1M6fpQhGRduho1BqjTMUn+zcaa3tCFtpA72lBlvcVjKLWmA6G2NPjac/Hh5z+RdZ0EUebkfePEDHCimaGRagerbGkiMHnU13BAguvl2Xcy2lm1SoT1zyIZadxcHy82lCCxfUz7SkDZFmndHiN7MQ8ftcvKY27Bzr3uSezRr30sWYomvuGqjcz3dqo8JbRYUsKxvvwh+C9qHc3JRY3ZWzer9h3zhhBYtVVmqELtWZhhy8KCFdsEPHviHPH2vadvSLZTWLlG7KexlWxMQRWQOj5VWwz7PBojGwyev/GCBP7myMGo9tzphms5uSa+tSlW2hxsGRNY2kgOP7Dzyb789s2U4hh07mdfPl715Vel4MZQqGxAwKU5BkCdxI1OE8vgt+OihDmS6VBldShFlb0X3pqjqqNKT79jBEEOlac/HJKGg8fP4PVvfAfXnnldlmlTUhkSEUwWQ7RtNRK/M6VPX8OJPP7fEC5eYEhlBt9InEVirs7QiX15AsfRHDU9orqebBm79OWPxWI7+/IH4zDUwZXJ8WIquIKEXU/eLAOgSkpZXvPj7jVcNcy4lDva0ARwqyA6K47U3AVPKlmap/vyBaov/2BQqizo+sMf/wn/+M//BwtXbZdeOwsktKm0gSRKGx2Xfq4cULZkRqyJvvHN7+Ddj79UgBmckZl0wZj5PTdsMfflmdcf2x+FnrZImRXVfXn+9y825diXP3HEhkO7ldQ+5KyFugI6akdTlGTpgFwynT5nb32PU43vgaffbzn78gfwwEPhqGvuwC9++3eS3RRXr5NUVG0/tEtApOrSuTBPV6T684wA6M37zz4hr2GlSi/x9gSmJlbk2Svi4C3zdYLKuJTenhLKJd00BYMdETI4xpTz5DGbZFXMmk502KTIwp0dH7J4AlQH+OzLr+tUK0OosuLxW5TKMki/Z94QZi1oxsN1PTgxdAnf//nvkFpQi0cs6RLyMNPZffgE3vnoC3z8/T+Tf+PDrS9ajwxLv55LvTlZR9XmoNmZq7ekJkCwp9q407aUOThB5EYDpzrZNg4XcCmtNAEElWPfQx3hYktPdobj6D7a1nDZPqOlMQ4Phsx2tlbMNpR3lYO3GQtHN7BSdcw+GUwQcLjskL31u+WtIK9fBfg7RrBtd6fULVlEVn15FczTOTFU4v9CbmjukKkQDoBdfOIlDJ5/Skp9FYs3yfdmFCCjjh5SV3fEH88Qin15Lqt58ZJVwigOL3BymRtdEVCGRxx4YExKs8AWSHdbLE532nB9OEzWyz/gEdBRUPOcdpR9+a6x3jqLxlVblWO5J55zK+HNQ3ggplSyNPbljWAQHMacTBtZmdcjOIoSBXC98yLt6UQh1USkgdV9efbi2ZcXcvbm2ZfPL1F9eT7nTD33XvZSX77MC7zy0b58KKvqzqDb9YcqT67GFMcckdFB6f8RcjdAmonFDd1790gRY0fdrzf35f8fny+YVVsWdYUAAAAASUVORK5CYII=')
    Set-FilterExamples $box $bytes 84 24 78 175 270 2
    $validationTip.SetToolTip($box,'Same line pattern reduced from 504 x 144 to 84 x 24 with each FFmpeg filter')
}

function Set-FilterExamples($box,[byte[]]$bytes,[int]$sampleWidth,[int]$sampleHeight,[int]$captionWidth,[int]$width,[int]$dropdownWidth,[int]$zoom) {
    $stream = [IO.MemoryStream]::new($bytes)
    try {
        $image = [Drawing.Image]::FromStream($stream)
        try { $box.Tag = @{ Bitmap=[Drawing.Bitmap]::new($image); Width=$sampleWidth; Height=$sampleHeight; Caption=$captionWidth; Zoom=$zoom } } finally { $image.Dispose() }
    } finally { $stream.Dispose() }
    $box.Width = $width
    $box.DropDownWidth = $dropdownWidth
    $box.DrawMode = 'OwnerDrawFixed'
    $box.ItemHeight = [Math]::Max($zoom*$sampleHeight + 4,$box.Font.Height + 6)
    # WinForms reports the normal combo preferred height even for taller owner-drawn items.
    $box.Parent.MinimumSize = [Drawing.Size]::new(0,($box.ItemHeight + 8 + $box.Margin.Vertical))
    $box.Add_DrawItem({
        param($sender,$e)
        $e.DrawBackground()
        if ($e.Index -lt 0) { return }
        $bounds = $e.Bounds
        $samples = $sender.Tag
        $zoom = $samples.Zoom
        $width = [Math]::Min($samples.Width,[Math]::Max(1,$bounds.Width - $samples.Caption))
        $sourceWidth = $samples.Width
        if ($zoom -gt 1) {
            $sourceWidth = [Math]::Min($samples.Width,[Math]::Max(1,[int][Math]::Floor(($bounds.Width - $samples.Caption - 4) / $zoom)))
            $width = $sourceWidth * $zoom
        }
        $height = $samples.Height * $zoom
        $dest = [Drawing.Rectangle]::new(($bounds.Right - $width - 2),($bounds.Y + [int](($bounds.Height - $height) / 2)),$width,$height)
        $src = [Drawing.Rectangle]::new([int][Math]::Floor(($samples.Width-$sourceWidth)/2),($e.Index * $samples.Height),$sourceWidth,$samples.Height)
        $state = $e.Graphics.Save()
        try {
            if ($zoom -gt 1) {
                $e.Graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
                $e.Graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
            }
            $e.Graphics.DrawImage($samples.Bitmap,$dest,$src,[Drawing.GraphicsUnit]::Pixel)
        } finally { $e.Graphics.Restore($state) }
        $label = [Drawing.Rectangle]::new(($bounds.X + 2),$bounds.Y,($dest.Left - $bounds.X - 4),$bounds.Height)
        [Windows.Forms.TextRenderer]::DrawText($e.Graphics,[string]$sender.Items[$e.Index],$e.Font,$label,$e.ForeColor,'Left,VerticalCenter,NoPadding')
        $e.DrawFocusRectangle()
    })
    $box.Add_Disposed({ param($sender,$e) $sender.Tag.Bitmap.Dispose() })
}

function Add-UnitLabel($inputRow, [string]$unit) {
    $suffix = New-Object Windows.Forms.Label
    $suffix.Text = $unit
    $suffix.AutoSize = $true
    $suffix.Margin = '3,5,0,0'
    $inputRow.Controls.Add($suffix)
}

function New-DigitTextBox([bool]$allowFraction = $false) {
    if (-not ('AnimationDigitTextBox' -as [type])) {
        Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class AnimationDigitTextBox : TextBox {
    public AnimationDigitTextBox() {
        ImeMode = ImeMode.Disable;
    }

    public bool AllowFraction { get; set; }

    private bool DigitsOnly(string text) {
        foreach (char c in text) {
            if ((c < '0' || c > '9') && !(AllowFraction && c == '/')) return false;
        }
        return true;
    }

    protected override void OnKeyPress(KeyPressEventArgs e) {
        base.OnKeyPress(e);
        if (!Char.IsControl(e.KeyChar) && !DigitsOnly(e.KeyChar.ToString()))
            e.Handled = true;
    }

    protected override void WndProc(ref Message message) {
        const int WM_PASTE = 0x0302;
        const int EM_REPLACESEL = 0x00C2;
        if (message.Msg == WM_PASTE) {
            // Keyboard shortcuts and the native context menu use the same paste path.
            try {
                string text = Clipboard.GetText();
                if (text.Length > 0 && DigitsOnly(text)) Paste(text);
            } catch (ExternalException) { } // The clipboard can be busy in another process.
            return;
        }
        if (message.Msg == EM_REPLACESEL && message.LParam != IntPtr.Zero &&
            !DigitsOnly(Marshal.PtrToStringUni(message.LParam))) return;
        base.WndProc(ref message);
    }
}
'@
    }
    $box = New-Object AnimationDigitTextBox
    $box.AllowFraction = $allowFraction
    return $box
}

function Add-Setting($panel, $key, $label, $default, $width, $caption) {
    $unit = ''
    if ($label -match '^(.*?) \((px|%)\)$') {
        $label = $Matches[1]
        $unit = $Matches[2]
    }
    if (-not $caption) {
        $caption = New-Object Windows.Forms.Label
        $caption.Text = $label
    }
    $inputRow = New-OptionCell $panel.Options $caption
    $field = if ($key -eq 'Color') { New-Object Windows.Forms.TextBox } else { New-DigitTextBox ($panel.Mode -eq 'grid' -and $key -eq 'Fps') }
    $field.Text = "$default"
    $field.Width = $width
    $field.Margin = '0,2,5,0'
    $inputRow.Controls.Add($field)
    $panel.Settings[$key] = $field
    if ($unit) { Add-UnitLabel $inputRow $unit }
}

function Add-Color($panel) {
    $width = if ($panel.Mode -eq 'grid') { 81 } else { 63 }
    Add-Setting $panel 'Color' 'Background Color (HEX) #' $startupSettings.background_color $width
    $field = $panel.Settings.Color
    if ($panel.Mode -eq 'grid') { $field.Tag = 'AllowAlpha' }
    $picker = New-Object Windows.Forms.Button
    $picker.Text = 'Pick...'
    $picker.Size = New-Object Drawing.Size(52, 25)
    $picker.Margin = '0,0,0,0'
    $picker.Add_Click({
        $dialog = New-Object Windows.Forms.ColorDialog
        $dialog.FullOpen = $true
        $hex = $field.Text.Trim() -replace '^#', ''
        if ($hex -match '^[0-9a-f]{6}([0-9a-f]{2})?$') {
            $dialog.Color = [Drawing.ColorTranslator]::FromHtml("#" + $hex.Substring(0,6))
        }
        try {
            if ($dialog.ShowDialog($picker.FindForm()) -eq 'OK') {
                $color = $dialog.Color
                $field.Text = '{0:x2}{1:x2}{2:x2}' -f $color.R, $color.G, $color.B
            }
        } finally { $dialog.Dispose() }
    }.GetNewClosure())
    $field.Parent.Controls.Add($picker)
}

function Watch-IntegerField($field, [int]$minimum, $toolTip) {
    $validate = {
        $value = 0
        $valid = -not $field.Enabled -or ([int]::TryParse($field.Text.Trim(), [ref]$value) -and $value -ge $minimum)
        $field.BackColor = if ($valid) {
            if ($field.Enabled) { [Drawing.SystemColors]::Window } else { [Drawing.SystemColors]::Control }
        } else { [Drawing.Color]::MistyRose }
        $message = if ($valid) { '' } else { "Invalid number. Enter a whole number of $minimum or more." }
        $field.AccessibleDescription = $message
        $toolTip.SetToolTip($field, $message)
    }.GetNewClosure()
    $field.Add_TextChanged($validate)
    $field.Add_EnabledChanged($validate)
    & $validate
}

function Add-Clone($panel) {
    $enabled = $startupSettings.clone_last_frame
    $check = New-Object Windows.Forms.CheckBox
    $check.Text = 'Clone last frame'
    $check.AutoSize = $true
    $check.Checked = $enabled
    Add-Setting $panel 'Clone' 'Copies' $startupSettings.clone_frames 44 $check
    $panel.Settings.Clone.AccessibleName = 'Frame copies'
    $copiesLabel = New-Object Windows.Forms.Label
    $copiesLabel.Text = 'frames'
    $copiesLabel.AutoSize = $true
    $copiesLabel.Margin = '0,3,0,0'
    $panel.Settings.Clone.Parent.Controls.Add($copiesLabel)
    $panel.Check = $check
    $panel.Settings.Clone.Enabled = $enabled
    Watch-IntegerField $panel.Settings.Clone 0 $validationTip
    $check.Add_CheckedChanged({ $panel.Settings.Clone.Enabled = $check.Checked }.GetNewClosure())
}

function Select-GifFolder($owner,[string]$initialPath) {
    if (!('AnimationFolderPicker' -as [type])) {
        $pickerSource = @"
using System;
using System.Runtime.InteropServices;

public static class AnimationFolderPicker {
    [ComImport, Guid("42f85136-db7e-439c-85f1-e4075d135fc8"),
     InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IFileDialog {
        [PreserveSig] int Show(IntPtr owner);
        void SetFileTypes();
        void SetFileTypeIndex();
        void GetFileTypeIndex();
        void Advise();
        void Unadvise();
        void SetOptions(uint options);
        void GetOptions(out uint options);
        void SetDefaultFolder(IShellItem item);
        void SetFolder(IShellItem item);
        void GetFolder();
        void GetCurrentSelection();
        void SetFileName();
        void GetFileName();
        void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string title);
        void SetOkButtonLabel();
        void SetFileNameLabel();
        void GetResult(out IShellItem item);
    }

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"),
     InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItem {
        void BindToHandler();
        void GetParent();
        void GetDisplayName(uint options, out IntPtr name);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int SHCreateItemFromParsingName(string path, IntPtr bind,
        ref Guid iid, out IShellItem item);

    public static string Pick(IntPtr owner, string initialPath) {
        var dialog = (IFileDialog)Activator.CreateInstance(
            Type.GetTypeFromCLSID(new Guid("dc1c5a9c-e88a-4dde-a5a1-60f82a20aef7")));
        try {
            uint options;
            dialog.GetOptions(out options);
            dialog.SetOptions(options | 0x20u | 0x40u | 0x800u); // Pick folders, file system only, path must exist.
            dialog.SetTitle("Select a folder containing GIF, PNG or JPEG files");
            var iid = typeof(IShellItem).GUID;
            IShellItem start;
            if (SHCreateItemFromParsingName(initialPath, IntPtr.Zero, ref iid, out start) == 0) {
                try { dialog.SetFolder(start); }
                finally { Marshal.ReleaseComObject(start); }
            }
            int result = dialog.Show(owner);
            if (result == unchecked((int)0x800704C7)) return null;
            Marshal.ThrowExceptionForHR(result);
            IShellItem folder;
            dialog.GetResult(out folder);
            try {
                IntPtr value;
                folder.GetDisplayName(0x80058000u, out value); // SIGDN_FILESYSPATH
                try { return Marshal.PtrToStringUni(value); }
                finally { Marshal.FreeCoTaskMem(value); }
            } finally { Marshal.ReleaseComObject(folder); }
        } finally { Marshal.ReleaseComObject(dialog); }
    }
}
"@
        Add-Type -TypeDefinition $pickerSource
    }
    return [AnimationFolderPicker]::Pick($owner.Handle,$initialPath)
}

function Select-Path($panel, [bool]$save) {
    $field = if ($save) { $panel.Target } else { $panel.Source }
    if ($panel.Mode -eq 'grid' -and -not $save) {
        $start = if ([IO.Directory]::Exists($field.Text)) { $field.Text } else { $scriptDir }
        try {
            $folder = Select-GifFolder $form $start
            if ($folder) { $field.Text = $folder }
        } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Could not open folder picker') }
        return
    }

    $dialog = if ($save) { New-Object Windows.Forms.SaveFileDialog } else { New-Object Windows.Forms.OpenFileDialog }
    try {
        $dialog.InitialDirectory = $scriptDir
        if ($field.Text.Trim()) {
            try {
                $folder = [IO.Path]::GetDirectoryName($field.Text)
                if ([IO.Directory]::Exists($folder)) { $dialog.InitialDirectory = $folder }
                $dialog.FileName = [IO.Path]::GetFileName($field.Text)
            } catch { }
        }
        if ($save) {
            $dialog.DefaultExt = $panel.Extension.TrimStart('.')
            $dialog.OverwritePrompt = $false
            $dialog.CheckPathExists = $false
            $dialog.Filter = switch ($panel.Extension) {
                '.png' { 'PNG base name (*.png)|*.png' }
                '.gif' { 'Animated GIF (*.gif)|*.gif' }
                '.webm' { 'WebM video (*.webm)|*.webm' }
                default { 'MP4 video (*.mp4)|*.mp4' }
            }
        } elseif ($panel.Mode -eq 'telegram') {
            $dialog.Filter = 'Numbered PNG (*.png)|*.png'
        } elseif ($panel.Mode -eq 'frames') {
            $dialog.Filter = 'Animation or video|*.gif;*.webp;*.apng;*.png;*.mp4;*.mov;*.mkv;*.webm;*.avi|All files|*.*'
        } else {
            $dialog.Filter = 'GIF animation (*.gif)|*.gif'
        }
        if ($dialog.ShowDialog($form) -eq 'OK') {
            $field.Text = $dialog.FileName
            if ($save) { $panel.TargetEdited = $true }
        }
    } finally { $dialog.Dispose() }
}

function Get-FullPath([string]$path) {
    $path = $path.Trim().Trim('"')
    if (-not $path) { throw 'Specify an input and output path.' }
    if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $scriptDir $path }
    return [IO.Path]::GetFullPath($path)
}

function Confirm-CreateOutputFolder([string]$folder) {
    $message = 'This output folder does not exist. Create it?' + [Environment]::NewLine + [Environment]::NewLine + $folder
    return ([Windows.Forms.MessageBox]::Show($form, $message, 'Create output folder',
        'YesNo', 'Question', 'Button2') -eq 'Yes')
}

function Enter-OutputLock([string]$target) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($target.ToUpperInvariant()))).Replace('-', '')
    } finally { $sha.Dispose() }
    $mutex = New-Object Threading.Mutex($false, ('Local\FFmpegAnimationTools-' + $hash))
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne(0) }
        catch [Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) {
            throw "Another tool window is already writing to this output. Choose a different path or wait for it to finish: $target"
        }
        return $mutex
    } finally {
        if (-not $acquired) { $mutex.Dispose() }
    }
}

function Get-FrameOutputs([string]$directory, [string]$target) {
    $pattern = '^' + [regex]::Escape([IO.Path]::GetFileNameWithoutExtension($target)) + '_[0-9]{4,}\.png$'
    Get-ChildItem -LiteralPath $directory -File -Force -Filter '*.png' | Where-Object Name -Match $pattern
}

function Remove-ConversionStage([string]$stage) {
    if ($stage -and [IO.Path]::GetFileName($stage) -match '^\.animation-tools-[a-f0-9]{32}$' -and [IO.Directory]::Exists($stage)) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}

function Publish-Conversion($job) {
    if ($job.Mode -ne 'frames' -and $job.Outputs.Count -eq 1) {
        if (-not [IO.File]::Exists($job.StagedTarget)) { throw 'FFmpeg did not create an output file.' }
        if ($job.Overwrite -and [IO.File]::Exists($job.Target)) {
            [IO.File]::Replace($job.StagedTarget, $job.Target, [NullString]::Value)
        } else {
            [IO.File]::Move($job.StagedTarget, $job.Target)
        }
        return
    }

    $files = if ($job.Mode -eq 'frames') {
        @(Get-FrameOutputs $job.Stage $job.Target | ForEach-Object {
            @{ Staged = $_.FullName; Target = (Join-Path $job.TargetDir $_.Name) }
        })
    } else { $job.Outputs }
    if (-not $files.Count) { throw 'FFmpeg did not export any files.' }
    foreach ($file in $files) {
        if (-not [IO.File]::Exists($file.Staged)) { throw "FFmpeg did not create $($file.Target)." }
    }
    $originals = @()
    $published = @()
    $backup = Join-Path $job.Stage 'previous-outputs'
    [void][IO.Directory]::CreateDirectory($backup)
    try {
        foreach ($original in $job.Existing) {
            if (-not [IO.File]::Exists($original)) { continue }
            $saved = Join-Path $backup ([IO.Path]::GetFileName($original))
            [IO.File]::Move($original, $saved)
            $originals += @{ Source = $saved; Destination = $original }
        }
        foreach ($file in $files) {
            [IO.File]::Move($file.Staged, $file.Target)
            $published += @{ Source = $file.Target; Destination = $file.Staged }
        }
    } catch {
        $publishError = $_.Exception.Message
        try {
            foreach ($move in $published) { [IO.File]::Move($move.Source, $move.Destination) }
            foreach ($move in $originals) { [IO.File]::Move($move.Source, $move.Destination) }
        } catch {
            $job.KeepStage = $true
            throw "Could not publish the output files: $publishError Original files that could not be restored are in $backup."
        }
        throw "Could not publish the output files: $publishError"
    }
}

function Confirm-ReplaceOutput([string]$message) {
    return ([Windows.Forms.MessageBox]::Show($form, $message, 'Output already exists',
        'YesNo', 'Warning', 'Button2') -eq 'Yes')
}

function Assert-OutputFilename([string]$target) {
    $filename = [IO.Path]::GetFileName($target)
    if (-not $filename -or [IO.Directory]::Exists($target)) {
        throw 'The output path needs a filename, not just a folder.'
    }
    if ($filename.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $filename -match '[. ]$' -or
        $filename -match '^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³]) *(?:\.|$)') {
        throw "Windows cannot use this output filename: $filename"
    }
}

function Get-FFmpegProcessArguments($arguments) {
    @('-hide_banner','-nostdin','-nostats','-loglevel','error','-n') + $arguments
}

function New-ConversionProcessInfo($arguments) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $ffmpeg
    $info.WorkingDirectory = $scriptDir
    $info.Arguments = ((Get-FFmpegProcessArguments $arguments) |
        ForEach-Object { Quote-Argument $_ }) -join ' '
    if ($info.Arguments.Length + $info.FileName.Length -gt 32000) {
        throw 'The paths and filter settings exceed the Windows command line limit. Try shorter paths or use fewer images per grid.'
    }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardError = $true
    return $info
}

function Start-QueuedConversion($job) {
    $output = $job.Outputs[$job.Index]
    $process = [Diagnostics.Process]::Start($output.Info)
    try { $job.Stderr = $process.StandardError.ReadToEndAsync() }
    catch {
        if (-not $process.HasExited) { $process.Kill() }
        $process.Dispose()
        throw
    }
    $job.Process = $process
    $status.Text = if ($job.Outputs.Count -gt 1) {
        "Processing grid $($job.Index + 1) of $($job.Outputs.Count)..."
    } else { 'FFmpeg is processing...' }
    $container.Enabled = $false
    $timer.Start()
}

function Start-Conversion($panel, [bool]$overwriteWithoutPrompt = $false) {
    if ($job.Process) { return }
    $outputLocks = @()
    $stage = $null
    try {
        if (-not [IO.File]::Exists($ffmpeg)) { throw "ffmpeg.exe was not found in the script folder: $scriptDir" }
        $source = Get-FullPath $panel.Source.Text
        $target = Get-FullPath $panel.Target.Text
        if ($panel.Mode -eq 'grid') {
            if (-not [IO.Directory]::Exists($source)) { throw 'Select an existing folder of GIF, PNG or JPEG files.' }
        } else {
            if (-not [IO.File]::Exists($source)) { throw 'Select an existing input file.' }
            $extension = [IO.Path]::GetExtension($source)
            if ($panel.Mode -eq 'gif' -and $extension -ne '.gif') { throw 'Select a GIF file.' }
            if ($panel.Mode -eq 'telegram' -and $extension -ne '.png') { throw 'Select a numbered PNG.' }
        }
        Assert-OutputFilename $target
        if (-not [IO.Path]::GetExtension($target)) { $target += $panel.Extension }
        if ([IO.Path]::GetExtension($target) -ne $panel.Extension) { throw "The output file must have the extension $($panel.Extension)." }
        $targetDir = [IO.Path]::GetDirectoryName($target)

        $stagePath = Join-Path $targetDir ('.animation-tools-' + [Guid]::NewGuid().ToString('N'))
        $numbered = $panel.Mode -eq 'grid' -and $panel.Settings.SplitIntoGrids.Checked
        if ($panel.Mode -eq 'grid') {
            $batches = @(Get-GridBatches $panel $source $target)
            $sharedMatch = $null
            if ($panel.Extension -eq '.gif' -and !$individualGif.Checked) {
                $sharedMatch = Get-BatchPaletteMatch $source @($batches | ForEach-Object { $_.Names }) $batchSession.Shared.Background
            }
        }
        $outputs = if ($numbered) {
            if (-not $batches.Count) { throw 'No images are selected. Add GIF, PNG or JPEG files or change the selection.' }
            $included = @($batches | Where-Object { $_.Options.Export }).Count
            if (!$included) { throw 'Select at least one grid for export in "All grids" next to the preview.' }
            $sequence = 0
            for ($index = 0; $index -lt $batches.Count; $index++) {
                if (!$batches[$index].Options.Export) { continue }
                $sequence++
                $filename = if ($keepGridNumbers.Checked) { Get-NumberedGridFilename $target ($index + 1) $batches.Count }
                            else { Get-NumberedGridFilename $target $sequence $included }
                $final = Join-Path $targetDir $filename
                Assert-OutputFilename $final
                $staged = Join-Path $stagePath $filename
                $options = if (!$individualGif.Checked) { $batchSession.Shared } else { $batches[$index].Options }
                $arguments = @(Get-Arguments $panel $source $staged $target $batches[$index].Names $options $sharedMatch -gridSlots $batches[$index].Slots)
                @{ Staged = $staged; Target = $final; Info = (New-ConversionProcessInfo $arguments) }
            }
        } else {
            $staged = Join-Path $stagePath ([IO.Path]::GetFileName($target))
            if ($panel.Mode -eq 'grid' -and $batches.Count) {
                $options = if (!$individualGif.Checked) { $batchSession.Shared } else { $batches[0].Options }
                $arguments = @(Get-Arguments $panel $source $staged $target $batches[0].Names $options $sharedMatch -gridSlots $batches[0].Slots)
            } else { $arguments = @(Get-Arguments $panel $source $staged $target) }
            @{ Staged = $staged; Target = $target; Info = (New-ConversionProcessInfo $arguments) }
        }
        $outputs = @($outputs)
        if (-not [IO.Directory]::Exists($targetDir)) {
            if (-not (Confirm-CreateOutputFolder $targetDir)) { return }
            [void][IO.Directory]::CreateDirectory($targetDir)
        }
        foreach ($output in $outputs) { $outputLocks += Enter-OutputLock $output.Target }
        $existing = @()
        if ($panel.Mode -eq 'frames') {
            $existing = @(Get-FrameOutputs $targetDir $target | Select-Object -ExpandProperty FullName)
        } else {
            $existing = @($outputs | ForEach-Object Target | Where-Object { [IO.File]::Exists($_) })
        }
        if ($existing -contains $source) { throw 'Choose a different output name to preserve the input file.' }
        if ($existing.Count -and -not $overwriteWithoutPrompt) {
            $message = if ($panel.Mode -eq 'frames') {
                "Replace the $($existing.Count) existing numbered PNG files for this basename? Older frames will be removed once the new sequence is ready."
            } elseif ($numbered) {
                "Replace $($existing.Count) existing numbered grid file(s) after conversion succeeds?"
            } else { "Replace the existing output file after conversion succeeds?" }
            $message += [Environment]::NewLine + [Environment]::NewLine + $target
            if (-not (Confirm-ReplaceOutput $message)) { return }
        }
        [void][IO.Directory]::CreateDirectory($stagePath)
        $stage = $stagePath
        $job.OutputLocks = $outputLocks
        $job.Outputs = $outputs
        $job.Index = 0
        $job.Mode = $panel.Mode
        $job.Stage = $stage
        $job.StagedTarget = $outputs[0].Staged
        $job.Target = $outputs[0].Target
        $job.TargetDir = $targetDir
        $job.Overwrite = $existing.Count -gt 0
        $job.Existing = $existing
        $job.KeepStage = $false
        $job.Cancelled = $false
        Start-QueuedConversion $job
        $outputLocks = @()
        $stage = $null
    } catch {
        [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not start conversion', 'OK', 'Warning')
    } finally {
        try {
            if ($stage) { Remove-ConversionStage $stage }
        } finally {
            foreach ($lock in $outputLocks) {
                $lock.ReleaseMutex()
                $lock.Dispose()
            }
        }
    }
}

function Open-ToolWindow([string]$mode, [string]$source, $owner) {
    $startup = '$source=[IO.File]::ReadAllText($env:ANIM_GUI_SCRIPT); try { & ([scriptblock]::Create(($source -split ''(?m)^# POWERSHELL\r?$'',2)[1])) } catch { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,''Animation Tools'') }'
    try {
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $info.Arguments = '-NoLogo -NoProfile -STA -Command ' + (Quote-Argument $startup)
        $info.WorkingDirectory = $scriptDir
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.EnvironmentVariables['ANIM_GUI_MODE'] = $mode
        $info.EnvironmentVariables['ANIM_GUI_DROP'] = $source

        $process = [Diagnostics.Process]::Start($info)

        $process.Dispose()
    } catch {
        [void][Windows.Forms.MessageBox]::Show($owner, $_.Exception.Message, 'Could not open tool', 'OK', 'Error')
    }
}

function Show-DemoReel {
    if ($demoReelWindow -and !$demoReelWindow.IsDisposed) {
        $demoReelWindow.Activate()
        return
    }
    $folder = if ($grid.Source.Text.Trim()) { Get-FullPath $grid.Source.Text }
    if (![IO.File]::Exists($ffmpeg)) { throw 'Place ffmpeg.exe beside animation_tools.bat.' }
    $target = if ($grid.Target.Text.Trim()) { Get-FullPath $grid.Target.Text } else { Join-Path $scriptDir 'demo-reel.mp4' }
    $names = if ($folder -and [IO.Directory]::Exists($folder)) { @(Get-GridSelectedNames $grid $folder $target ([int]::MaxValue)) }
    $padding = Get-Integer $grid.Settings.Padding 'Padding' 0 16383
    $forceNumerator = 0
    $forceDenominator = 1
    if (!$grid.Settings.Detect.Checked) {
        $rates = Get-GridFrameRates $grid.Settings '.mp4'
        $forceNumerator = if ($rates.Numerator) { $rates.Numerator } else { [int]$rates.Source }
        if ($rates.Denominator) { $forceDenominator = $rates.Denominator }
    }
    if (-not ('AnimationTools.ReelWindow' -as [type])) {
        $reelSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Numerics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace AnimationTools
{
    public sealed class ReelInput
    {
        public readonly string Path;
        public readonly int[] Delays;
        public readonly int FpsNumerator, FpsDenominator;
        public readonly Color? Background;

        public ReelInput(string path, int[] delays, int numerator, int denominator, string background)
        {
            Path = path;
            Delays = delays ?? new int[0];
            FpsNumerator = numerator;
            FpsDenominator = denominator;
            if (!String.IsNullOrEmpty(background)) Background = ColorTranslator.FromHtml("#" + background);
        }
    }



    public sealed class ReelStrip
    {
        public float X { get; set; }
        public float Y { get; set; }
        public float Height { get; set; }
        public float Angle { get; set; }
        public float FrameOffset { get; set; }
        public bool FrameBehind { get; set; }
        public ReelStrip Copy() { return (ReelStrip)MemberwiseClone(); }
    }

    public sealed class ReelLayout
    {
        public ReelStrip Lower { get; set; }
        public ReelStrip Upper { get; set; }
        public float MainX { get; set; }
        public float MainY { get; set; }
        public float MainHeight { get; set; }
        public float UpperMainHeight { get; set; }
        public float MainAngle { get; set; }
        public float UpperMainAngle { get; set; }
        public bool LinkStrips { get; set; }
        public bool LinkFrames { get; set; }
        public bool SeparateMains { get; set; }
        public float? UpperMainX { get; set; }
        public float? UpperMainY { get; set; }
        public string[] LayerOrder { get; set; }
        public float MainPositionX(bool upper) { return !upper ? MainX : SeparateMains && UpperMainX.HasValue ? UpperMainX.Value : 100-MainX; }
        public float MainPositionY(bool upper) { return !upper ? MainY : SeparateMains && UpperMainY.HasValue ? UpperMainY.Value : 100-MainY; }

        public string[] OrderedLayers(string template)
        {
            var layers = new List<string> { "Image backdrop" };
            if (template == "Double filmstrip")
            {
                layers.Add("Upper Main"); layers.Add("Lower Main");
                AddStripLayers(layers,"Upper Strip","Upper Frame",Upper);
                AddStripLayers(layers,"Lower Strip","Lower Frame",Lower);
            }
            else if (template == "Diagonal wall")
            {
                AddStripLayers(layers,"Wall","Frame",Lower);
                layers.Add("Corner vignette"); layers.Add("Main");
            }
            else
            {
                layers.Add("Main");
                AddStripLayers(layers,"Strip","Frame",Lower);
            }
            if (LayerOrder == null) return layers.ToArray();
            return LayerOrder.Where(layers.Contains).Concat(layers).Distinct().ToArray();
        }

        private static void AddStripLayers(List<string> layers, string strip, string frame, ReelStrip geometry)
        {
            if (geometry.FrameBehind) { layers.Add(frame); layers.Add(strip); }
            else { layers.Add(strip); layers.Add(frame); }
        }

        public ReelLayout Copy()
        {
            var copy = (ReelLayout)MemberwiseClone();
            copy.Lower = Lower == null ? null : Lower.Copy();
            copy.Upper = Upper == null ? null : Upper.Copy();
            copy.LayerOrder = LayerOrder == null ? null : (string[])LayerOrder.Clone();
            return copy;
        }

        public static ReelLayout For(ReelSettings options)
        {
            var config = options.Production;
            if (config.Layout != null && config.Layout.Lower != null && config.Layout.Upper != null) return config.Layout;
            float stripHeight = (options.Dividers[4] - options.Dividers[3]) * 100;
            var layout = new ReelLayout {
                Lower = new ReelStrip { X = 50, Y = (options.Dividers[3] + options.Dividers[4]) * 50,
                    Angle = config.Angle, Height = stripHeight },
                Upper = new ReelStrip { X = 50, Y = config.UpperStrip, Angle = config.Angle, Height = stripHeight },
                MainX = 50, MainY = (options.Dividers[0] + options.Dividers[2]) * 50,
                MainHeight = (options.Dividers[2] - options.Dividers[0]) * 100
            };
            if (config.Template == "Double filmstrip")
            {
                layout.Lower.Y = config.LowerStrip;
                layout.MainX = 75;
                layout.MainY = config.MainY + config.MainScale / 2f;
                layout.MainHeight = config.MainScale;
            }
            if (config.Template == "Diagonal wall")
            {
                layout.Lower.X = config.FrameX;
                layout.Lower.Y = config.FrameY;
                layout.MainX = config.MainX;
                layout.MainY = config.MainY;
                layout.MainHeight = config.MainScale;
            }
            return layout;
        }
    }

    internal sealed class ReelPreviewSwitch : CheckBox
    {
        public ReelPreviewSwitch()
        {
            AutoSize = false; Size = new Size(45, 24);
            FlatStyle = FlatStyle.Flat;
            AccessibleName = "Show Result";
            Cursor = Cursors.Hand;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
            CheckedChanged += (sender, e) => Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.Clear(Parent == null ? SystemColors.Control : Parent.BackColor);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            int y = (Height - 18) / 2;
            using (var shape = new GraphicsPath())
            {
                shape.AddArc(2, y, 18, 18, 90, 180);
                shape.AddArc(Width-20, y, 18, 18, 270, 180);
                shape.CloseFigure();
                using (var fill = new SolidBrush(Checked ? SystemColors.Highlight : SystemColors.ControlDarkDark))
                    e.Graphics.FillPath(fill, shape);
            }
            e.Graphics.FillEllipse(Brushes.White, Checked ? Width-18 : 4, y+2, 14, 14);
            if (Focused) ControlPaint.DrawFocusRectangle(e.Graphics, ClientRectangle);
        }
    }

    public sealed class ReelTextRun
    {
        public int Length { get; set; }
        public string Font { get; set; }
        public float Size { get; set; }
        public FontStyle Style { get; set; }
        public int Color { get; set; }

        internal bool SameStyle(ReelTextRun other)
        {
            return Font == other.Font && Size == other.Size && Style == other.Style && Color == other.Color;
        }
    }

    public sealed class ReelElement
    {
        [System.ComponentModel.ReadOnly(true)]
        public string Kind { get; set; }
        [System.ComponentModel.Browsable(false)]
        public string ImageName { get; set; }
        [System.ComponentModel.DisplayName("Center X (%)")]
        public float X { get; set; }
        [System.ComponentModel.DisplayName("Center Y (%)")]
        public float Y { get; set; }
        [System.ComponentModel.DisplayName("Width (%)")]
        public float Width { get; set; }
        [System.ComponentModel.DisplayName("Height (%)")]
        public float Height { get; set; }
        [System.ComponentModel.DisplayName("Rotation (degrees)")]
        public float Rotation { get; set; }
        [System.ComponentModel.DisplayName("Tilt (degrees)")]
        public float Tilt { get; set; }
        // Retained for layouts saved before corner distortion was added.
        public float Perspective { get; set; }
        public float[] Corners { get; set; }
        public string Id { get; set; }
        [System.ComponentModel.DisplayName("Grid columns")]
        public int Columns { get; set; }
        public bool LockGridProportions { get; set; }
        public bool PaginateGrid { get; set; }
        internal bool LimitsGridInputs { get { return Kind == "Jumping grid" && !PaginateGrid; } }
        internal int GridCapacity { get { return Math.Max(1, Math.Min(64, Columns)) * Math.Max(1, Math.Min(64, Rows)); } }
        internal bool HasLockedGridShape { get { return Kind == "Jumping grid" && LockGridProportions; } }
        internal float GridRatio { get { return Math.Max(1, Math.Min(64, Columns)) / (float)Math.Max(1, Math.Min(64, Rows)); } }
        [System.ComponentModel.DisplayName("Frame behind images")]
        public bool FrameBehind { get; set; }
        [System.ComponentModel.DisplayName("Reverse strip direction")]
        public bool Reverse { get; set; }
        public bool ReverseOrder { get; set; }
        public int Rows { get; set; }
        public float Speed { get; set; }
        public float Opacity { get; set; }
        public string Group { get; set; }
        public string Caption { get; set; }
        public ReelTextRun[] TextRuns { get; set; }
        public int OutlineColor { get; set; }
        public float OutlineWidth { get; set; }
        public string FontName { get; set; }
        public float FontSize { get; set; }
        public bool Bold { get; set; }
        public bool Italic { get; set; }
        public bool Underline { get; set; }
        public bool Strikeout { get; set; }
        public string TextAlignment { get; set; }
        public int Color { get; set; }
        public ReelTransition MainTransition { get; set; }

        public ReelElement()
        {
            Kind = "Moving strip";
            X = Y = 50;
            Width = 75;
            Height = 35;
            Columns = 4; Rows = 2;
            LockGridProportions = PaginateGrid = true;
            Speed = Opacity = 100;
            Caption = "Caption";
            OutlineColor = System.Drawing.Color.Black.ToArgb();
            FontName = "Segoe UI"; FontSize = 55; Bold = true; TextAlignment = "Center";
            Color = System.Drawing.Color.White.ToArgb();
        }

        public ReelElement Copy()
        {
            var copy = (ReelElement)MemberwiseClone();
            copy.Opacity = Math.Max(0, Math.Min(100, Opacity));
            if (MainTransition != null) copy.MainTransition = MainTransition.Copy();
            if (Corners != null) copy.Corners = (float[])Corners.Clone();
            if (TextRuns != null) copy.TextRuns = TextRuns.Select(run => new ReelTextRun
                { Length = run.Length, Font = run.Font, Size = run.Size, Style = run.Style, Color = run.Color }).ToArray();
            return copy;
        }

        internal ReelTextRun BaseTextStyle()
        {
            FontStyle style = FontStyle.Regular;
            if (Bold) style |= FontStyle.Bold;
            if (Italic) style |= FontStyle.Italic;
            if (Underline) style |= FontStyle.Underline;
            if (Strikeout) style |= FontStyle.Strikeout;
            return new ReelTextRun { Font = FontName, Size = FontSize, Style = style, Color = Color };
        }

        internal void SetBaseTextStyle(ReelTextRun style)
        {
            FontName = style.Font; FontSize = style.Size; Color = style.Color;
            Bold = (style.Style & FontStyle.Bold) != 0; Italic = (style.Style & FontStyle.Italic) != 0;
            Underline = (style.Style & FontStyle.Underline) != 0; Strikeout = (style.Style & FontStyle.Strikeout) != 0;
        }

        public static bool HasMain(string kind)
        {
            return kind == "Moving strip with main" || kind == "Moving strip with jumping frame" ||
                kind == "Jumping strip" || kind == "Jumping grid" || kind == "Jumping list";
        }

        public static IEnumerable<ReelElement> SplitPair(ReelElement strip, string group)
        {
            var main = strip.Copy();
            main.Kind = "Main";
            main.Group = strip.Group = group;
            main.Id = group + "-main";
            if (String.IsNullOrEmpty(strip.Id)) strip.Id = group + "-strip";
            float offset = strip.Height * .19f;
            main.Y -= offset;
            main.Height *= .62f;
            strip.Y += strip.Height * .31f;
            strip.Height *= .38f;
            if (strip.Kind == "Moving strip with main") strip.Kind = "Moving strip";
            yield return strip;
            yield return main;
        }

        public static ReelElement[] CopyScene(ReelElement[] scene)
        {
            if (scene == null) return null;
            var copy = new List<ReelElement>();
            for (int i = 0; i < scene.Length; i++)
            {
                if (scene[i] == null) continue;
                var layer = scene[i].Copy();
                if (String.IsNullOrEmpty(layer.Id)) layer.Id = "layer-" + i;
                if (String.IsNullOrEmpty(layer.Group) && HasMain(layer.Kind))
                    copy.AddRange(SplitPair(layer, "legacy-" + i));
                else copy.Add(layer);
            }
            return copy.ToArray();
        }
        public override string ToString() { return Kind == "Image" && !String.IsNullOrEmpty(ImageName) ? Kind + ": " + ImageName : Kind; }
    }

    public sealed class ReelTransition
    {
        public string Effect { get; set; }
        public int Length { get; set; }
        public string Glitch { get; set; }
        public float Angle { get; set; }
        public int Color { get; set; }

        public ReelTransition Copy() { return (ReelTransition)MemberwiseClone(); }
    }

    public sealed class ReelProduction
    {
        public string Template { get; set; }
        public string GlowTarget { get; set; }
        public string Codec { get; set; }
        public string Compression { get; set; }
        public int Crf { get; set; }
        public int Bitrate { get; set; }
        public string AudioPath { get; set; }
        public string AudioTiming { get; set; }
        public string Transition { get; set; }
        public int TransitionMs { get; set; }
        public bool Backdrop { get; set; }
        public string BackdropSource { get; set; }
        public bool RandomBackdropPosition { get; set; }
        public bool RandomBackdropSize { get; set; }
        public int BackdropVariation { get; set; }
        public bool BackdropTransition { get; set; }
        public string GlitchTransition { get; set; }
        public float LaserAngle { get; set; }
        public ReelTransition LowerMainTransition { get; set; }
        public ReelTransition UpperMainTransition { get; set; }
        public int LaserColor { get; set; }
        public string VignetteCorner { get; set; }
        public int VignetteReach { get; set; }
        public int VignetteColor { get; set; }
        public int WallOpacity { get; set; }
        public int RowStagger { get; set; }
        public string HardwareEncoder { get; set; }
        public bool GpuRendering { get; set; }
        public ReelLayout Layout { get; set; }
        public ReelElement[] Scene { get; set; }
        public string RevolutionLayer { get; set; }
        public string PerfectLoopLayer { get; set; }
        public int BackdropX { get; set; }
        public int BackdropY { get; set; }
        public int BackdropScale { get; set; }
        public int BackdropOpacity { get; set; }
        public int Angle { get; set; }
        public int UpperStrip { get; set; }
        public int LowerStrip { get; set; }
        public int FrameX { get; set; }
        public int FrameY { get; set; }
        public int MainX { get; set; }
        public int MainY { get; set; }
        public int MainScale { get; set; }
        public int Vignette { get; set; }
        public bool Social { get; set; }
        public bool Premium { get; set; }
        public string Platform { get; set; }
        public string[] Media { get; set; }
        public bool SourceSize { get; set; }
        public bool LockAspect { get; set; }
        public int CustomWidth { get; set; }
        public int CustomHeight { get; set; }
        public string Resize { get; set; }

        public ReelProduction()
        {
            Template = "Filmstrip"; Codec = "Default"; Compression = "Lossless"; Crf = 28; Bitrate = 1000;
            AudioTiming = "Match video - repeat audio"; Transition = "Cut"; TransitionMs = 250;
            BackdropX = BackdropY = 50; BackdropScale = 85; BackdropOpacity = 23;
            BackdropVariation = 30; BackdropTransition = true;
            GlitchTransition = "Block scramble"; LaserColor = Color.Cyan.ToArgb();
            VignetteReach = 52; VignetteColor = Color.Black.ToArgb();
            WallOpacity = 100; RowStagger = 33; HardwareEncoder = "Auto GPU"; GpuRendering = true;
            UpperStrip = 18; LowerStrip = 80; FrameX = 32; FrameY = 30; MainX = 72; MainY = 69; MainScale = 52; Vignette = 65;
            Platform = "Instagram Reels"; Media = new string[0]; SourceSize = LockAspect = true;
            CustomWidth = 1920; CustomHeight = 1080; Resize = "Fill (crop)";
        }

        internal IEnumerable<ReelElement> ImageLayers()
        {
            return (Scene ?? new ReelElement[0]).Reverse().Where(ReelPlan.SupportsGlow);
        }

        public ReelTransition DefaultTransition()
        {
            return new ReelTransition { Effect = Transition, Length = TransitionMs, Glitch = GlitchTransition, Angle = LaserAngle, Color = LaserColor };
        }

        public void SetDefaultTransition(ReelTransition value)
        {
            Transition = value.Effect; TransitionMs = value.Length; GlitchTransition = value.Glitch;
            LaserAngle = value.Angle; LaserColor = value.Color;
        }

        public ReelProduction Copy()
        {
            var copy = (ReelProduction)MemberwiseClone();
            copy.BackdropOpacity = Math.Max(0, Math.Min(100, BackdropOpacity));
            if (Layout != null) copy.Layout = Layout.Copy();
            if (LowerMainTransition != null) copy.LowerMainTransition = LowerMainTransition.Copy();
            if (UpperMainTransition != null) copy.UpperMainTransition = UpperMainTransition.Copy();
            copy.Scene = ReelElement.CopyScene(Scene);
            return copy;
        }
    }

    public sealed class ReelSettings
    {
        public int Fps, Height, Speed, Gap, Loops, Seconds, OutputWidth;
        public ReelProduction Production = new ReelProduction();
        public string[][] ClipFrames;
        public long AudioFrames, ExportLimit;
        public ReelSocialPreset SocialPreset;
        public string Format, Duration, BackgroundMode, BackgroundPath, OverlayPath;
        public Color BackgroundColor, FrameColor;
        public bool ShowFrame, Glow;
        public int FrameScale = 100, GlowIntensity, GlowRadius, CloneFrames, SpeedSlider;
        public double SpeedValue;
        public string SpeedMode, GlowStyle;
        public ReelFilterSpec[] Filters = new ReelFilterSpec[0];
        internal Dictionary<string, Image> EditorImages;
        public bool HasAlpha
        {
            get { return Format == "WebM" && (BackgroundMode == "Transparent" || Filters.Any(filter => filter.CutsBorder)); }
        }
        public const int LayoutUnits = 2160;

        public static int LayoutPosition(float fraction) { return (int)Math.Round(fraction * LayoutUnits); }
        public static float LayoutFraction(int position) { return (float)position / LayoutUnits; }
        public Color GlowColor;
        public float[] Dividers;
        public int Width { get { return OutputWidth > 0 ? OutputWidth : Height * 16 / 9; } }
        public ReelSettings Copy() { return (ReelSettings)MemberwiseClone(); }
    }

    public sealed class ReelAsset : IDisposable
    {
        private readonly FileStream stream;
        private readonly Image image;
        private readonly string[] sequence;
        private readonly long[] ends;
        private readonly long ticksPerFrame, timeDivisor;
        private int current = -1;
        private Image videoFrame;
        public readonly long Period;
        public readonly double CycleSeconds = 1;
        public int FrameIndex { get { return current; } }
        public readonly Size Size;

        public ReelAsset(ReelInput input, int fps)
        {
            stream = File.Open(input.Path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
            try
            {
                image = Image.FromStream(stream);
                Size = image.Size;
                Period = 1;
                if (image.RawFormat.Guid != ImageFormat.Gif.Guid) return;
                int count = image.GetFrameCount(FrameDimension.Time);
                if (count < 2) return;
                ends = new long[count];
                ticksPerFrame = input.FpsNumerator > 0 ? input.FpsNumerator : 100;
                timeDivisor = fps * (input.FpsNumerator > 0 ? (long)input.FpsDenominator : 1);
                byte[] gifDelays = null;
                if (input.Delays.Length == 0 && input.FpsNumerator <= 0 && image.PropertyIdList.Contains(0x5100))
                    gifDelays = image.GetPropertyItem(0x5100).Value;
                long sum = 0;
                for (int i = 0; i < count; i++)
                {
                    int delay = 1;
                    if (input.FpsNumerator <= 0)
                    {
                        delay = i < input.Delays.Length ? input.Delays[i] :
                            gifDelays != null && gifDelays.Length / 4 > i ? BitConverter.ToInt32(gifDelays, 4 * i) : 10;
                        if (delay < 1) delay = 10;
                    }
                    sum = checked(sum + delay * timeDivisor);
                    ends[i] = sum;
                }
                Period = sum / (long)BigInteger.GreatestCommonDivisor(sum, ticksPerFrame);
                CycleSeconds = sum / ((double)ticksPerFrame * fps);
            }
            catch
            {
                if (image != null) image.Dispose();
                stream.Dispose();
                throw;
            }
        }

        public ReelAsset(string[] frames)
        {
            if (frames.Length == 0) throw new InvalidDataException("The selected video has no decodable frames.");
            sequence = frames;
            Period = frames.Length;
            using (var first = Image.FromFile(frames[0])) Size = first.Size;
        }

        public Image Frame(long index)
        {
            if (sequence != null)
            {
                int frame = (int)(index % Period);
                if (frame != current)
                {
                    var next = Image.FromFile(sequence[frame]);
                    if (videoFrame != null) videoFrame.Dispose();
                    videoFrame = next;
                    current = frame;
                }
                return videoFrame;
            }
            if (ends != null)
            {
                long phase = (long)(((BigInteger)(index % Period) * ticksPerFrame) % ends[ends.Length - 1]);
                int frame = Array.BinarySearch(ends, phase + 1);
                if (frame < 0) frame = ~frame;
                if (frame != current)
                {
                    image.SelectActiveFrame(FrameDimension.Time, frame);
                    current = frame;
                }
            }
            return image;
        }

        public void Dispose()
        {
            if (videoFrame != null) videoFrame.Dispose();
            if (image != null) image.Dispose();
            if (stream != null) stream.Dispose();
        }
    }


    internal static class ReelGlow
    {
        public static Bitmap Make(Image source, int width, int height, int radius, int intensity, Color color,
            string style, int visibleReach, out int margin)
        {
            // The halo cannot be visible beyond the canvas. Bound its buffer, while retaining the requested falloff.
            int visibleRadius = Math.Min(radius, visibleReach);
            double scale = Math.Min(1.0, 384.0 / (Math.Max(width, height) + 2.0 * visibleRadius));
            int w = Math.Max(1, (int)Math.Round(width * scale)), h = Math.Max(1, (int)Math.Round(height * scale));
            int sampledRadius = Math.Max(1, (int)Math.Round(radius * scale));
            int blur = Math.Max(1, sampledRadius / 2);
            bool soft = String.IsNullOrEmpty(style) || style == "Soft blur";
            bool mixed = style != null && style.EndsWith(" + blur", StringComparison.Ordinal);
            int pad = Math.Max(2, (int)Math.Ceiling(visibleRadius * scale));
            margin = (int)Math.Ceiling(pad / scale);
            int cols = w + pad * 2, rows = h + pad * 2;
            var bitmap = new Bitmap(cols, rows, PixelFormat.Format32bppArgb);
            try
            {
                using (var graphics = Graphics.FromImage(bitmap))
                    graphics.DrawImage(source, new Rectangle(pad, pad, w, h));
                var bits = bitmap.LockBits(new Rectangle(0, 0, cols, rows), ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
                try
                {
                    var pixels = new int[cols * rows];
                    Marshal.Copy(bits.Scan0, pixels, 0, pixels.Length);
                    var alpha = new int[pixels.Length];
                    var work = new int[pixels.Length];
                    for (int i = 0; i < pixels.Length; i++) alpha[i] = (int)((uint)pixels[i] >> 24);
                    int[] outline = mixed ? (int[])alpha.Clone() : alpha;
                    if (soft || mixed)
                    {
                        for (int pass = 0; pass < 2; pass++)
                        {
                            Blur(alpha, work, rows, cols, cols, 1, blur);
                            Blur(work, alpha, cols, rows, 1, cols, blur);
                        }
                    }
                    if (!soft)
                        Outline(outline, work, cols, rows, sampledRadius, style.StartsWith("Rounded", StringComparison.Ordinal));
                    if (mixed)
                    {
                        for (int i = 0; i < alpha.Length; i++)
                            alpha[i] = (outline[i] * 2 + alpha[i] * 3) / 5;
                    }
                    int rgb = color.ToArgb() & 0x00ffffff;
                    for (int i = 0; i < pixels.Length; i++) pixels[i] = ((int)Math.Min(255, (long)alpha[i] * intensity / 100) << 24) | rgb;
                    Marshal.Copy(pixels, 0, bits.Scan0, pixels.Length);
                }
                finally { bitmap.UnlockBits(bits); }
                return bitmap;
            }
            catch { bitmap.Dispose(); throw; }
        }

        private static void Outline(int[] alpha, int[] distance, int cols, int rows, int radius, bool rounded)
        {
            // A square-distance halo keeps the same falloff at a square image's sides and corners.
            // A higher diagonal cost creates rounded contours around the same alpha mask.
            int step = 3, diagonal = rounded ? 4 : step;
            long cutoff = (radius + 1L) * step;
            int peak = alpha.Max();
            if (peak == 0) return;
            int threshold = Math.Max(1, peak / 8);
            int far = (int)Math.Min(cutoff, (cols + rows) * 4L);
            for (int i = 0; i < alpha.Length; i++) distance[i] = alpha[i] >= threshold ? 0 : far;
            for (int y = 0; y < rows; y++)
                for (int x = 0; x < cols; x++)
                    UpdateDistance(distance, x, y, cols, rows, 1, step, diagonal);
            for (int y = rows - 1; y >= 0; y--)
                for (int x = cols - 1; x >= 0; x--)
                    UpdateDistance(distance, x, y, cols, rows, -1, step, diagonal);
            for (int i = 0; i < alpha.Length; i++) alpha[i] = (int)((cutoff - distance[i]) * 255 / cutoff);
        }

        private static void UpdateDistance(int[] distance, int x, int y, int cols, int rows, int direction, int step, int diagonal)
        {
            int index = y * cols + x;
            int previousX = x - direction;
            int previousY = y - direction;
            if (previousX >= 0 && previousX < cols)
                distance[index] = Math.Min(distance[index], distance[y * cols + previousX] + step);
            if (previousY < 0 || previousY >= rows) return;
            int row = previousY * cols;
            distance[index] = Math.Min(distance[index], distance[row + x] + step);
            if (x > 0) distance[index] = Math.Min(distance[index], distance[row + x - 1] + diagonal);
            if (x + 1 < cols) distance[index] = Math.Min(distance[index], distance[row + x + 1] + diagonal);
        }

        internal static void Blur(int[] source, int[] result, int lines, int length, int lineStep, int step, int radius)
        {
            long divider = radius * 2L + 1;
            for (int line = 0; line < lines; line++)
            {
                int start = line * lineStep, sum = 0;
                for (int pos = 0; pos <= radius && pos < length; pos++) sum += source[start + pos * step];
                for (int pos = 0; pos < length; pos++)
                {
                    result[start + pos * step] = (int)(sum / divider);
                    int exit = pos - radius;
                    if (radius < length - pos - 1) sum += source[start + (pos + radius + 1) * step];
                    if (exit >= 0) sum -= source[start + exit * step];
                }
            }
        }
    }

    public sealed class ReelPlan : IDisposable
    {
        private readonly ReelSettings settings;
        private readonly ReelInput[] inputs;
        private readonly List<ReelAsset> items = new List<ReelAsset>();
        private readonly double[] centers;
        private readonly float[] widths;
        private readonly long[] clipEnds;
        private readonly double stripLength;
        private readonly ReelAsset background, overlay;
        private readonly ReelLayout layout;
        private readonly ReelElement[] scene;
        private readonly ReelElement backdropSource;
        private readonly string[] builtInLayers;
        private readonly Dictionary<string, ReelElement> linkedStrips = new Dictionary<string, ReelElement>();
        private readonly Dictionary<Tuple<int, int, int>, Tuple<int, Bitmap, int>> glowStamps =
            new Dictionary<Tuple<int, int, int>, Tuple<int, Bitmap, int>>();
        private Bitmap placeholderGlowSource;
        public readonly int Opening, FrameOpening;
        public readonly long StripFrames, MinimumStripFrames;
        public readonly BigInteger BasePeriod, AnimationPeriod, PerfectFrames, ContentFrames, FrameCount, PictureFrames, RevolutionFrames;
        public readonly long[] VisualPeriods;
        public int ItemCount { get { return widths.Length; } }
        internal bool GpuRendering { get { return settings.Production.GpuRendering; } }
        internal bool HasMediaBackdrop { get { return background != null; } }
        public long BackgroundPeriod { get { return background == null ? 1 : background.Period; } }
        public long OverlayPeriod { get { return overlay == null ? 1 : overlay.Period; } }

        public ReelPlan(ReelSettings options, ReelInput[] input, string[] decodedBackground, bool placeholders)
        {
            settings = options;
            layout = ReelLayout.For(options);
            builtInLayers = layout.OrderedLayers(options.Production.Template);
            scene = ReelElement.CopyScene(options.Production.Scene) ?? new ReelElement[0];
            if (IsCustomTemplate(options.Production.Template) && options.Production.Backdrop)
            {
                var candidates = scene.Reverse().Where(SupportsGlow);
                string target = options.Production.BackdropSource;
                backdropSource = String.IsNullOrEmpty(target)
                    ? candidates.FirstOrDefault(layer => layer.Kind == "Main" || layer.Kind == "Image carousel") ?? candidates.FirstOrDefault()
                    : candidates.FirstOrDefault(layer => layer.Id == target);
            }
            foreach (var layer in scene)
                if (layer.Kind != "Main" && !String.IsNullOrEmpty(layer.Group)) linkedStrips[layer.Group] = layer;
            inputs = IsClipTemplate(options.Production.Template) && !placeholders ?
                options.Production.Media.Select(path => new ReelInput(path, null, 0, 1, null)).ToArray() : input;
            try
            {
                if (!placeholders)
                {
                    for (int i = 0; i < inputs.Length; i++)
                    {
                        string[] clip = options.ClipFrames == null ? null : options.ClipFrames[i];
                        items.Add(clip == null ? new ReelAsset(inputs[i], options.Fps) : new ReelAsset(clip));
                    }
                    if (options.BackgroundMode == "Image" || options.BackgroundMode == "Video / Animation")
                        background = decodedBackground == null ? OpenDecoration(options.BackgroundPath, options.Fps) : new ReelAsset(decodedBackground);
                }
                if (options.ShowFrame && HasSelectionFrames(options.Production) && !String.IsNullOrEmpty(options.OverlayPath))
                {
                    try { overlay = OpenDecoration(options.OverlayPath, options.Fps); }
                    catch { if (!placeholders) throw; }
                }

                int count = placeholders ? 5 : items.Count;
                if (count == 0) throw new InvalidOperationException(options.Production.Template == "Custom Video Input" ?
                    "Choose at least one clip in Production settings." : "Select at least one input image in the Grid tool.");
                if (IsClipTemplate(options.Production.Template))
                {
                    clipEnds = new long[count];
                    long sum = 0;
                    for (int i = 0; i < count; i++)
                    {
                        long length = placeholders ? 24 : options.ClipFrames != null && options.ClipFrames[i] != null ?
                            items[i].Period : Math.Max(1, (long)Math.Round(items[i].CycleSeconds * options.Fps));
                        clipEnds[i] = sum += length;
                    }
                }
                centers = new double[count];
                widths = new float[count];
                Opening = Math.Max(1, (int)Math.Round(layout.Lower.Height * options.Height / 100.0,
                    MidpointRounding.AwayFromZero));
                FrameOpening = Math.Max(1, (int)Math.Round(Opening * (options.FrameScale / 100.0)));
                for (int i = 0; i < count; i++)
                {
                    Size size = placeholders ? new Size(1, 1) : items[i].Size;
                    widths[i] = Opening * Math.Min(1f, (float)size.Width / size.Height);
                    if (i > 0) centers[i] = centers[i - 1] + (widths[i - 1] + widths[i]) / 2 + options.Gap;
                }
                stripLength = centers[count - 1] + (widths[count - 1] + widths[0]) / 2 + options.Gap;
                int firstGif = placeholders ? -1 : Array.FindIndex(inputs, item =>
                    String.Equals(Path.GetExtension(item.Path), ".gif", StringComparison.OrdinalIgnoreCase));
                int reference = Math.Max(0, firstGif);
                double firstSpan = reference < count - 1 ? centers[reference + 1] - centers[reference] : stripLength - centers[reference];
                double minSpan = stripLength - centers[count - 1];
                for (int i = 1; i < count; i++) minSpan = Math.Min(minSpan, centers[i] - centers[i - 1]);
                MinimumStripFrames = (long)Math.Ceiling(stripLength / minSpan);
                double seconds = stripLength / Math.Max(1, options.Speed);
                if (options.SpeedMode == "First GIF loops" && clipEnds == null)
                    seconds = options.SpeedValue * (firstGif < 0 ? 1 : items[firstGif].CycleSeconds) * stripLength / firstSpan;
                if (options.SpeedMode == "Seconds per revolution") seconds = options.SpeedValue;
                if (options.SpeedMode == "Slow to fast") seconds = count * 8 * Math.Pow(1.0 / 64, options.SpeedSlider / 100.0);
                if (IsCustomTemplate(options.Production.Template)) seconds = count;
                StripFrames = Math.Max(1, (long)Math.Round(seconds * options.Fps, MidpointRounding.AwayFromZero));
                var visibleInputs = UsedInputIndices().Select(index => items[index]).ToArray();
                BigInteger inputPeriod = 1;
                foreach (var item in visibleInputs) inputPeriod = Lcm(inputPeriod, item.Period);
                long jointAudio = options.AudioFrames > 0 && options.Production.AudioTiming == "Perfect audio and video loop" ?
                    options.AudioFrames : 1;
                BigInteger stripPeriod = StripFrames;
                if (IsCustomTemplate(options.Production.Template))
                    stripPeriod = scene.Where(HasLayerTiming).Select(element => (BigInteger)LayerPeriod(element))
                        .Aggregate(BigInteger.One, Lcm);
                BasePeriod = Lcm(Lcm(stripPeriod, inputPeriod), jointAudio);
                AnimationPeriod = Lcm(Lcm(Lcm(inputPeriod, BackgroundPeriod), OverlayPeriod), jointAudio);
                VisualPeriods = visibleInputs.Select(item => item.Period).Concat(new[] { BackgroundPeriod, OverlayPeriod, jointAudio })
                    .Where(period => period > 1).Distinct().ToArray();
                if (clipEnds != null) StripFrames = clipEnds[clipEnds.Length - 1];
                var revolution = scene.FirstOrDefault(layer => HasLayerTiming(layer) && layer.Id == options.Production.RevolutionLayer);
                var loopLayer = scene.FirstOrDefault(layer => HasLayerTiming(layer) && layer.Id == options.Production.PerfectLoopLayer);
                PerfectFrames = loopLayer != null ? LayerPeriod(loopLayer) :
                    clipEnds == null ? Lcm(stripPeriod, AnimationPeriod) : Lcm(StripFrames, BackgroundPeriod);
                RevolutionFrames = revolution != null ? LayerPeriod(revolution) : clipEnds == null ? stripPeriod : StripFrames;
                PictureFrames = options.Duration == "Perfect loop" ? PerfectFrames :
                    options.Duration == "Full revolutions" ? RevolutionFrames * options.Loops : (BigInteger)options.Seconds * options.Fps;
                ContentFrames = PictureFrames;
                if (options.AudioFrames > 0)
                {
                    if (options.Production.AudioTiming == "Use full audio") ContentFrames = options.AudioFrames;
                    else if (options.Production.AudioTiming == "Perfect audio and video loop") ContentFrames = Lcm(Lcm(ContentFrames, PerfectFrames), options.AudioFrames);
                }
                FrameCount = ContentFrames + (options.Duration == "Seconds" || options.Production.AudioTiming == "Use full audio" ? 0 : options.CloneFrames);
                if (options.ExportLimit > 0) FrameCount = BigInteger.Min(FrameCount, options.ExportLimit);
            }
            catch { Dispose(); throw; }
        }

        public const string SandboxTemplate = "Create your own";
        public const string CustomPrefix = "Custom: ";
        public static bool IsCustomTemplate(string template)
        {
            return template == SandboxTemplate || (template ?? "").StartsWith(CustomPrefix, StringComparison.OrdinalIgnoreCase);
        }
        public static string TemplateTitle(string template)
        {
            return (template ?? "").StartsWith(CustomPrefix, StringComparison.OrdinalIgnoreCase)
                ? template.Substring(CustomPrefix.Length) : template;
        }

        public static bool IsClipTemplate(string template) { return template == "Custom Video Input" || template == "Grid"; }

        private static ReelAsset OpenDecoration(string path, int fps)
        {
            if (String.IsNullOrEmpty(path)) throw new InvalidOperationException("Choose a background file.");
            return new ReelAsset(new ReelInput(path, null, 0, 1, null), fps);
        }

        public static BigInteger Lcm(BigInteger left, BigInteger right)
        {
            return left / BigInteger.GreatestCommonDivisor(left, right) * right;
        }

        public int ActiveIndex(long frame)
        {
            double position = Position(frame);
            int current = Array.BinarySearch(centers, position);
            return current >= 0 ? current : ~current - 1;
        }

        private double Position(long frame) { return (frame % StripFrames) * stripLength / StripFrames; }

        public long VisualFrame(long frame) { return frame >= ContentFrames ? (long)(ContentFrames - 1) : frame; }

        internal ReelFilterTime FilterTime(long frame)
        {
            return new ReelFilterTime(VisualFrame(frame), (long)BigInteger.Min(Int64.MaxValue, ContentFrames), settings.Fps);
        }

        private long PictureIndex(long frame)
        {
            frame = VisualFrame(frame);
            return frame >= PictureFrames && settings.Production.AudioTiming == "Use full audio" ?
                frame % (long)PictureFrames : frame;
        }

        internal void DrawBase(Graphics graphics, long frame)
        {
            var bounds = new RectangleF(0, 0, settings.Width, settings.Height);
            graphics.InterpolationMode = InterpolationMode.NearestNeighbor;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            if (settings.BackgroundMode != "Transparent")
            {
                using (var fill = new SolidBrush(settings.BackgroundColor)) graphics.FillRectangle(fill, bounds);
            }
            if (background != null) DrawCover(graphics, background.Frame(PictureIndex(frame)), bounds);
        }

        public void Draw(Graphics graphics, long frame) { Draw(graphics, frame, true); }

        internal void Draw(Graphics graphics, long frame, bool includeBase)
        {
            if (includeBase) DrawBase(graphics, frame);
            frame = PictureIndex(frame);
            graphics.InterpolationMode = InterpolationMode.NearestNeighbor;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            var bounds = new RectangleF(0, 0, settings.Width, settings.Height);
            var config = settings.Production;
            if (clipEnds != null)
            {
                DrawClips(graphics, frame, bounds);
                return;
            }


            double position = Position(frame);
            int active = ActiveAt(position);
            if (IsCustomTemplate(config.Template))
            {
                if (config.Backdrop && config.BackdropOpacity > 0) DrawCustomBackdrop(graphics, frame);
                foreach (var element in scene) DrawElement(graphics, element, frame);
                return;
            }
            bool dual = config.Template == "Double filmstrip";
            double upperPosition = dual ? Wrap(centers[centers.Length / 2] + position) : position;
            foreach (string layer in builtInLayers)
            {
                switch (layer)
                {
                    case "Image backdrop":
                        if (config.Backdrop && config.BackdropOpacity > 0)
                        {
                            bool upper = dual && config.BackdropSource == "upper-main";
                            double phase = upper ? upperPosition : position;
                            var selection = BuiltInSelection(upper, ActiveAt(phase), phase, frame, upper && phase < position);
                            DrawBackdrop(graphics, selection, frame);
                        }
                        break;
                    case "Upper Main": DrawBuiltInMain(graphics, true, ActiveAt(upperPosition), upperPosition, frame); break;
                    case "Main":
                    case "Lower Main": DrawBuiltInMain(graphics, false, active, position, frame); break;
                    case "Upper Strip": DrawAngledStrip(graphics, layout.Upper, upperPosition, frame, true, false); break;
                    case "Upper Frame": DrawAngledStrip(graphics, layout.Upper, upperPosition, frame, true, true); break;
                    case "Strip":
                    case "Lower Strip": DrawAngledStrip(graphics, layout.Lower, position, frame, false, false); break;
                    case "Lower Frame": DrawAngledStrip(graphics, layout.Lower, position, frame, false, true); break;
                    case "Wall": DrawWall(graphics, position, frame, false); break;
                    case "Frame":
                        if (config.Template == "Diagonal wall") DrawWall(graphics, position, frame, true);
                        else DrawAngledStrip(graphics, layout.Lower, position, frame, false, true);
                        break;
                    case "Corner vignette": DrawCornerVignette(graphics); break;
                }
            }
        }

        private void DrawWall(Graphics graphics, double position, long frame, bool frameOnly)
        {
            if (frameOnly && !settings.ShowFrame) return;
            var config = settings.Production;
            var state = graphics.Save();
            graphics.TranslateTransform(settings.Width * layout.Lower.X / 100f, settings.Height * layout.Lower.Y / 100f);
            graphics.RotateTransform(layout.Lower.Angle);
            if (frameOnly) DrawFrame(graphics, frame, 0, 0);
            else
            {
                float span = VisibleSpan(layout.Lower);
                float pitch = Math.Max(1, Opening + settings.Gap);
                int rows = (int)Math.Ceiling(span / (2 * pitch)) + 1;
                float opacity = Math.Max(0, Math.Min(1, config.WallOpacity / 100f));
                double stagger = (centers.Length > 1 ? centers[1] : stripLength) * config.RowStagger / 100;
                if (opacity > 0)
                    for (int row = -rows; row <= rows; row++)
                        DrawStrip(graphics, 0, row * pitch, Wrap(position + row * stagger), frame, span, (row & 1) != 0, opacity);
            }
            graphics.Restore(state);
        }

        internal sealed class LayerLoopSuggestion
        {
            public BigInteger Frames;
            public Dictionary<string,float> Speeds;
            public double Change;
            public string Description;
            public override string ToString() { return Description; }
        }

        internal LayerLoopSuggestion[] SuggestLayerLoops(int warningSeconds)
        {
            long limit = Math.Min(1200000, (long)warningSeconds*settings.Fps) - settings.CloneFrames;
            if (limit <= 0 || AnimationPeriod > limit) return new LayerLoopSuggestion[0];
            var moving = scene.Where(layer => HasLayerTiming(layer) && layer.Speed > 0 && Finite(layer.Speed)).ToArray();
            if (moving.Length == 0) return new LayerLoopSuggestion[0];
            long[] original = moving.Select(LayerPeriod).ToArray();
            double[] speedRatios = moving.Select(layer => LayerBaseFrames(layer) * 100.0 / layer.Speed).ToArray();
            long min = (long)Math.Ceiling(original.Max()*.85);
            long step = (long)AnimationPeriod;
            BigInteger current = original.Select(value => (BigInteger)value).Aggregate(AnimationPeriod,Lcm);
            long upper = current > 1 ? (long)BigInteger.Min(limit,current-1) : limit;
            var options = new List<LayerLoopSuggestion>();
            for (long target = Math.Max(step,(min+step-1)/step*step); target <= upper; target+=step)
            {
                var periods = new long[original.Length];
                var deviations = Enumerable.Repeat(Double.PositiveInfinity,original.Length).ToArray();
                for (long divisor=1; divisor<=target/divisor; divisor++)
                {
                    if (target % divisor != 0) continue;
                    ScoreLayerPeriod(divisor,speedRatios,periods,deviations);
                    if (divisor != target/divisor) ScoreLayerPeriod(target/divisor,speedRatios,periods,deviations);
                }
                if (deviations.Any(delta => delta > .15)) continue;
                BigInteger exact = AnimationPeriod;
                for (int i=0;i<periods.Length;i++) exact=Lcm(exact,periods[i]);
                if (exact != target) continue;
                double change = deviations.Average();
                if (options.Count == 3 && options.All(option => option.Change <= change)) continue;
                var speeds = new Dictionary<string,float>();
                for (int i=0;i<periods.Length;i++) speeds[moving[i].Id]=(float)(LayerBaseFrames(moving[i])*100.0/periods[i]);
                string details = String.Join(", ",moving.Select((layer,i) => layer.Kind + " " +
                    speeds[layer.Id].ToString("0.#",CultureInfo.InvariantCulture) + "%"));
                options.Add(new LayerLoopSuggestion { Frames=exact, Speeds=speeds, Change=change,
                    Description=ReelMedia.TimeText(exact+settings.CloneFrames,settings.Fps) + "  |  " + details });
                options = options.OrderBy(option => option.Change).ThenBy(option => option.Frames).Take(3).ToList();
            }
            return options.ToArray();
        }

        private static void ScoreLayerPeriod(long candidate,double[] originals,long[] periods,double[] deviations)
        {
            for (int i=0;i<periods.Length;i++)
            {
                double difference = Math.Abs(originals[i]/(double)candidate-1);
                if (difference < deviations[i]) { periods[i]=candidate; deviations[i]=difference; }
            }
        }

        internal static bool HasLayerTiming(ReelElement layer)
        {
            return layer.Kind != "Main" && layer.Kind != "Image" && layer.Kind != "Color panel" && layer.Kind != "Caption" && layer.Kind != "Text";
        }

        private ReelElement LinkedTiming(ReelElement element)
        {
            ReelElement linked;
            return element.Kind == "Main" && !String.IsNullOrEmpty(element.Group) && linkedStrips.TryGetValue(element.Group, out linked)
                ? linked : element;
        }

        private IEnumerable<int> UsedInputIndices()
        {
            if (items.Count == 0) return Enumerable.Empty<int>();
            if (!IsCustomTemplate(settings.Production.Template)) return Enumerable.Range(0, items.Count);
            var active = scene.Where(layer => (layer.Opacity > 0 || layer == backdropSource) && SupportsGlow(layer));
            return active.SelectMany(layer => layer.Kind == "Image"
                ? new[] { SourceImageIndex(layer) }.Where(index => index >= 0)
                : Enumerable.Range(0, LayerItemCount(LinkedTiming(layer)))).Distinct();
        }

        private int LayerItemCount(ReelElement layer)
        {
            return layer.LimitsGridInputs ? Math.Min(layer.GridCapacity, centers.Length) : centers.Length;
        }

        private double LayerBaseFrames(ReelElement layer) { return StripFrames * ((double)LayerItemCount(layer) / centers.Length); }

        private long LayerPeriod(ReelElement layer)
        {
            if (!(layer.Speed > 0) || !Finite(layer.Speed)) return 1;
            return Math.Max(1L, (long)Math.Min(long.MaxValue / 2, Math.Round(LayerBaseFrames(layer) * 100.0 / layer.Speed)));
        }

        private double LayerPosition(ReelElement layer, long frame)
        {
            long period = LayerPeriod(layer);
            int direction = layer.Reverse && (layer.Kind.StartsWith("Jumping ", StringComparison.Ordinal) || layer.Kind == "Image carousel") ? -1 : 1;
            return direction * (frame % period) / (double)period * LayerItemCount(layer);
        }

        private int LayerImage(ReelElement layer, long slot)
        {
            int count = LayerItemCount(layer);
            int index = (int)((slot % count + count) % count);
            return layer.ReverseOrder ? count - 1 - index : index;
        }

        internal static bool HasSelectionFrames(ReelProduction production)
        {
            return !IsClipTemplate(production.Template) && (!IsCustomTemplate(production.Template) ||
                (production.Scene ?? new ReelElement[0]).Any(layer => OwnsSelectionFrame(layer)));
        }

        private static bool OwnsSelectionFrame(ReelElement layer)
        {
            return MovingLayer(layer) || layer.Kind == "Jumping strip" || layer.Kind == "Jumping grid" || layer.Kind == "Jumping list";
        }

        internal static bool SupportsGlow(ReelElement layer)
        {
            return HasLayerTiming(layer) || layer.Kind == "Main" || layer.Kind == "Image";
        }

        private bool UseGlow(string target, bool isMain)
        {
            return settings.Glow && settings.GlowIntensity > 0 &&
                (String.IsNullOrEmpty(settings.Production.GlowTarget) ? isMain : settings.Production.GlowTarget == target);
        }

        private static bool MovingLayer(ReelElement layer)
        {
            return layer.Kind == "Moving strip" || layer.Kind == "Moving strip with jumping frame";
        }

        internal static RectangleF LayerBounds(ReelElement element, float width, float height)
        {
            float w = Math.Max(1, Math.Min(width * 4f, width * element.Width / 100));
            float h = Math.Max(1, Math.Min(height * 4f, height * element.Height / 100));
            if (element.HasLockedGridShape)
            {
                w = Math.Min(w, height * 4 * element.GridRatio);
                h = w / element.GridRatio;
            }
            if (element.Kind == "Main") w = h = Math.Min(w,h);
            return new RectangleF(width * element.X / 100 - w / 2, height * element.Y / 100 - h / 2, w, h);
        }

        internal static PointF[] LayerCorners(ReelElement element, float width, float height)
        {
            double tilt = Math.Max(-82, Math.Min(82, element.Tilt)) * Math.PI / 180;
            float depth = Math.Max(-.85f, Math.Min(.85f, element.Perspective / 100f + .72f * (float)Math.Sin(tilt)));
            float near = (1-depth/2)*width/2, far = (1+depth/2)*width/2, half = height*(float)Math.Cos(tilt)/2;
            var corners = new[] { new PointF(-near,-half), new PointF(near,-half), new PointF(far,half), new PointF(-far,half) };
            if (element.Corners != null && element.Corners.Length == 8)
                for (int i=0;i<corners.Length;i++)
                {
                    float x = element.Corners[i*2], y = element.Corners[i*2+1];
                    if (Finite(x) && Finite(y))
                        corners[i] = new PointF(corners[i].X + width*Math.Max(-5,Math.Min(5,x)),
                            corners[i].Y + height*Math.Max(-5,Math.Min(5,y)));
                }
            return corners;
        }

        private void DrawElement(Graphics graphics, ReelElement element, long frame)
        {
            var bounds = LayerBounds(element, settings.Width, settings.Height);
            float width = bounds.Width, height = bounds.Height;
            if (!Finite(bounds.X) || !Finite(bounds.Y) || !Finite(width) || !Finite(height) ||
                !Finite(element.Rotation) || !Finite(element.Tilt) || !Finite(element.Perspective) || !(element.Opacity > 0)) return;
            float opacity = Math.Min(1, element.Opacity / 100);
            bool warp = Math.Abs(element.Perspective) >= .001f || Math.Abs(element.Tilt) >= .001f ||
                (element.Corners != null && element.Corners.Any(value => value != 0));
            var state = graphics.Save();
            try
            {
                graphics.TranslateTransform(bounds.Left + width / 2, bounds.Top + height / 2);
                graphics.RotateTransform(element.Rotation % 360);
                if (!warp && opacity == 1)
                {
                    DrawElementContents(graphics, element, width, height, frame);
                    return;
                }
                float padding = UseGlow(element.Id, element.Kind == "Main" || element.Kind == "Image carousel") ? GlowReach() : 0;
                if (settings.ShowFrame && OwnsSelectionFrame(element))
                {
                    bool moving = MovingLayer(element);
                    int columns = element.Kind == "Jumping list" ? 1 : Math.Max(1, Math.Min(64, element.Columns));
                    int rows = moving || element.Kind == "Jumping strip" ? 1 : Math.Max(1, Math.Min(64, element.Rows));
                    float side = Math.Min(width / columns, height / rows);
                    float diameter = side * (FrameOpening + 2f * FrameEdge(FrameOpening)) / (Opening + 2f * FrameEdge(Opening));
                    padding = Math.Max(padding, Math.Max(0, (diameter - (moving ? 0 : side)) / 2));
                }
                padding = Math.Min(padding, Math.Max(settings.Width, settings.Height));
                float rasterWidth = width + 2 * padding, rasterHeight = height + 2 * padding;
                int w = Math.Max(1, Math.Min(2048, (int)Math.Ceiling(rasterWidth)));
                int h = Math.Max(1, Math.Min(2048, (int)Math.Ceiling(rasterHeight)));
                using (var layer = new Bitmap(w, h, PixelFormat.Format32bppArgb))
                {
                    using (var raster = Graphics.FromImage(layer))
                    {
                        raster.InterpolationMode = InterpolationMode.NearestNeighbor;
                        raster.PixelOffsetMode = PixelOffsetMode.Half;
                        raster.TranslateTransform(w / 2f, h / 2f);
                        raster.ScaleTransform(w / rasterWidth, h / rasterHeight);
                        DrawElementContents(raster, element, width, height, frame);
                    }
                    if (!warp) PaintImage(graphics, layer, new RectangleF(-rasterWidth/2,-rasterHeight/2,rasterWidth,rasterHeight), opacity);
                    else
                    {
                        var corners = LayerCorners(element,width,height);
                        var map = new QuadMapping(corners);
                        float padX = padding / width, padY = padding / height;
                        var target = map.Bounds(padX, padY);
                        if (target.Width < .01f || target.Height < .01f) return;
                        using (var projected = ProjectLayer(layer,map,target,padX,padY))
                            PaintImage(graphics, projected, target, opacity);
                    }
                }
            }
            finally { graphics.Restore(state); }
        }

        private static bool Finite(float value) { return !Single.IsNaN(value) && !Single.IsInfinity(value); }

        private sealed class QuadMapping
        {
            private readonly PointF[] points;
            private readonly double a,b,c,d,e,f,g,h;
            private readonly bool projective;

            public QuadMapping(PointF[] points)
            {
                this.points = points;
                PointF p = points[0], q = points[1], r = points[2], s = points[3];
                double x1=q.X-r.X, x2=s.X-r.X, x3=p.X-q.X+r.X-s.X;
                double y1=q.Y-r.Y, y2=s.Y-r.Y, y3=p.Y-q.Y+r.Y-s.Y;
                double divisor=x1*y2-x2*y1;
                if (Math.Abs(divisor)<1e-8) return;
                double sign = 0;
                for (int i=0;i<4;i++)
                {
                    var v=points[i]; var w=points[(i+1)%4]; var t=points[(i+2)%4];
                    double cross=(w.X-v.X)*(t.Y-w.Y)-(w.Y-v.Y)*(t.X-w.X);
                    if (Math.Abs(cross)<1e-6 || (i>0 && Math.Sign(cross)!=sign)) return;
                    sign = Math.Sign(cross);
                }
                g=(x3*y2-x2*y3)/divisor; h=(x1*y3-x3*y1)/divisor;
                a=q.X*(1+g)-p.X; b=s.X*(1+h)-p.X; c=p.X;
                d=q.Y*(1+g)-p.Y; e=s.Y*(1+h)-p.Y; f=p.Y;
                projective = true;
            }

            public RectangleF Bounds(float padX, float padY)
            {
                var outline = points;
                if (projective && (padX > 0 || padY > 0))
                {
                    var expanded = new PointF[4];
                    while (padX > .001f || padY > .001f)
                    {
                        if (Forward(-padX, -padY, out expanded[0]) && Forward(1+padX, -padY, out expanded[1]) &&
                            Forward(1+padX, 1+padY, out expanded[2]) && Forward(-padX, 1+padY, out expanded[3]))
                        { outline = expanded; break; }
                        padX /= 2; padY /= 2;
                    }
                }
                return RectangleF.FromLTRB(outline.Min(p => p.X), outline.Min(p => p.Y), outline.Max(p => p.X), outline.Max(p => p.Y));
            }

            private bool Forward(double u, double v, out PointF point)
            {
                double denominator = 1+g*u+h*v;
                if (denominator < .2) { point = PointF.Empty; return false; }
                point = new PointF((float)((a*u+b*v+c)/denominator), (float)((d*u+e*v+f)/denominator));
                return true;
            }

            public bool TryMap(double x, double y, out double u, out double v)
            {
                if (!projective)
                {
                    double first, second;
                    if (Barycentric(points[0],points[1],points[2],x,y,out first,out second))
                    { u=first+second; v=second; return true; }
                    if (Barycentric(points[0],points[2],points[3],x,y,out first,out second))
                    { u=first; v=first+second; return true; }
                    u=v=0; return false;
                }
                double m=a-x*g,n=b-x*h,k=d-y*g,l=e-y*h;
                double divisor=m*l-n*k;
                if (Math.Abs(divisor)<1e-12) { u=v=0; return false; }
                u=((x-c)*l-n*(y-f))/divisor;
                v=(m*(y-f)-(x-c)*k)/divisor;
                return true;
            }

            private static bool Barycentric(PointF p, PointF q, PointF r, double x, double y, out double u, out double v)
            {
                double a=q.X-p.X,b=r.X-p.X,c=q.Y-p.Y,d=r.Y-p.Y, divisor=a*d-b*c;
                if (Math.Abs(divisor)<1e-12) { u=v=0; return false; }
                u=((x-p.X)*d-b*(y-p.Y))/divisor;
                v=(a*(y-p.Y)-(x-p.X)*c)/divisor;
                return u>=0 && v>=0 && u+v<=1;
            }
        }

        private static Bitmap ProjectLayer(Bitmap source, QuadMapping map, RectangleF bounds, float padX, float padY)
        {
            int w = source.Width, h = source.Height;
            int width = Math.Max(1,Math.Min(2048,(int)Math.Ceiling(bounds.Width)));
            int height = Math.Max(1,Math.Min(2048,(int)Math.Ceiling(bounds.Height)));
            var target = new Bitmap(width,height,PixelFormat.Format32bppArgb);
            try
            {
                var input = new int[w*h];
                var src = source.LockBits(new Rectangle(0,0,w,h),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
                try { Marshal.Copy(src.Scan0,input,0,input.Length); }
                finally { source.UnlockBits(src); }
                var row = new int[width];
                var dst = target.LockBits(new Rectangle(0,0,width,height),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
                try
                {
                    for (int y=0;y<height;y++)
                    {
                        double dy=bounds.Top+(y+.5)*bounds.Height/height;
                        for (int x=0;x<width;x++)
                        {
                            double u,v;
                            double dx=bounds.Left+(x+.5)*bounds.Width/width;
                            row[x] = 0;
                            if (!map.TryMap(dx,dy,out u,out v)) continue;
                            u = (u+padX)/(1+2*padX);
                            v = (v+padY)/(1+2*padY);
                            if (u>=0 && v>=0 && u<1 && v<1) row[x] = input[(int)(v*h)*w+(int)(u*w)];
                        }
                        Marshal.Copy(row,0,IntPtr.Add(dst.Scan0,y*dst.Stride),row.Length);
                    }
                }
                finally { target.UnlockBits(dst); }
                return target;
            }
            catch { target.Dispose(); throw; }
        }

        private int SourceImageIndex(ReelElement element)
        {
            if (String.IsNullOrEmpty(element.ImageName)) return 0;
            int index = Array.FindIndex(inputs, input => String.Equals(Path.GetFileName(input.Path), element.ImageName, StringComparison.OrdinalIgnoreCase));
            return items.Count == 0 && index >= 0 ? index % centers.Length : index;
        }

        private void DrawElementContents(Graphics graphics, ReelElement element, float width, float height, long frame)
        {
            var bounds = new RectangleF(-width / 2, -height / 2, width, height);
            bool glow = UseGlow(element.Id, element.Kind == "Main" || element.Kind == "Image carousel");
            if (element.Kind == "Color panel" || element.Kind == "Caption" || element.Kind == "Text")
            {
                if (element.Kind == "Color panel")
                    using (var fill = new SolidBrush(Color.FromArgb(element.Color))) graphics.FillRectangle(fill, bounds);
                else DrawLayerText(graphics, element, bounds);
                return;
            }
            if (element.Kind == "Image")
            {
                int index = SourceImageIndex(element);
                if (index >= 0) DrawItem(graphics, index, frame, bounds, glow);
                Image image;
                if (settings.EditorImages != null && !String.IsNullOrEmpty(element.ImageName) &&
                    settings.EditorImages.TryGetValue(element.ImageName, out image))
                    PaintImage(graphics, image, Fit(image.Size, bounds, false), .5f);
                return;
            }

            if (element.Kind == "Main" || element.Kind == "Image carousel")
            {
                var selection = CustomSelection(element, frame);
                DrawMainImages(graphics, bounds, selection.Index, selection.Previous, selection.Progress, frame, selection.Transition, glow);
                return;
            }

            double position = LayerPosition(element, frame);
            long active = (long)Math.Floor(position + (MovingLayer(element) ? .5 : 0));
            bool vertical = element.Kind == "Jumping list";
            bool moving = MovingLayer(element);
            int columns = vertical ? 1 : Math.Max(1, Math.Min(64, element.Columns));
            int rows = element.Kind == "Jumping strip" ? 1 : Math.Max(1, Math.Min(64, element.Rows));
            float gap = Math.Min(settings.Gap, Math.Min(width / columns, height / (moving ? 1 : rows)) * .8f);
            float cellWidth = width / columns, cellHeight = height / (moving ? 1 : rows);
            float areaWidth = Math.Max(1, cellWidth - gap), areaHeight = Math.Max(1, cellHeight - gap);
            float side = Math.Min(areaWidth, areaHeight);
            float frameScale = side / (Opening + 2f * FrameEdge(Opening));
            if (moving)
            {
                int direction = element.Reverse ? -1 : 1;
                float frameX = element.Kind == "Moving strip with jumping frame" ? (float)(active - position) * cellWidth * direction : 0;
                if (settings.ShowFrame && element.FrameBehind) DrawElementFrame(graphics, frame, frameX, 0, frameScale);
                var clip = graphics.Save();
                float haloReach = glow ? GlowReach() : 0;
                graphics.SetClip(RectangleF.Inflate(bounds, 0, haloReach), CombineMode.Intersect);
                long first = (long)Math.Floor(position - columns / 2.0) - 1;
                long last = (long)Math.Ceiling(position + columns / 2.0) + 1;
                for (long i = first; i <= last; i++)
                {
                    float x = (float)(i - position) * cellWidth * direction;
                    DrawItem(graphics, LayerImage(element, i), frame, new RectangleF(x-areaWidth/2, -areaHeight/2, areaWidth, areaHeight), glow);
                }
                graphics.Restore(clip);
                if (settings.ShowFrame && !element.FrameBehind) DrawElementFrame(graphics, frame, frameX, 0, frameScale);
                return;
            }

            int perPage = columns * rows;
            int count = items.Count == 0 ? perPage : LayerItemCount(element);
            int selected = (int)((active % count + count) % count);
            int firstItem = selected / perPage * perPage;
            int selectedSlot = selected - firstItem;
            float frameCenterX = bounds.Left + (selectedSlot % columns + .5f) * cellWidth;
            float frameCenterY = bounds.Top + (selectedSlot / columns + .5f) * cellHeight;
            if (settings.ShowFrame && element.FrameBehind) DrawElementFrame(graphics, frame, frameCenterX, frameCenterY, frameScale);
            int visible = Math.Min(count - firstItem, perPage);
            for (int slot = 0; slot < visible; slot++)
            {
                float x = bounds.Left + (slot % columns + .5f) * cellWidth;
                float y = bounds.Top + (slot / columns + .5f) * cellHeight;
                int index = items.Count == 0 ? firstItem + slot : LayerImage(element, firstItem + slot);
                DrawItem(graphics, index, frame, new RectangleF(x-areaWidth/2, y-areaHeight/2, areaWidth, areaHeight), glow);
            }
            if (settings.ShowFrame && !element.FrameBehind) DrawElementFrame(graphics, frame, frameCenterX, frameCenterY, frameScale);
        }

        private sealed class TextFragment : IDisposable
        {
            public string Text;
            public Font Font;
            public ReelTextRun Style;
            public float Width, Ascent, Descent;
            public void Dispose() { Font.Dispose(); }
        }

        private sealed class TextLine
        {
            public readonly List<TextFragment> Parts = new List<TextFragment>();
            public float Width, Ascent, Descent;
            public void Add(TextFragment part)
            {
                Parts.Add(part); Width += part.Width;
                Ascent = Math.Max(Ascent, part.Ascent);
                Descent = Math.Max(Descent, part.Descent);
            }
        }

        private void DrawLayerText(Graphics graphics, ReelElement layer, RectangleF bounds)
        {
            string content = (layer.Caption ?? "").Replace("\r\n", "\n").Replace('\r', '\n');
            if (content.Length == 0) return;
            bool wrap = layer.Kind == "Text";
            var fallback = layer.BaseTextStyle();
            var runs = layer.TextRuns ?? new ReelTextRun[0];
            float outline = Math.Max(0, layer.OutlineWidth) * settings.Height / 1080f;
            float availableWidth = Math.Max(1, bounds.Width - outline * 2);
            var lines = new List<TextLine> { new TextLine() };
            var fragments = new List<TextFragment>();
            var paths = new List<KeyValuePair<int, GraphicsPath>>();
            var state = graphics.Save();
            using (var format = (StringFormat)StringFormat.GenericTypographic.Clone())
            using (var border = new GraphicsPath())
            try
            {
                format.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap;
                int runIndex = 0, end = runs.Length == 0 ? 0 : runs[0].Length;
                var currentLine = lines[0];
                foreach (System.Text.RegularExpressions.Match token in System.Text.RegularExpressions.Regex.Matches(content, "\\n|[^\\S\\n]+|[^\\s]+"))
                {
                    if (token.Value == "\n" && !wrap) break;
                    int firstPart = fragments.Count;
                    int stop = token.Index + token.Length;
                    for (int start = token.Index; start < stop;)
                    {
                        while (runIndex < runs.Length && start >= end)
                        {
                            runIndex++;
                            if (runIndex < runs.Length) end += Math.Max(0, runs[runIndex].Length);
                        }
                        var style = runIndex < runs.Length ? runs[runIndex] : fallback;
                        int limit = runIndex < runs.Length ? Math.Min(stop, end) : stop;
                        string text = token.Value == "\n" ? "" : content.Substring(start, limit - start);
                        var font = CreateLayerFont(style.Font, bounds.Height * style.Size / 100, style.Style & (FontStyle.Bold | FontStyle.Italic));
                        var face = font.FontFamily;
                        float scale = font.Size / face.GetEmHeight(font.Style);
                        fragments.Add(new TextFragment { Text = text, Style = style, Font = font,
                            Width = text.Length == 0 ? 0 : graphics.MeasureString(text, font, Int32.MaxValue, format).Width,
                            Ascent = scale * face.GetCellAscent(font.Style), Descent = scale * face.GetCellDescent(font.Style) });
                        start = limit;
                    }
                    if (token.Value == "\n")
                    {
                        var metrics = fragments[firstPart];
                        if (currentLine.Parts.Count == 0) currentLine.Add(metrics);
                        currentLine = new TextLine();
                        currentLine.Add(metrics);
                        lines.Add(currentLine);
                        continue;
                    }
                    bool spaces = Char.IsWhiteSpace(token.Value[0]);
                    float width = 0;
                    for (int i = firstPart; i < fragments.Count; i++) width += fragments[i].Width;
                    if (wrap && !spaces && currentLine.Width > 0 && currentLine.Width + width > availableWidth)
                    {
                        currentLine = new TextLine();
                        lines.Add(currentLine);
                    }
                    for (int i = firstPart; i < fragments.Count; i++) currentLine.Add(fragments[i]);
                }
                float totalHeight = lines.Sum(line => line.Ascent + line.Descent);
                float y = bounds.Top + Math.Max(outline, (bounds.Height - totalHeight) / 2);
                foreach (var line in lines)
                {
                    float contentWidth = line.Width;
                    for (int i = line.Parts.Count - 1; i >= 0 && String.IsNullOrWhiteSpace(line.Parts[i].Text); i--)
                        contentWidth -= line.Parts[i].Width;
                    float left = bounds.Left + outline;
                    float spare = Math.Max(0, availableWidth - contentWidth);
                    if (layer.TextAlignment == "Right") left += spare;
                    else if (layer.TextAlignment != "Left") left += spare / 2;
                    foreach (var part in line.Parts)
                    {
                        if (part.Text.Length == 0) continue;
                        float baseline = y + line.Ascent;
                        // Overlapping contours in fonts such as Bahnschrift must fill as one glyph.
                        var path = new GraphicsPath(FillMode.Winding);
                        paths.Add(new KeyValuePair<int, GraphicsPath>(part.Style.Color, path));
                        if (!String.IsNullOrWhiteSpace(part.Text))
                            path.AddString(part.Text, part.Font.FontFamily, (int)part.Font.Style, part.Font.Size,
                                new PointF(left, baseline - part.Ascent), format);
                        float weight = Math.Max(1, part.Font.Size / 16);
                        if ((part.Style.Style & FontStyle.Underline) != 0)
                            path.AddRectangle(new RectangleF(left, baseline + weight, part.Width, weight));
                        if ((part.Style.Style & FontStyle.Strikeout) != 0)
                            path.AddRectangle(new RectangleF(left, baseline - part.Font.Size / 3, part.Width, weight));
                        if (outline > 0 && path.PointCount > 0) border.AddPath(path, false);
                        left += part.Width;
                    }
                    y += line.Ascent + line.Descent;
                }
                graphics.SetClip(bounds, CombineMode.Intersect);
                graphics.SmoothingMode = SmoothingMode.AntiAlias;
                if (outline > 0 && border.PointCount > 0)
                    using (var pen = new Pen(Color.FromArgb(layer.OutlineColor), outline * 2) { LineJoin = LineJoin.Round })
                        graphics.DrawPath(pen, border);
                foreach (var path in paths)
                    if (path.Value.PointCount > 0)
                        using (var fill = new SolidBrush(Color.FromArgb(path.Key))) graphics.FillPath(fill, path.Value);
            }
            finally
            {
                foreach (var path in paths) path.Value.Dispose();
                foreach (var part in fragments) part.Dispose();
                graphics.Restore(state);
            }
        }

        internal static Font CreateLayerFont(string name, float size, FontStyle style, GraphicsUnit unit = GraphicsUnit.Pixel)
        {
            float fontSize = Finite(size) ? Math.Max(1, Math.Min(4096, size)) : 18;
            try { return new Font(String.IsNullOrEmpty(name) ? "Segoe UI" : name, fontSize, style, unit); }
            catch (ArgumentException)
            {
                try { return new Font(name, fontSize, style & (FontStyle.Underline | FontStyle.Strikeout), unit); }
                catch (ArgumentException) { return new Font("Segoe UI", fontSize, style, unit); }
            }
        }

        private void DrawElementFrame(Graphics graphics, long frame, float x, float y, float scale)
        {
            var state = graphics.Save();
            graphics.TranslateTransform(x, y);
            graphics.ScaleTransform(scale, scale);
            DrawFrame(graphics, frame, 0, 0);
            graphics.Restore(state);
        }

        private void DrawBuiltInMain(Graphics graphics, bool upper, int index, double position, long frame)
        {
            RectangleF area = MainArea(upper);
            float angle = upper ? layout.UpperMainAngle : layout.MainAngle;
            var state = graphics.Save();
            using (var rotation = new Matrix())
            {
                rotation.RotateAt(angle, new PointF(area.Left+area.Width/2, area.Top+area.Height/2));
                graphics.MultiplyTransform(rotation);
                var selection = BuiltInSelection(upper, index, position, frame, false);
                DrawMainImages(graphics, area, selection.Index, selection.Previous, selection.Progress, frame, selection.Transition,
                    UseGlow(upper ? "upper-main" : "lower-main", true));
            }
            graphics.Restore(state);
        }

        private RectangleF MainArea(bool mirrored)
        {
            float x = layout.MainPositionX(mirrored);
            float y = layout.MainPositionY(mirrored);
            float height = settings.Height * (mirrored && layout.UpperMainHeight > 0 ? layout.UpperMainHeight : layout.MainHeight) / 100f;
            float width = settings.Production.Template == "Double filmstrip" ? settings.Width / 2f :
                settings.Production.Template == "Diagonal wall" ? height : settings.Width;
            return new RectangleF(settings.Width * x / 100f - width / 2, settings.Height * y / 100f - height / 2, width, height);
        }

        private void DrawCornerVignette(Graphics graphics)
        {
            var config = settings.Production;
            if (config.Vignette <= 0 || config.VignetteReach <= 0) return;
            string corner = config.VignetteCorner ?? "";
            bool left = corner == "Top left" || corner == "Bottom left";
            bool top = corner == "Top left" || corner == "Top right";
            if (String.IsNullOrEmpty(corner) || corner == "Nearest corner to Main")
            {
                left = layout.MainX < 50;
                top = layout.MainY < 50;
            }
            float x = left ? 0 : settings.Width;
            float y = top ? 0 : settings.Height;
            float reach = Math.Max(settings.Width, settings.Height) * config.VignetteReach / 100f;
            using (var shape = new GraphicsPath())
            {
                shape.AddEllipse(x - reach, y - reach, reach * 2, reach * 2);
                using (var vignette = new PathGradientBrush(shape))
                {
                    Color color = Color.FromArgb(config.VignetteColor);
                    vignette.CenterColor = Color.FromArgb(Math.Max(0, Math.Min(255, config.Vignette * 255 / 100)), color);
                    vignette.SurroundColors = new[] { Color.FromArgb(0, color) };
                    graphics.FillPath(vignette, shape);
                }
            }
        }

        private double Wrap(double position)
        {
            double value = position % stripLength;
            return value < 0 ? value + stripLength : value;
        }

        private int ActiveAt(double position)
        {
            int index = Array.BinarySearch(centers, position);
            return index >= 0 ? index : ~index - 1;
        }

        private static double BackdropNoise(long visit, int channel)
        {
            unchecked
            {
                uint value = (uint)visit ^ (uint)(visit >> 32) ^ (uint)channel * 0x9e3779b9u;
                value ^= value >> 16; value *= 0x7feb352du; value ^= value >> 15; value *= 0x846ca68bu; value ^= value >> 16;
                return value / (double)UInt32.MaxValue * 2 - 1;
            }
        }

        private RectangleF BackdropArea(long visit)
        {
            var config = settings.Production;
            double variation = config.BackdropVariation / 100.0;
            float x = config.BackdropX, y = config.BackdropY;
            if (config.RandomBackdropPosition)
            {
                x += (float)(BackdropNoise(visit, 1) * 28 * variation);
                y += (float)(BackdropNoise(visit, 2) * 28 * variation);
            }
            double scale = config.BackdropScale / 100.0;
            if (config.RandomBackdropSize)
                scale *= Math.Max(.05, 1 + BackdropNoise(visit, 3) * .75 * variation);
            float size = (float)Math.Max(1, Math.Max(settings.Width, settings.Height) * scale);
            return new RectangleF(settings.Width * x / 100f - size / 2, settings.Height * y / 100f - size / 2, size, size);
        }

        private struct ImageSelection
        {
            public int Index, Previous;
            public long Visit, PreviousVisit;
            public float Progress;
            public ReelTransition Transition;
        }

        private ImageSelection BuiltInSelection(bool upper, int index, double position, long frame, bool phaseWrapped)
        {
            var config = settings.Production;
            var transition = (upper ? config.UpperMainTransition : config.LowerMainTransition) ?? config.DefaultTransition();
            long visit = unchecked((frame / StripFrames + (phaseWrapped ? 1 : 0)) * centers.Length + index);
            return new ImageSelection { Index = index, Previous = (index + centers.Length - 1) % centers.Length,
                Visit = visit, PreviousVisit = visit == 0 ? centers.Length - 1 : visit - 1,
                Progress = TransitionProgress(position, index, transition), Transition = transition };
        }

        private ImageSelection CustomSelection(ReelElement element, long frame)
        {
            var timing = LinkedTiming(element);
            var transition = element.MainTransition ?? settings.Production.DefaultTransition();
            double position = LayerPosition(timing, frame) + (MovingLayer(timing) ? .5 : 0);
            long active = (long)Math.Floor(position);
            if (!(timing.Speed > 0) || !Finite(timing.Speed))
            {
                int index = LayerImage(timing, active);
                return new ImageSelection { Index = index, Previous = index, Progress = 1, Transition = transition };
            }
            bool reverse = timing.Reverse && !MovingLayer(timing);
            int direction = reverse ? -1 : 1;
            double elapsed = reverse ? 1 - (position - active) : position - active;
            long period = LayerPeriod(timing);
            int count = LayerItemCount(timing);
            double frames = (double)period / count;
            double transitionFrames = Math.Min(frames, transition.Length * settings.Fps / 1000.0);
            long visit = unchecked((frame / period) * count * direction + active);
            return new ImageSelection { Index = LayerImage(timing, active), Previous = LayerImage(timing, active - direction),
                Visit = visit, PreviousVisit = !reverse && visit == 0 ? count - 1 : visit - direction,
                Progress = transitionFrames > 0 ? (float)(elapsed * frames / transitionFrames) : 1, Transition = transition };
        }

        private void DrawCustomBackdrop(Graphics graphics, long frame)
        {
            var source = backdropSource;
            if (source == null) return;
            if (source.Kind == "Image")
            {
                int index = SourceImageIndex(source);
                if (index >= 0)
                    DrawBackdrop(graphics, new ImageSelection { Index = index, Previous = index, Progress = 1 }, frame);
                return;
            }
            DrawBackdrop(graphics, CustomSelection(source, frame), frame);
        }

        private void DrawBackdrop(Graphics graphics, ImageSelection selection, long frame)
        {
            var config = settings.Production;
            int index = selection.Index, previous = selection.Previous;
            float opacity = Math.Min(1, config.BackdropOpacity / 100f);
            var nextArea = BackdropArea(selection.Visit);
            if (!config.BackdropTransition || index == previous || selection.Progress >= 1)
            {
                DrawItem(graphics, index, frame, nextArea, false, opacity);
                return;
            }
            var prevArea = BackdropArea(selection.PreviousVisit);
            var union = RectangleF.Union(prevArea, nextArea);
            var footprint = RectangleF.Union(ImageBounds(previous, prevArea), ImageBounds(index, nextArea));
            DrawTransition(graphics, union, footprint, selection.Progress, true,
                (rect, amount, tint) => DrawItem(graphics, previous, frame, OffsetArea(prevArea, union, rect), false, opacity * amount, tint),
                (rect, amount, tint) => DrawItem(graphics, index, frame, OffsetArea(nextArea, union, rect), false, opacity * amount, tint), selection.Transition);
        }

        private static RectangleF OffsetArea(RectangleF child, RectangleF parent, RectangleF target)
        {
            child.Offset(target.X - parent.X, target.Y - parent.Y);
            return child;
        }

        private float TransitionProgress(double position, int index, ReelTransition transition = null)
        {
            double distance = Wrap(position - centers[index]);
            double span = Wrap(centers[(index + 1) % centers.Length] - centers[index]);
            double duration = Math.Min(span * StripFrames / stripLength, (transition == null ? settings.Production.TransitionMs : transition.Length) * (settings.Fps / 1000.0));
            return duration > 0 ? (float)(distance * StripFrames / stripLength / duration) : 1;
        }

        private RectangleF ImageBounds(int index, RectangleF area)
        {
            return Fit(items.Count == 0 ? new Size(1, 1) : items[index].Size, area, false);
        }

        private void DrawMainImages(Graphics graphics, RectangleF area, int index, int old, float progress, long frame, ReelTransition transition, bool glow)
        {
            var footprint = RectangleF.Union(ImageBounds(old, area), ImageBounds(index, area));
            DrawTransition(graphics, area, footprint, progress, index != old,
                (rect, opacity, tint) => DrawItem(graphics, old, frame, rect, glow, opacity, tint),
                (rect, opacity, tint) => DrawItem(graphics, index, frame, rect, glow, opacity, tint), transition,
                glow ? GlowReach() : 0);
        }

        private void DrawClips(Graphics graphics, long frame, RectangleF area)
        {
            long index = frame % StripFrames;
            int clip = Array.BinarySearch(clipEnds, index + 1);
            if (clip < 0) clip = ~clip;
            long local = index - (clip == 0 ? 0 : clipEnds[clip - 1]);
            int previous = (clip + clipEnds.Length - 1) % clipEnds.Length;
            long previousLength = clipEnds[previous] - (previous == 0 ? 0 : clipEnds[previous - 1]);
            long clipLength = clipEnds[clip] - (clip == 0 ? 0 : clipEnds[clip - 1]);
            double duration = Math.Min(clipLength, settings.Production.TransitionMs * (settings.Fps / 1000.0));
            float progress = duration > 0 ? (float)(local / duration) : 1;
            bool wrap = settings.Duration == "Perfect loop" || frame >= StripFrames;
            DrawTransition(graphics, area, area, progress, (clip > 0 || wrap) && (clipEnds.Length > 1 || previousLength > 1),
                (rect, opacity, tint) => DrawClip(graphics, previous, previousLength - 1, rect, opacity, tint),
                (rect, opacity, tint) => DrawClip(graphics, clip, local, rect, opacity, tint));
        }

        private void DrawClip(Graphics graphics, int index, long frame, RectangleF rect, float opacity, Color? tint)
        {
            if (items.Count == 0) { DrawItem(graphics, index, frame, rect, false, opacity, tint); return; }
            var item = items[index];
            var state = graphics.Save();
            graphics.SetClip(rect, CombineMode.Intersect);
            var target = settings.Production.Resize == "Stretch" ? rect :
                Fit(item.Size, rect, settings.Production.Template != "Grid");
            PaintImage(graphics, item.Frame(frame), target, opacity, tint);
            graphics.Restore(state);
        }


        private void DrawTransition(Graphics g, RectangleF area, RectangleF footprint, float p, bool different,
            Action<RectangleF, float, Color?> outgoing, Action<RectangleF, float, Color?> incoming, ReelTransition custom = null, float halo = 0)
        {
            var options = custom ?? settings.Production.DefaultTransition();
            string transition = options.Effect;
            if (!different || p >= 1 || transition == "Cut")
            {
                incoming(area, 1, null);
                return;
            }

            var state = g.Save();
            g.SetClip(RectangleF.Inflate(area, halo, halo), CombineMode.Intersect);
            switch (transition)
            {
                case "Crossfade":
                    outgoing(area, 1 - p, null);
                    incoming(area, p, null);
                    break;
                case "Slide":
                    outgoing(new RectangleF(area.X - p * area.Width, area.Y, area.Width, area.Height), 1, null);
                    incoming(new RectangleF(area.X + (1 - p) * area.Width, area.Y, area.Width, area.Height), 1, null);
                    break;
                case "Flash":
                    var slide = p < .5f ? outgoing : incoming;
                    slide(area, 1, null);
                    slide(area, 1 - Math.Abs(2 * p - 1), Color.White);
                    break;
                case "Glitch":
                    DrawGlitchTransition(g, area, footprint, p, outgoing, incoming, options.Glitch);
                    break;
                case "Pixel burn":
                    DrawPixelBurn(g, area, footprint, p, outgoing, incoming);
                    break;
                case "Laser wipe":
                    DrawLaser(g, area, footprint, p, outgoing, incoming, options);
                    break;
                default:
                    incoming(area, 1, null);
                    break;
            }
            g.Restore(state);
        }

        private void DrawGlitchTransition(Graphics g, RectangleF area, RectangleF footprint, float p,
            Action<RectangleF, float, Color?> outgoing, Action<RectangleF, float, Color?> incoming, string style)
        {
            outgoing(area, 1, null);
            bool classic = style == "Classic";
            if (classic) footprint = area;
            else g.SetClip(footprint, CombineMode.Intersect);
            float offset = footprint.Width * (1 - p) * .075f * (Math.Floor(p * 18) % 2 == 0 ? 1 : -1);
            if (style == "RGB split")
            {
                incoming(area, p, null);
                var color = area; color.Offset(offset, 0);
                incoming(color, (1 - p) * .65f, Color.Cyan);
                color.Offset(-2 * offset, 0);
                incoming(color, (1 - p) * .62f, Color.DeepPink);
                return;
            }
            using (var mask = new Region(RectangleF.Empty))
            {
                int columns = classic ? 6 : style == "Horizontal tearing" ? 1 : 7;
                int rows = classic ? 28 : 22;
                float dx = footprint.Width / columns, dy = footprint.Height / rows;
                for (int y = 0; y < rows; y++)
                    for (int x = 0; x < columns; x++)
                    {
                        int key = ((x * 83 + y * 149) ^ (x * 17 * y + 71)) % 100;
                        if (key < p * 100)
                            mask.Union(new RectangleF(footprint.Left + x * dx, footprint.Top + y * dy, dx + .4f, dy + .4f));
                    }
                g.SetClip(mask, CombineMode.Intersect);
                area.Offset(offset, 0);
                incoming(area, 1, null);
            }
        }

        private static void DrawPixelBurn(Graphics g, RectangleF area, RectangleF footprint, float p,
            Action<RectangleF, float, Color?> outgoing, Action<RectangleF, float, Color?> incoming)
        {
            outgoing(area, 1, null);
            g.SetClip(footprint, CombineMode.Intersect);
            float dx = Math.Max(1, footprint.Width / 24f), dy = Math.Max(1, footprint.Height / 25f);
            using (var reveal = new Region(RectangleF.Empty))
            using (var flames = new Region(RectangleF.Empty))
            using (var sparks = new Region(RectangleF.Empty))
            {
                for (int x = 0; x < 24; x++)
                {
                    float left = footprint.Left + x * dx;
                    double wave = Math.Sin(x * 3.87 + Math.Floor(p * 18) * 2.71) * 2.1 + Math.Cos(x * .75) * 1.4;
                    float edge = footprint.Bottom - dy * (float)Math.Floor(p * 27 + wave * Math.Sin(Math.PI * p));
                    edge = Math.Max(footprint.Top, Math.Min(footprint.Bottom, edge));
                    reveal.Union(new RectangleF(left, edge, dx + .4f, footprint.Bottom - edge));
                    flames.Union(new RectangleF(left, edge - dy * (2 + (x * 37) % 4), dx + .5f, dy * (2 + (x * 37) % 4)));
                    sparks.Union(new RectangleF(left, edge - dy, dx + .5f, dy));
                    if ((x + (int)(p * 19)) % 4 == 0)
                        sparks.Union(new RectangleF(left, edge - dy * (3 + x % 4), dx + .5f, dy));
                }
                var clip = g.Save();
                g.SetClip(reveal, CombineMode.Intersect);
                incoming(area, 1, null);
                g.Restore(clip);
                clip = g.Save();
                g.SetClip(flames, CombineMode.Intersect);
                outgoing(area, .92f, Color.OrangeRed);
                g.Restore(clip);
                g.SetClip(sparks, CombineMode.Intersect);
                outgoing(area, .94f, Color.Gold);
            }
        }

        private void DrawLaser(Graphics g, RectangleF area, RectangleF footprint, float p,
            Action<RectangleF, float, Color?> outgoing, Action<RectangleF, float, Color?> incoming, ReelTransition transition)
        {
            outgoing(area, 1, null);
            g.SetClip(footprint, CombineMode.Intersect);
            double angle = transition.Angle * Math.PI / 180;
            float ux = (float)Math.Cos(angle), uy = (float)Math.Sin(angle);
            float radius = (Math.Abs(ux) * footprint.Width + Math.Abs(uy) * footprint.Height) / 2;
            float reach = footprint.Width + footprint.Height;
            float cx = footprint.Left + footprint.Width / 2, cy = footprint.Top + footprint.Height / 2;
            float edge = (2 * p - 1) * radius;
            using (var reveal = LaserBand(cx, cy, ux, uy, -reach, edge, reach))
            using (var beam = LaserBand(cx, cy, ux, uy, edge - Math.Max(1, radius * .024f), edge + Math.Max(1, radius * .024f), reach))
            {
                var clip = g.Save();
                g.SetClip(reveal, CombineMode.Intersect);
                incoming(area, 1, null);
                g.Restore(clip);
                g.SetClip(beam, CombineMode.Intersect);
                var color = Color.FromArgb(transition.Color);
                outgoing(area, .88f, color);
                incoming(area, .88f, color);
            }
        }

        private static GraphicsPath LaserBand(float cx, float cy, float ux, float uy, float start, float end, float extent)
        {
            var path = new GraphicsPath();
            path.AddPolygon(new[] {
                new PointF(cx + ux * start - uy * extent, cy + uy * start + ux * extent),
                new PointF(cx + ux * end - uy * extent, cy + uy * end + ux * extent),
                new PointF(cx + ux * end + uy * extent, cy + uy * end - ux * extent),
                new PointF(cx + ux * start + uy * extent, cy + uy * start - ux * extent)
            });
            return path;
        }

        private float VisibleSpan(ReelStrip strip)
        {
            float x = Math.Max(Math.Abs(strip.X), Math.Abs(100 - strip.X)) * settings.Width / 100f;
            float y = Math.Max(Math.Abs(strip.Y), Math.Abs(100 - strip.Y)) * settings.Height / 100f;
            return (float)(2 * Math.Sqrt((double)x * x + (double)y * y)) + 2 * Opening;
        }

        private void DrawAngledStrip(Graphics g, ReelStrip strip, double position, long frame, bool reverse, bool frameOnly)
        {
            if (frameOnly && !settings.ShowFrame) return;
            var state = g.Save();
            g.TranslateTransform(settings.Width * strip.X / 100f, settings.Height * strip.Y / 100f);
            g.RotateTransform(strip.Angle);
            float scale = Math.Max(1, settings.Height * strip.Height / 100f) / Opening;
            g.ScaleTransform(scale, scale);
            float offset = strip.FrameOffset * settings.Width / (100f * scale);
            if (frameOnly) DrawFrame(g, frame, offset, 0);
            else DrawStrip(g, offset, 0, position, frame, VisibleSpan(strip) / scale + 2 * Math.Abs(offset), reverse, 1);
            g.Restore(state);
        }

        private void DrawStrip(Graphics g, float x, float y, double position, long frame, float extent, bool reverse, float opacity)
        {
            double first = position - extent / 2.0 - Opening / 2.0;
            double last = position + extent / 2.0 + Opening / 2.0;
            for (long pass = (long)Math.Floor(first / stripLength); pass <= (long)Math.Floor(last / stripLength); pass++)
            {
                double offset = pass * stripLength;
                int index = Array.BinarySearch(centers, first - offset);
                for (int i = index >= 0 ? index : ~index; i < centers.Length && offset + centers[i] <= last; i++)
                {
                    float centered = x + (float)(offset + centers[i] - position) * (reverse ? -1 : 1);
                    DrawItem(g, i, frame, new RectangleF(centered - widths[i] / 2, y - Opening / 2f, widths[i], Opening), false, opacity);
                }
            }
        }

        private static void PaintImage(Graphics graphics, Image image, RectangleF rect, float opacity, Color? tint = null)
        {
            if (opacity <= 0) return;
            if (opacity >= 1 && !tint.HasValue) { graphics.DrawImage(image, rect); return; }
            using (var attr = new ImageAttributes())
            {
                var matrix = new ColorMatrix { Matrix33 = opacity };
                if (tint.HasValue)
                {
                    var color = tint.Value;
                    matrix.Matrix00 = matrix.Matrix11 = matrix.Matrix22 = 0;
                    matrix.Matrix40 = color.R / 255f; matrix.Matrix41 = color.G / 255f; matrix.Matrix42 = color.B / 255f;
                }
                attr.SetColorMatrix(matrix);
                graphics.DrawImage(image, Rectangle.Round(rect), 0, 0, image.Width, image.Height, GraphicsUnit.Pixel, attr);
            }
        }

        private static RectangleF Fit(Size size, RectangleF area, bool cover)
        {
            float scale = cover ? Math.Max(area.Width / size.Width, area.Height / size.Height) :
                Math.Min(area.Width / size.Width, area.Height / size.Height);
            float w = size.Width * scale, h = size.Height * scale;
            return new RectangleF(area.X + (area.Width - w) / 2, area.Y + (area.Height - h) / 2, w, h);
        }

        private static void DrawCover(Graphics graphics, Image image, RectangleF area)
        {
            var state = graphics.Save();
            graphics.SetClip(area, CombineMode.Intersect);
            graphics.DrawImage(image, Fit(image.Size, area, true));
            graphics.Restore(state);
        }

        private void DrawItem(Graphics graphics, int index, long frame, RectangleF area, bool glow = false, float opacity = 1, Color? tint = null)
        {
            if (items.Count == 0)
            {
                Color[] colors = { Color.CornflowerBlue, Color.MediumOrchid, Color.MediumSeaGreen, Color.Coral, Color.SteelBlue };
                var square = Fit(new Size(1, 1), area, false);
                if (glow && !tint.HasValue)
                {
                    if (placeholderGlowSource == null)
                    {
                        placeholderGlowSource = new Bitmap(1, 1);
                        placeholderGlowSource.SetPixel(0, 0, Color.White);
                    }
                    DrawGlow(graphics, placeholderGlowSource, -1, 0, square, opacity);
                }
                using (var brush = new SolidBrush(Color.FromArgb((int)(255 * opacity), tint ?? colors[index % colors.Length]))) graphics.FillRectangle(brush, square);
                using (var font = new Font("Segoe UI", Math.Max(1f, square.Height / 4), FontStyle.Bold, GraphicsUnit.Pixel))
                using (var center = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                    graphics.DrawString((index + 1).ToString(), font, Brushes.White, square, center);
                return;
            }
            var item = items[index];
            var rect = Fit(item.Size, area, false);
            var image = item.Frame(frame);
            if (glow && !tint.HasValue) DrawGlow(graphics, image, index, item.FrameIndex, rect, opacity);
            if (!tint.HasValue && inputs[index].Background.HasValue)
                using (var fill = new SolidBrush(Color.FromArgb((int)(255 * opacity), inputs[index].Background.Value))) graphics.FillRectangle(fill, rect);
            PaintImage(graphics, image, rect, opacity, tint);
        }

        private float GlowReach() { return (Math.Min(settings.GlowRadius, 1920) + 8) * settings.Height / 1080f; }

        private void DrawGlow(Graphics graphics, Image image, int item, int frame, RectangleF rect, float opacity)
        {
            if (opacity <= 0) return;
            double referenceScale = 1080.0 / settings.Height;
            int width = Math.Max(1, (int)Math.Round(rect.Width * referenceScale));
            int height = Math.Max(1, (int)Math.Round(rect.Height * referenceScale));
            var key = Tuple.Create(item, width, height);
            Tuple<int, Bitmap, int> stamp;
            if (!glowStamps.TryGetValue(key, out stamp) || stamp.Item1 != frame)
            {
                int margin;
                var bitmap = ReelGlow.Make(image, width, height, settings.GlowRadius, settings.GlowIntensity,
                    settings.GlowColor, settings.GlowStyle, 1920, out margin);
                if (stamp != null) stamp.Item2.Dispose();
                else if (glowStamps.Count == 24) ClearGlowStamps();
                glowStamps[key] = stamp = Tuple.Create(frame, bitmap, margin);
            }
            float outputMargin = stamp.Item3 / (float)referenceScale;
            var halo = RectangleF.Inflate(rect, outputMargin, outputMargin);
            var interpolation = graphics.InterpolationMode;
            graphics.InterpolationMode = InterpolationMode.HighQualityBilinear;
            PaintImage(graphics, stamp.Item2, halo, opacity);
            graphics.InterpolationMode = interpolation;
        }

        private void ClearGlowStamps()
        {
            foreach (var stamp in glowStamps.Values) stamp.Item2.Dispose();
            glowStamps.Clear();
        }

        public static int FrameEdge(int opening) { return Math.Max(4, opening / 16); }

        private void DrawFrame(Graphics graphics, long frame, float atX, float atY)
        {
            int opening = FrameOpening;
            int edge = FrameEdge(opening);
            float x = atX - opening / 2f, y = atY - opening / 2f;
            float side = opening + 2 * edge;
            float bottom = y + opening, right = x + opening;
            if (overlay != null)
            {
                graphics.DrawImage(overlay.Frame(frame), new RectangleF(x - edge, y - edge, side, side));
                return;
            }
            Color c = settings.FrameColor;
            using (var baseBrush = new SolidBrush(c))
            using (var light = new SolidBrush(Blend(c, Color.White, .46)))
            using (var dark = new SolidBrush(Blend(c, Color.Black, .53)))
            using (var shine = new SolidBrush(Blend(c, Color.White, .74)))
            {
                graphics.FillRectangle(baseBrush, x - edge, y - edge, side, edge);
                graphics.FillRectangle(baseBrush, x - edge, bottom, side, edge);
                graphics.FillRectangle(baseBrush, x - edge, y, edge, opening);
                graphics.FillRectangle(baseBrush, right, y, edge, opening);
                int px = Math.Max(1, edge / 4);
                graphics.FillRectangle(light, x - edge + px, y - edge, side - 2 * px, px);
                graphics.FillRectangle(light, x - edge, y - edge + px, px, side - 2 * px);
                graphics.FillRectangle(dark, x - edge + px, bottom + edge - px, side - 2 * px, px);
                graphics.FillRectangle(dark, right + edge - px, y - edge + px, px, side - 2 * px);
                graphics.FillRectangle(dark, x - px, y, px, opening);
                graphics.FillRectangle(dark, x, y - px, opening, px);
                graphics.FillRectangle(shine, x - edge + 2 * px, y - edge + px, 3 * px, px);
                graphics.FillRectangle(shine, x - edge + px, y - edge + 2 * px, px, 3 * px);
            }
        }

        private static Color Blend(Color c, Color tint, double ratio)
        {
            return Color.FromArgb((int)(c.R + (tint.R - c.R) * ratio), (int)(c.G + (tint.G - c.G) * ratio),
                (int)(c.B + (tint.B - c.B) * ratio));
        }

        public void Dispose()
        {
            ClearGlowStamps();
            if (placeholderGlowSource != null) placeholderGlowSource.Dispose();
            foreach (var item in items) item.Dispose();
            if (background != null) background.Dispose();
            if (overlay != null) overlay.Dispose();
        }
    }




    internal sealed class ReelFilterControl
    {
        public readonly string Name;
        public readonly int Default, Minimum, Maximum, InputMin, InputMax;
        public readonly string[] Labels;

        public ReelFilterControl(string name, params string[] labels)
            : this(name, 0, 0, labels.Length - 1, labels.Length - 1)
        {
            Labels = labels;
        }

        public ReelFilterControl(string name, int defaults = 100, int minimum = 0, int maximum = 200, int inputMax = 0, int? inputMin = null)
        {
            Name = name;
            Default = defaults;
            Minimum = minimum;
            Maximum = maximum;
            InputMin = inputMin ?? minimum;
            InputMax = inputMax > 0 ? inputMax : maximum == 200 ? 100000 : maximum;
        }
    }

    public sealed class ReelFilterSpec
    {
        public string Style { get; set; }
        public int Strength { get; set; }
        public bool TransparentBorder { get; set; }
        public bool FillFrame { get; set; }
        public bool ShowImperfections { get; set; }
        public Dictionary<string, int> Parameters { get; set; }

        public ReelFilterSpec()
        {
            Strength = 100;
            Parameters = new Dictionary<string, int>();
        }

        internal int Value(ReelFilterControl control)
        {
            int value;
            if (Parameters == null || !Parameters.TryGetValue(control.Name, out value)) return control.Default;
            return Math.Max(control.InputMin, Math.Min(control.InputMax, value));
        }

        internal ReelFilterSpec Copy()
        {
            return new ReelFilterSpec { Style = Style, Strength = Math.Max(0, Strength),
                TransparentBorder = TransparentBorder, FillFrame = FillFrame, ShowImperfections = ShowImperfections,
                Parameters = Parameters == null ?
                    new Dictionary<string, int>() : new Dictionary<string, int>(Parameters) };
        }

        internal bool Active { get { return Strength > 0 && Array.IndexOf(ReelVideoFilter.Choices, Style) > 0; } }
        internal bool CutsBorder { get { return Active && Style == "CRT" && TransparentBorder && !FillFrame && Value(ReelVideoFilter.ControlsFor(Style)[0]) > 0; } }

        public override string ToString() { return Style; }

        internal static ReelFilterSpec[] CopyList(IEnumerable<ReelFilterSpec> filters)
        {
            return filters == null ? new ReelFilterSpec[0] : filters.Where(filter => filter != null &&
                Array.IndexOf(ReelVideoFilter.Choices, filter.Style) > 0).Select(filter => filter.Copy()).ToArray();
        }

        internal static ReelFilterSpec[] FromLegacy(string filter, int strength, bool border)
        {
            string style = ReelVideoFilter.Choices.FirstOrDefault(choice => String.Equals(choice, filter, StringComparison.OrdinalIgnoreCase));
            return CopyList(new[] { new ReelFilterSpec { Style = style, Strength = strength, TransparentBorder = border } });
        }
    }


    internal struct ReelFilterTime
    {
        public readonly long Frame, Length;
        public readonly int Fps;
        public ReelFilterTime(long frame, long length, int fps)
        {
            Length = Math.Max(1, length);
            Frame = frame % Length;
            Fps = fps;
        }

        public double Sweep(double rate)
        {
            double cycles = rate > 0 ? Math.Max(1, Math.Round(Length * rate / Fps)) : 0;
            double phase = Frame / (double)Length * cycles + .32;
            return phase - Math.Floor(phase);
        }
    }


    internal sealed class ReelCompute : IDisposable
    {
        private IntPtr context, queue, program, over, tones, spatial, picture, plate;
        private IntPtr filterInput, filterOutput;
        private Bitmap backdrop;
        private byte[] background, foreground;
        private readonly int width, height, bytes;
        private bool failed;

        private const string Source = @"
            __kernel void composite(__global uchar4 *fg, __global const uchar4 *bg, int count) {
                int i = get_global_id(0);
                if (i >= count) return;
                int4 f = convert_int4(fg[i]), b = convert_int4(bg[i]);
                if (f.w == 255 || b.w == 0) return;
                if (f.w == 0) { fg[i] = bg[i]; return; }
                int remaining = b.w * (255 - f.w);
                int covered = f.w * 255;
                int alpha = covered + remaining;
                int3 rgb = (f.xyz * covered + b.xyz * remaining + alpha / 2) / alpha;
                fg[i] = (uchar4)((uchar)rgb.x, (uchar)rgb.y, (uchar)rgb.z, (uchar)((alpha + 127) / 255));
            }
            __kernel void grade(__global uchar4 *pixels, int count, int kind, int mix, int contrast, int warmth, int brightness) {
                int i = get_global_id(0);
                if (i >= count) return;
                int4 source = convert_int4(pixels[i]);
                int3 target;
                if (kind == 0) {
                    long3 levels = ((convert_long3(source.xyz) - 128) * contrast + 12800) * brightness / 10000;
                    target = convert_int3(clamp(levels, (long3)(0), (long3)(255)));
                } else {
                    int light = (29 * source.x + 150 * source.y + 77 * source.z) >> 8;
                    int level = 128 + (light - 128) * contrast / 256;
                    if (kind == 2) {
                        level = clamp(level, 0, 255);
                        target = (int3)(level * (100 - warmth / 2) / 100, level, level * (100 + warmth / 2) / 100);
                    } else target = (int3)(level);
                }
                target = clamp(target, 0, 255);
                int3 mixed = (source.xyz * (256 - mix) + target * mix + 128) >> 8;
                pixels[i] = (uchar4)((uchar)mixed.x, (uchar)mixed.y, (uchar)mixed.z, (uchar)source.w);
            }

            int srcindex(int x, int y, int w, int h) {
                return clamp(y, 0, h - 1) * w + clamp(x, 0, w - 1);
            }
            int luma(int4 c) { return (29 * c.x + 150 * c.y + 77 * c.z) >> 8; }
            int3 mix3(int3 a, int3 b, int amount) {
                return (a * (256 - amount) + clamp(b, 0, 255) * amount + 128) >> 8;
            }
            uint noisehash(uint value) {
                value ^= value >> 16;
                value *= 0x7feb352du;
                value ^= value >> 15;
                value *= 0x846ca68bu;
                return value ^ (value >> 16);
            }
            float foilpattern(int pattern, float u, float v) {
                float x = u - .5f, y = v - .5f;
                if (pattern == 1) return sqrt(x*x + y*y) * 2.4f;
                if (pattern == 2) return .55f * (sin(u*15) + cos(v*16));
                if (pattern == 3) return (atan2(y, x) + 3.14159265f) / 6.28318531f;
                if (pattern == 4) return u + .5f * sin(v*10 + sin(u*12));
                return u + v*.73f;
            }

            int glasspixel(int4 base, int seed, uint random, float coverage) {
                if (coverage <= 0) return 0;
                float3 bgr = convert_float3(base.xyz) / 255;
                float hi = fmax(bgr.x, fmax(bgr.y, bgr.z)), lo = fmin(bgr.x, fmin(bgr.y, bgr.z));
                float range = hi - lo, light = luma(base) / 255.0f;
                int mode = seed & 7, selected;
                if (mode == 0) {
                    if (range <= .02f) return 0;
                    float hue = (hi == bgr.z ? (bgr.y - bgr.x) / range :
                        hi == bgr.y ? 2 + (bgr.x - bgr.z) / range : 4 + (bgr.z - bgr.y) / range) / 6;
                    if (hue < 0) hue++;
                    int pick = (seed >> 3) & 7;
                    float center = pick == 0 ? .55f : pick == 1 ? .33f : pick == 2 ? .035f : pick == 3 ? .83f : .16f;
                    float distance = fabs(hue - center);
                    selected = fmin(distance, 1 - distance) <= .025f + .475f * (seed >> 6) / 100;
                } else selected = mode == 1 ? light > .52f : mode == 2 ? light < .40f : mode == 3 ? range > .32f : 1;
                return selected && (coverage >= 1 || (random & 65535) < coverage * 65536);
            }

            __kernel void spatial(__global const uchar4 *src, __global uchar4 *dst, int w, int h, int op,
                int a, int b, int c, int mix, float first, float second, float third, float zoom, int seed) {
                int i = get_global_id(0);
                if (i >= w * h) return;
                int x = i % w, y = i / w;
                int4 base = convert_int4(src[i]), output = base;
                if (op == 0) {
                    float nx = ((float)x + .5f) * 2 / w - 1, ny = ((float)y + .5f) * 2 / h - 1;
                    float radius = nx * nx + ny * ny;
                    float scale = zoom * (1 / (1 + .064f * first) + .135f * radius * first * zoom * zoom);
                    float sx = nx * scale, sy = ny * scale;
                    if (sx < -1 || sx >= 1 || sy < -1 || sy >= 1) output = (int4)(0, 0, 0, a);
                    else {
                        output = convert_int4(src[srcindex((int)((sx + 1) * w / 2), (int)((sy + 1) * h / 2), w, h)]);
                        float scan = y % b == b - 1 ? 1 / (1 + .43f * second) : 1;
                        output.xyz = output.xyz * (int)(255 * scan / (1 + .19f * third * radius)) / 255;
                        if (c != 0 && output.w != 0) {
                            int distance = abs(y - mix), band = max(1, h / 15);
                            int pulse = max(0, band - min(distance, h - distance)) * 23 / band;
                            int noise = (int)(noisehash((uint)i ^ (uint)seed) % 17) - 8;
                            int phosphor = (x + (y / 3) % 2) % 3;
                            int3 shadow = (int3)(pulse) + (int3)(phosphor == 0 ? 0 : 17,
                                phosphor == 1 ? 0 : 17, phosphor == 2 ? 0 : 17);
                            output.xyz = clamp(output.xyz + c * (noise - output.xyz * shadow / 255) / 100, 0, 255);
                        }
                    }
                } else if (op == 1) {
                    int4 origin = convert_int4(src[srcindex(x - x % a + a / 2, y - y % a + a / 2, w, h)]);
                    output = (base * (256 - mix) + origin * mix + 128) >> 8;
                } else if (op == 2) {
                    float fx = ((float)x + .5f) * 2 / w - 1, fy = ((float)y + .5f) * 2 / h - 1;
                    int dx = (int)rint(first * (1 - second + fx * second));
                    int dy = (int)rint(first * fy * second * h / w);
                    uchar4 blue = src[srcindex(x - dx, y - dy, w, h)], red = src[srcindex(x + dx, y + dy, w, h)];
                    uchar4 mid = src[srcindex(x + (int)(dx * third), y - (int)(dy * third), w, h)];
                    if (base.w != 0) output = (int4)(blue.w ? blue.x : base.x, mid.w ? mid.y : base.y, red.w ? red.z : base.z, base.w);
                } else if (op == 3) {
                    float nx = ((x % a) + .5f) / a * 2 - 1, ny = ((y % a) + .5f) / a * 2 - 1;
                    float intensity = third * (second + (1 - second) * fmax(0.0f, 1 - (nx * nx + ny * ny) / (first * first)));
                    int4 center = convert_int4(src[srcindex(x - x % a + a / 2, y - y % a + a / 2, w, h)]);
                    output.xyz = mix3(base.xyz, convert_int3(convert_float3(center.xyz) * intensity), mix);

                } else if (op == 5) {
                    int soft = a, lag = b, interlace = c;
                    int tracking = (int)third;
                    int shift = (int)(tracking * sin((float)y * 121 / h));
                    if (y * 100 / h > 92) shift += tracking;
                    int4 origin = convert_int4(src[srcindex(x + shift, y, w, h)]);
                    int4 l = convert_int4(src[srcindex(x + shift - soft, y, w, h)]);
                    int4 r = convert_int4(src[srcindex(x + shift + soft, y, w, h)]);
                    int4 chroma = convert_int4(src[srcindex(x + shift - lag, y, w, h)]);
                    if (chroma.w == 0) chroma = origin;
                    int light = (luma(l) + 2 * luma(origin) + luma(r)) / 4;
                    int field = (y / max(1, h / 450) % 2 == 1) ? interlace : 0;
                    output.xyz = mix3(base.xyz, light + chroma.xyz - luma(chroma) - field, mix);
                    output.w = (base.w * (256 - mix) + origin.w * mix + 128) >> 8;
                } else if (op == 6) {
                    int grid = max(4, h / 10), band = max(6, h / 20), stroke = max(1, h / 520);
                    int midpoint = min(h - 1, (y / band) * band + band / 2);
                    int signal = luma(convert_int4(src[srcindex(x, midpoint, w, h)]));
                    int line = midpoint + (128 - signal) * (band - 2) / 300;
                    int gap = abs(y - line);
                    int emitted = gap <= stroke ? a : max(0, c - gap * c / max(2, band / 2));
                    int overlay = (x % grid < stroke || y % grid < stroke) ? b : 0;
                    int light = luma(base);
                    output.xyz = mix3(base.xyz, (int3)(6 + light / 7 + emitted / 3,
                        12 + light * 3 / 5 + emitted + overlay, 5 + light / 10 + emitted / 5), mix);
                } else if (op >= 8 && op <= 12) {
                    int signal = luma(base), phosphor = max(1, w / 960);
                    int3 colors = base.xyz;
                    if (op == 8) {
                        int grid = max(2, h / 150);
                        int band = ((signal * (a - 1) + 127) / 255) * 255 / (a - 1);
                        int darken = (x % grid == grid - 1 || y % grid == grid - 1) ? b : 0;
                        colors = (int3)(18, 49, 20) + (int3)(88, 162, 172) * band / 255 - darken;
                    } else if (op == 9) {
                        int amber = (int)(signal * second);
                        colors = (int3)(amber - (int)(amber * .89f * first), amber - (int)(amber * .33f * first),
                            amber + (int)(amber * .125f * first));
                        if (y % phosphor == 0 && y / phosphor % 3 == 2) colors -= (int3)(0, a * 2 / 3, a);
                    } else if (op == 10) {
                        int channel = x / phosphor % 3;
                        int scan = y / phosphor % 4 == 3 ? (int)((26 + a / 5) * first) : 0;
                        int3 saturation = signal + convert_int3(convert_float3(base.xyz - signal) * second);
                        int3 mask = (int3)(channel == 2 ? 256 + a / 3 : 256 - a,
                            channel == 1 ? 256 + a / 3 : 256 - a, channel == 0 ? 256 + a / 3 : 256 - a);
                        colors = saturation * mask / 256 - scan;
                    } else if (op == 11) {
                        int level = clamp(128 + (signal - 128) * a / 256, 0, 255);
                        int bright = level >= 128, shade = bright ? (level - 128) * 2 : level * 2;
                        colors = bright ? (int3)(144, 45, 229) + (int3)(81, 200, -181) * shade / 255 :
                            (int3)(42, 10, 11) + (int3)(102, 35, 218) * shade / 255;
                        colors = level + convert_int3(convert_float3(colors - level) * first);
                    } else {
                        int dx = x % a - a / 2, dy = y % a - a / 2;
                        int paper = ((long)dx * dx + (long)dy * dy) * 512L < (255 - signal) * (long)a * a / 2 ? c : 255;
                        colors = ((base.xyz * b + 127) / 255) * paper / b;
                    }
                    output.xyz = mix3(base.xyz, colors, mix);
                } else if (op >= 13 && op <= 17) {
                    float u = (x + .5f) / w, v = (y + .5f) / h, phase = zoom;
                    if (op == 14 || op == 15) {
                        float sx, sy;
                        if (op == 14) {
                            float dx = (u - .5f) * w / h, dy = v - .5f;
                            float angle = atan2(dy, dx) / first + phase;
                            float fold = angle - floor(angle);
                            angle = fmin(fold, 1 - fold) * first + .22f;
                            float radius = sqrt(dx * dx + dy * dy) / second;
                            sx = .5f + cos(angle) * radius * h / w;
                            sy = .5f + sin(angle) * radius;
                        } else {
                            sx = u + second * sin(v * first + phase + .8f * sin(u * first * .61f)) * h / w;
                            sy = v + second * .7f * sin(u * first - phase + .7f * cos(v * first * .52f));
                        }
                        int4 origin = convert_int4(src[srcindex((int)(sx * w), (int)(sy * h), w, h)]);
                        int shine = op == 15 ? (int)(pown(.5f + .5f * sin((sx + sy) * first + phase), 4) * third * luma(origin) * .46f) : 0;
                        output.xyz = mix3(base.xyz, origin.xyz + shine, mix);
                        output.w = (base.w * (256 - mix) + origin.w * mix + 128) >> 8;
                    } else if (base.w != 0) {
                        int signal = luma(base);
                        int3 colors;
                        if (op == 13) {
                            int edge = abs(luma(convert_int4(src[srcindex(x+a,y,w,h)])) - luma(convert_int4(src[srcindex(x-a,y,w,h)]))) +
                                       abs(luma(convert_int4(src[srcindex(x,y+a,w,h)])) - luma(convert_int4(src[srcindex(x,y-a,w,h)])));
                            float ink = fmin(1.0f, edge * first / 180);
                            float grid = x % c < a || y % c < a ? 27 * second : 0;
                            colors = convert_int3((float3)(32 + signal * .36f + ink * 172 + grid,
                                13 + base.y * third * .32f + ink * 205 + grid,
                                5 + base.z * third * .42f + ink * 136 + grid * .47f));
                        } else if (op == 16) {
                            float band = u - (.39f + .47f * cos(phase)) + .23f * (v - .5f);
                            float leak = fmax(0.0f, 1 - fabs(band) / second);
                            float flare = first * leak * leak;
                            int grain = ((int)(noisehash((uint)i ^ (uint)seed) % 31) - 15) * b / 15;
                            colors = convert_int3(convert_float3(base.xyz) +
                                convert_float3(255 - base.xyz) * flare * (float3)(.22f, .58f, 1.0f)) + grain;
                        } else {
                            float pattern = foilpattern(a, u, v);
                            float angle = (pattern + signal / 765.0f) * second + phase;
                            float specular = pown(.5f + .5f * sin(6 * pattern - phase), 6) * third;
                            float3 tint = signal * (.58f + .45f * cos(angle + (float3)(0, 2.0944f, 4.1888f)));
                            float3 original = convert_float3(base.xyz);
                            colors = convert_int3(original + (tint - original) * first + (65 + signal * .38f) * specular);
                        }
                        output.xyz = mix3(base.xyz, colors, mix);
                    }
                } else if (op >= 18 && op <= 20) {
                    float size = (float)min(w,h) / c;
                    float gx = (x+.5f)/size, gy = (y+.5f)/size;
                    if (b == 1) gx += ((int)gy & 1) * .5f;
                    int cx = (int)floor(gx), cy = (int)floor(gy);
                    uint random = noisehash((uint)cx * 73856093u ^ (uint)cy * 19349663u);
                    if (op != 20 || glasspixel(base, seed, random, zoom)) {
                        float u = gx - cx - .5f, v = gy - cy - .5f;
                        if (a == 0) {
                            const float hh = 1.7320508f;
                            float hx = gx-floor(gx+.5f), hy = gy-hh*floor(gy/hh+.5f);
                            float ox = gx-.5f-floor(gx), oy = gy-hh*(.5f+floor(gy/hh));
                            int offset = ox*ox+oy*oy < hx*hx+hy*hy;
                            u = offset ? ox : hx; v = offset ? oy : hy;
                        }
                        if (b == 2) { u += ((random & 255) / 255.0f - .5f)*.33f;
                            v += (((random >> 8) & 255) / 255.0f - .5f)*.33f; }
                        float spin = b == 3 ? atan2(y-h*.5f,x-w*.5f) : 0;
                        float faces = a == 0 ? 6 : a == 1 ? 4 : a == 2 ? 3 : 3 + random % 5;
                        float slice = 6.28318531f / faces;
                        float side = floor((atan2(v,u) + spin) / slice + .5f) * slice - spin;
                        float nx = cos(side), ny = sin(side);
                        float bevel = clamp((u*nx + v*ny - .23f)*4.2f, 0.0f, 1.0f);
                        float depth = .65f;
                        if (op == 20) {
                            int hi = max(base.x,max(base.y,base.z)), lo = min(base.x,min(base.y,base.z));
                            depth = .22f + .52f*luma(base)/255 + .26f*(hi-lo)/255;
                        }
                        float shift = size*first*depth;
                        float dx = op == 19 ? -u*1.75f + nx*.9f : nx*(.22f+.65f*bevel)-.38f*u;
                        float dy = op == 19 ? -v*1.75f + ny*.9f : ny*(.22f+.65f*bevel)-.38f*v;
                        int4 origin = convert_int4(src[srcindex((int)(x+shift*dx),(int)(y+shift*dy),w,h)]);
                        uchar4 blue = src[srcindex((int)(x+shift*(dx-nx*.21f)),(int)(y+shift*(dy-ny*.21f)),w,h)];
                        uchar4 red = src[srcindex((int)(x+shift*(dx+nx*.21f)),(int)(y+shift*(dy+ny*.21f)),w,h)];
                        float intensity = .5f+.5f*(nx*cos(third)+ny*sin(third));
                        int flare = (int)(second*(bevel*68*intensity+32*pown(intensity,4)));
                        int shade = (int)(second*bevel*(1-intensity)*42);
                        int3 tones = (int3)((blue.w ? blue.x : origin.x) + flare - shade/2,
                            origin.y + flare*4/5 - shade, (red.w ? red.z : origin.z) + flare*2/3 - shade);
                        output.xyz = mix3(base.xyz, tones, mix);
                        output.w = (base.w*(256-mix)+origin.w*mix+128) >> 8;
                    }
                } else {
                    float row = (float)y / h;
                    float jitter = .0013f * sin(row * 71) + .001f * sin(row * 263);
                    if (y > h * .91f) jitter += .004f * sin(row * 320);
                    int shift = (int)rint(clamp(w * first * jitter, (float)-w, (float)w));
                    int center = clamp(x + shift, 0, w - 1);
                    output = convert_int4(src[srcindex(center, y, w, h)]);
                    uchar4 cool = src[srcindex(center - a, y, w, h)], warm = src[srcindex(center + a, y, w, h)];
                    int noise = ((((x * 29 + y * 17) ^ (x * 11 + y * 37)) % 13) - 6) * b / 6;
                    output.x = clamp((output.x * (256 - c) + (cool.w ? (int)cool.x : output.x) * c) / 256 + noise, 0, 255);
                    output.y = clamp(output.y + noise, 0, 255);
                    output.z = clamp((output.z * (256 - c) + (warm.w ? (int)warm.z : output.z) * c) / 256 + noise, 0, 255);
                }
                dst[i] = convert_uchar4(output);
            }";

        private ReelCompute(int width, int height)
        {
            this.width = width; this.height = height; bytes = checked(width * height * 4);
        }

        public static ReelCompute TryCreate(int width, int height)
        {
            try
            {
                uint count;
                if (clGetPlatformIDs(0, null, out count) != 0 || count == 0) return null;
                var platforms = new IntPtr[count];
                Check(clGetPlatformIDs(count, platforms, out count));
                foreach (var platform in platforms)
                {
                    uint total;
                    if (clGetDeviceIDs(platform, 4, 0, null, out total) != 0 || total == 0) continue;
                    var candidates = new IntPtr[total];
                    if (clGetDeviceIDs(platform, 4, total, candidates, out total) != 0) continue;
                    foreach (var candidate in candidates)
                    {
                        var device = new ReelCompute(width, height);
                        bool initialized = false;
                        try
                        {
                            device.Initialize(new[] { candidate });
                            initialized = true;
                            return device;
                        }
                        catch (InvalidOperationException) { }
                        finally { if (!initialized) device.Dispose(); }
                    }
                }
            }
            catch (DllNotFoundException) { }
            catch (EntryPointNotFoundException) { }
            catch (InvalidOperationException) { }
            catch (BadImageFormatException) { }
            return null;
        }

        private void Initialize(IntPtr[] device)
        {
            int error;
            context = clCreateContext(IntPtr.Zero, 1, device, IntPtr.Zero, IntPtr.Zero, out error); Check(error);
            queue = clCreateCommandQueue(context, device[0], 0, out error); Check(error);
            program = clCreateProgramWithSource(context, 1, new[] { Source }, IntPtr.Zero, out error); Check(error);
            Check(clBuildProgram(program, 0, IntPtr.Zero, null, IntPtr.Zero, IntPtr.Zero));
            over = clCreateKernel(program, "composite", out error); Check(error);
            tones = clCreateKernel(program, "grade", out error); Check(error);
            spatial = clCreateKernel(program, "spatial", out error); Check(error);
            picture = clCreateBuffer(context, 1, (UIntPtr)bytes, IntPtr.Zero, out error); Check(error);
            plate = clCreateBuffer(context, 1, (UIntPtr)bytes, IntPtr.Zero, out error); Check(error);
            backdrop = new Bitmap(width, height, PixelFormat.Format32bppArgb);
            background = new byte[bytes]; foreground = new byte[bytes];
        }

        public bool Draw(ReelPlan plan, long frame, Bitmap output, Graphics scene, int nativeWidth, int nativeHeight)
        {
            if (failed) return false;
            try
            {
                using (var graphics = Graphics.FromImage(backdrop))
                {
                    graphics.Clear(Color.Transparent);
                    graphics.ScaleTransform((float)width / nativeWidth, (float)height / nativeHeight);
                    plan.DrawBase(graphics, frame);
                }
                scene.Clear(Color.Transparent);
                plan.Draw(scene, frame, false);
                Copy(output, foreground, false);
                Copy(backdrop, background, false);
                Write(picture, foreground);
                Write(plate, background);
                Arg(over, 0, picture); Arg(over, 1, plate); Arg(over, 2, width * height);
                Enqueue(over);
                Read(picture, foreground);
                Copy(output, foreground, true);
                return true;
            }
            catch (InvalidOperationException) { failed = true; return false; }
        }

        public bool ApplyFilters(byte[] pixels, ReelVideoFilter[] filters, int start, int end, ReelFilterTime time)
        {
            if (failed) return false;
            try
            {
                filterInput = picture;
                filterOutput = plate;
                Write(filterInput, pixels);
                for (int i = start; i < end; i++) filters[i].Compute(this, time);
                Read(filterInput, foreground);
                Buffer.BlockCopy(foreground, 0, pixels, 0, bytes);
                return true;
            }
            catch (InvalidOperationException) { failed = true; return false; }
        }

        public void Grade(int kind, int mix, int contrast, int warmth, int brightness)
        {
            Arg(tones, 0, filterInput); Arg(tones, 1, width * height); Arg(tones, 2, kind);
            Arg(tones, 3, mix); Arg(tones, 4, contrast); Arg(tones, 5, warmth); Arg(tones, 6, brightness);
            Enqueue(tones);
        }

        public void Spatial(int kind, int a, int b, int c, int mix, double first, double second, double third,
            double zoom = 1, int seed = 0)
        {
            Arg(spatial, 0, filterInput); Arg(spatial, 1, filterOutput); Arg(spatial, 2, width); Arg(spatial, 3, height); Arg(spatial, 4, kind);
            Arg(spatial, 5, a); Arg(spatial, 6, b); Arg(spatial, 7, c); Arg(spatial, 8, mix);
            Arg(spatial, 9, (float)first); Arg(spatial, 10, (float)second); Arg(spatial, 11, (float)third);
            Arg(spatial, 12, (float)zoom); Arg(spatial, 13, seed);
            Enqueue(spatial);
            var previous = filterInput;
            filterInput = filterOutput;
            filterOutput = previous;
        }

        private void Copy(Bitmap bitmap, byte[] pixels, bool into)
        {
            var bits = bitmap.LockBits(new Rectangle(0, 0, width, height), into ? ImageLockMode.WriteOnly : ImageLockMode.ReadOnly,
                PixelFormat.Format32bppArgb);
            try
            {
                if (into) Marshal.Copy(pixels, 0, bits.Scan0, bytes);
                else Marshal.Copy(bits.Scan0, pixels, 0, bytes);
            }
            finally { bitmap.UnlockBits(bits); }
        }

        private void Write(IntPtr buffer, byte[] data)
        {
            Check(clEnqueueWriteBuffer(queue, buffer, 1, UIntPtr.Zero, (UIntPtr)bytes, data, 0, IntPtr.Zero, IntPtr.Zero));
        }

        private void Enqueue(IntPtr kernel)
        {
            Check(clEnqueueNDRangeKernel(queue, kernel, 1, IntPtr.Zero, new[] { (UIntPtr)(width * height) },
                IntPtr.Zero, 0, IntPtr.Zero, IntPtr.Zero));
        }

        private void Read(IntPtr buffer, byte[] result)
        {
            Check(clEnqueueReadBuffer(queue, buffer, 1, UIntPtr.Zero, (UIntPtr)bytes, result, 0, IntPtr.Zero, IntPtr.Zero));
        }

        private static void Arg(IntPtr kernel, uint index, float value)
        {
            Check(clSetKernelArg(kernel, index, (UIntPtr)4, ref value));
        }
        private static void Arg(IntPtr kernel, uint index, int value)
        {
            Check(clSetKernelArg(kernel, index, (UIntPtr)4, ref value));
        }
        private static void Arg(IntPtr kernel, uint index, IntPtr value)
        {
            Check(clSetKernelArg(kernel, index, (UIntPtr)IntPtr.Size, ref value));
        }
        private static void Check(int error)
        {
            if (error != 0) throw new InvalidOperationException("OpenCL error " + error + ".");
        }
        public void Dispose()
        {
            if (backdrop != null) backdrop.Dispose();
            if (plate != IntPtr.Zero) clReleaseMemObject(plate);
            if (picture != IntPtr.Zero) clReleaseMemObject(picture);
            if (tones != IntPtr.Zero) clReleaseKernel(tones);
            if (over != IntPtr.Zero) clReleaseKernel(over);
            if (spatial != IntPtr.Zero) clReleaseKernel(spatial);
            if (program != IntPtr.Zero) clReleaseProgram(program);
            if (queue != IntPtr.Zero) clReleaseCommandQueue(queue);
            if (context != IntPtr.Zero) clReleaseContext(context);
        }

        [DllImport("OpenCL.dll")] private static extern int clGetPlatformIDs(uint num, [Out] IntPtr[] platforms, out uint total);
        [DllImport("OpenCL.dll")] private static extern int clGetDeviceIDs(IntPtr platform, ulong type, uint num, [Out] IntPtr[] devices, out uint total);
        [DllImport("OpenCL.dll")] private static extern IntPtr clCreateContext(IntPtr properties, uint num, IntPtr[] devices, IntPtr callback, IntPtr user, out int error);
        [DllImport("OpenCL.dll")] private static extern IntPtr clCreateCommandQueue(IntPtr context, IntPtr device, ulong flags, out int error);
        [DllImport("OpenCL.dll", CharSet = CharSet.Ansi)] private static extern IntPtr clCreateProgramWithSource(IntPtr context, uint count,
            [MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.LPStr)] string[] strings, IntPtr lengths, out int error);
        [DllImport("OpenCL.dll", CharSet = CharSet.Ansi)] private static extern int clBuildProgram(IntPtr program, uint count, IntPtr devices, string options, IntPtr callback, IntPtr user);
        [DllImport("OpenCL.dll", CharSet = CharSet.Ansi)] private static extern IntPtr clCreateKernel(IntPtr program, string name, out int error);
        [DllImport("OpenCL.dll")] private static extern IntPtr clCreateBuffer(IntPtr context, ulong flags, UIntPtr size, IntPtr host, out int error);
        [DllImport("OpenCL.dll")] private static extern int clSetKernelArg(IntPtr kernel, uint index, UIntPtr size, ref IntPtr value);
        [DllImport("OpenCL.dll")] private static extern int clSetKernelArg(IntPtr kernel, uint index, UIntPtr size, ref int value);
        [DllImport("OpenCL.dll")] private static extern int clSetKernelArg(IntPtr kernel, uint index, UIntPtr size, ref float value);
        [DllImport("OpenCL.dll")] private static extern int clEnqueueWriteBuffer(IntPtr queue, IntPtr buffer, uint blocking, UIntPtr offset, UIntPtr size,
            byte[] data, uint count, IntPtr waits, IntPtr handle);
        [DllImport("OpenCL.dll")] private static extern int clEnqueueReadBuffer(IntPtr queue, IntPtr buffer, uint blocking, UIntPtr offset, UIntPtr size,
            [Out] byte[] data, uint count, IntPtr waits, IntPtr handle);
        [DllImport("OpenCL.dll")] private static extern int clEnqueueNDRangeKernel(IntPtr queue, IntPtr kernel, uint dimension,
            IntPtr offset, UIntPtr[] size, IntPtr local, uint count, IntPtr waits, IntPtr handle);
        [DllImport("OpenCL.dll")] private static extern int clReleaseMemObject(IntPtr item);
        [DllImport("OpenCL.dll")] private static extern int clReleaseKernel(IntPtr item);
        [DllImport("OpenCL.dll")] private static extern int clReleaseProgram(IntPtr item);
        [DllImport("OpenCL.dll")] private static extern int clReleaseCommandQueue(IntPtr item);
        [DllImport("OpenCL.dll")] private static extern int clReleaseContext(IntPtr item);
    }

    internal sealed class ReelFilterChain
    {
        private readonly ReelVideoFilter[] stages;
        public bool HasAcceleratedStages { get { return stages.Any(stage => stage.Accelerated); } }

        public ReelFilterChain(IEnumerable<ReelFilterSpec> filters, int width, int height, bool webm)
        {
            var active = filters.Where(filter => filter.Active).ToArray();
            byte[] scratch = active.Any(filter => ReelVideoFilter.NeedsScratch(filter.Style)) ?
                new byte[width * height * 4] : null;
            stages = active.Select(filter => new ReelVideoFilter(filter, width, height, webm, scratch)).ToArray();
        }

        public void Apply(byte[] pixels, ReelFilterTime time, ReelCompute gpu = null)
        {
            int next = 0;
            while (next < stages.Length)
            {
                int start = next++;
                if (gpu != null && stages[start].Accelerated)
                {
                    while (next < stages.Length && stages[next].Accelerated) next++;
                    if (gpu.ApplyFilters(pixels, stages, start, next, time)) continue;
                }
                for (int i = start; i < next; i++) stages[i].Apply(pixels, time);
            }
        }

        public static string Key(IEnumerable<ReelFilterSpec> filters)
        {
            return String.Join("|", filters.Select(filter => filter.Style + ":" + filter.Strength + ":" + filter.TransparentBorder +
                ":" + filter.FillFrame + ":" + filter.ShowImperfections + ":" + String.Join(",", ReelVideoFilter.ControlsFor(filter.Style).Select(control => filter.Value(control)))));
        }
    }

    internal sealed class ReelVideoFilter
    {
        private enum Effect
        {
            None, Crt, Vhs, HandheldLcd, AmberTerminal, ArcadeRgb, Synthwave, ComicPrint, Grayscale, Sepia, Pixelate,
            HomeVideo, Oscilloscope, Refraction, Bloom, Glitch, LabOscilloscope, LaserShow, LedWall, BrightnessContrast,
            NeonBlueprint, PrismMirror, LiquidGlass, FilmBurn, HolographicFoil, ThroughCrystal, CrystalReflection, GlassInclusions
        }

        public static readonly string[] Choices =
        {
            "None", "CRT", "VHS", "Handheld LCD", "Amber terminal", "Arcade RGB", "Synthwave",
            "Comic print", "Grayscale", "Sepia", "Pixelate", "90s home video", "Oscilloscope", "Lens refraction", "Bloom", "Glitch",
            "Laboratory oscilloscope", "Laser Show", "LED wall", "Brightness and contrast",
            "Neon blueprint", "Prism mirror", "Liquid glass", "Film burn", "Holographic foil",
            "Through a crystal", "Crystal reflection", "Glass inclusions"
        };

        private static ReelFilterControl[] CrystalControls(bool selective)
        {
            var controls = new List<ReelFilterControl>
            {
                new ReelFilterControl("Facet shape", "Hexagons", "Square bevels", "Triangles", "Broken shards"),
                new ReelFilterControl("Facet arrangement", "Aligned", "Staggered", "Scattered", "Radial"),
                new ReelFilterControl("Facets across short edge", 8, 2, 24, 128),
                new ReelFilterControl("Refraction (%)", 100), new ReelFilterControl("Light intensity (%)", 72),
                new ReelFilterControl("Light motion (%)", 48)
            };
            if (selective)
                controls.AddRange(new[] {
                    new ReelFilterControl("Glass selection", "Selected hue", "Highlights", "Shadows", "Saturated colors", "All colors (depth from color)"),
                    new ReelFilterControl("Hue", "Blue / cyan", "Green", "Red / orange", "Magenta", "Yellow"),
                    new ReelFilterControl("Hue spread (%)", 32, 0, 100),
                    new ReelFilterControl("Coverage (%)", 100, 0, 100)
                });
            return controls.ToArray();
        }


        private static readonly Dictionary<string, ReelFilterControl[]> Parameters = new Dictionary<string, ReelFilterControl[]>
        {
            { "CRT", new[] { new ReelFilterControl("Curvature"), new ReelFilterControl("Scanlines"), new ReelFilterControl("Vignette"),
                new ReelFilterControl("Imperfection intensity (%)", 35, 0, 100, 200) } },
            { "VHS", new[] { new ReelFilterControl("Tracking"), new ReelFilterControl("Color bleed"), new ReelFilterControl("Noise") } },
            { "Handheld LCD", new[] { new ReelFilterControl("Palette steps", 4, 2, 12, 256), new ReelFilterControl("Pixel grid") } },
            { "Amber terminal", new[] { new ReelFilterControl("Warmth"), new ReelFilterControl("Scanlines"), new ReelFilterControl("Brightness") } },
            { "Arcade RGB", new[] { new ReelFilterControl("RGB mask"), new ReelFilterControl("Scanlines"), new ReelFilterControl("Saturation") } },
            { "Synthwave", new[] { new ReelFilterControl("Palette"), new ReelFilterControl("Contrast") } },
            { "Comic print", new[] { new ReelFilterControl("Color steps", 6, 2, 16, 256), new ReelFilterControl("Halftone ink"), new ReelFilterControl("Dot size") } },
            { "Grayscale", new[] { new ReelFilterControl("Contrast") } },
            { "Sepia", new[] { new ReelFilterControl("Warmth"), new ReelFilterControl("Contrast") } },
            { "Pixelate", new[] { new ReelFilterControl("Block size"), new ReelFilterControl("Blend") } },
            { "90s home video", new[] { new ReelFilterControl("Softness"), new ReelFilterControl("Chroma lag"), new ReelFilterControl("Interlacing"), new ReelFilterControl("Tracking") } },
            { "Oscilloscope", new[] { new ReelFilterControl("Trace brightness"), new ReelFilterControl("Grid"), new ReelFilterControl("Afterglow") } },
            { "Lens refraction", new[] { new ReelFilterControl("Channel separation"), new ReelFilterControl("Radial falloff", 100, 0, 100), new ReelFilterControl("Green offset", 0) } },
            { "Bloom", new[] { new ReelFilterControl("Highlight threshold", 65, 0, 100), new ReelFilterControl("Radius"), new ReelFilterControl("Soft knee", 35, 0, 100) } },
            { "Glitch", new[] { new ReelFilterControl("Block shift"), new ReelFilterControl("Color split"), new ReelFilterControl("Density", 55, 0, 100), new ReelFilterControl("Hold frames", 3, 1, 60, 100000),
                new ReelFilterControl("Motion smoothing (%)", 15, 0, 100), new ReelFilterControl("Choppiness (%)", 65, 0, 100, 1000) } },
            { "Laboratory oscilloscope", new[] { new ReelFilterControl("Sweep speed (%)"), new ReelFilterControl("Persistence (%)"),
                new ReelFilterControl("Scan lines", 90, 12, 180, 8192, 1), new ReelFilterControl("Spot brightness (%)") } },
            { "Laser Show", new[] { new ReelFilterControl("Sweep speed (%)"), new ReelFilterControl("Persistence (%)"),
                new ReelFilterControl("Scan lines", 68, 12, 180, 8192, 1), new ReelFilterControl("Spot brightness (%)"),
                new ReelFilterControl("Color cycling (%)", 35, 0, 100) } },
            { "LED wall", new[] { new ReelFilterControl("Pixel pitch"), new ReelFilterControl("Dot spread"),
                new ReelFilterControl("Diffusion"), new ReelFilterControl("Brightness") } },
            { "Brightness and contrast", new[] { new ReelFilterControl("Brightness (%)"), new ReelFilterControl("Contrast (%)") } },
            { "Neon blueprint", new[] { new ReelFilterControl("Outline intensity (%)", 100), new ReelFilterControl("Grid intensity (%)", 38),
                new ReelFilterControl("Retain source color (%)", 28, 0, 100) } },
            { "Prism mirror", new[] { new ReelFilterControl("Mirror segments", 6, 2, 24, 128),
                new ReelFilterControl("Zoom (%)", 105, 50, 200, 400, 10), new ReelFilterControl("Rotation speed (%)", 55) } },
            { "Liquid glass", new[] { new ReelFilterControl("Refraction depth (%)", 85), new ReelFilterControl("Ripples", 5, 1, 24, 80),
                new ReelFilterControl("Motion speed (%)", 68), new ReelFilterControl("Caustic highlights (%)", 45) } },
            { "Film burn", new[] { new ReelFilterControl("Light leak (%)", 95), new ReelFilterControl("Leak width (%)", 70),
                new ReelFilterControl("Film grain (%)", 38), new ReelFilterControl("Motion speed (%)", 38) } },
            { "Holographic foil", new[] { new ReelFilterControl("Foil color (%)", 85), new ReelFilterControl("Rainbow bands", 3, 1, 12, 64),
                new ReelFilterControl("Sheen speed (%)", 45), new ReelFilterControl("Reflectivity (%)", 70),
                new ReelFilterControl("Pattern", "Diagonal bands", "Radial rings", "Crosshatch", "Fan rays", "Oil slick") } },
            { "Through a crystal", CrystalControls(false) },
            { "Crystal reflection", CrystalControls(false) },
            { "Glass inclusions", CrystalControls(true) }
        };

        public static string Describe(string style)
        {
            switch (style)
            {
                case "Neon blueprint": return "Trace the image in bright cyan on a dark technical grid.";
                case "Prism mirror": return "Fold the frame into rotating, mirrored kaleidoscope segments.";
                case "Liquid glass": return "Bend the image through moving ripples and add bright caustic streaks.";
                case "Film burn": return "Sweep warm light leaks and animated grain across the frame.";
                case "Holographic foil": return "Sweep a patterned rainbow sheen over the image.";
                case "Through a crystal": return "Refract the scene through a sheet of colored, beveled crystal facets.";
                case "Crystal reflection": return "Reflect fragments of the scene across a moving field of polished facets.";
                case "Glass inclusions": return "Use color or brightness to pick areas for embedded glass. Hue spread expands the selected color range; coverage controls how much is treated.";
                default: return "";
            }
        }

        public static ReelFilterControl[] ControlsFor(string style)
        {
            ReelFilterControl[] controls;
            return style != null && Parameters.TryGetValue(style, out controls) ? controls : new ReelFilterControl[0];
        }

        public static bool NeedsScratch(string style)
        {
            return style == "CRT" || style == "VHS" || style == "90s home video" || style == "Oscilloscope" ||
                style == "Lens refraction" || style == "Glitch" || style == "LED wall" ||
                style == "Neon blueprint" || style == "Prism mirror" || style == "Liquid glass" ||
                style == "Film burn" || style == "Holographic foil" || style == "Through a crystal" ||
                style == "Crystal reflection" || style == "Glass inclusions";
        }

        private readonly Effect effect;
        private readonly int width, height, mix;
        private readonly double gain, push;
        private readonly byte outsideAlpha;
        private readonly byte[] source;
        private readonly double crtZoom;
        private readonly int crtImperfections;
        private int[] sample;
        private byte[] light;
        private readonly int[] tracking, parameters;
        private readonly ReelBloom bloom;
        private readonly ReelBeam beam;

        public ReelVideoFilter(ReelFilterSpec filter, int width, int height, bool webm, byte[] scratch)
        {
            effect = (Effect)Math.Max(0, Array.IndexOf(Choices, filter.Style));
            parameters = ControlsFor(filter.Style).Select(filter.Value).ToArray();
            this.width = width;
            this.height = height;
            gain = Math.Max(0, filter.Strength) / 100.0;
            mix = (int)Math.Round(256 * Math.Min(1, gain));
            double excess = Math.Max(0, gain - 1);
            push = excess / (excess + 3);
            outsideAlpha = webm && filter.TransparentBorder ? (byte)0 : (byte)255;
            source = scratch;
            if (effect == Effect.Bloom) bloom = new ReelBloom(width, height);
            if (effect == Effect.LabOscilloscope || effect == Effect.LaserShow)
                beam = new ReelBeam(width, height, effect == Effect.LaserShow, parameters, mix, gain);
            if (effect == Effect.Crt)
            {
                crtZoom = filter.FillFrame ? CrtZoom(gain * Factor(0)) : 1;
                crtImperfections = filter.ShowImperfections ? (int)Math.Round(parameters[3] * Math.Min(1, gain)) : 0;
            }
            if (effect == Effect.Vhs)
            {
                tracking = new int[height];
                for (int y = 0; y < height; y++)
                {
                    double row = (double)y / height;
                    double movement = .0013 * Math.Sin(row * 71) + .001 * Math.Sin(row * 263);
                    if (y > height * .91) movement += .004 * Math.Sin(row * 320);
                    tracking[y] = (int)Math.Round(Math.Min(width, Math.Max(-width, width * gain * movement * Factor(0))));
                }
            }
        }

        public bool Accelerated
        {
            get
            {
                return effect != Effect.None && effect != Effect.Bloom && effect != Effect.Glitch &&
                    effect != Effect.LabOscilloscope && effect != Effect.LaserShow;
            }
        }

        public void Compute(ReelCompute gpu, ReelFilterTime time)
        {
            if (effect >= Effect.NeonBlueprint)
            {
                var fx = CreativeOptions(time);
                gpu.Spatial(fx.Mode, fx.Count, fx.Level, fx.Pitch, mix, fx.First, fx.Second, fx.Third, fx.Phase, fx.Seed);
                return;
            }
            switch (effect)
            {
                case Effect.BrightnessContrast:
                    gpu.Grade(0, mix, parameters[1], 0, parameters[0]);
                    break;
                case Effect.Grayscale:
                    gpu.Grade(1, mix, (int)((256 + push * 114) * Factor(0)), 0, 100);
                    break;
                case Effect.Sepia:
                    gpu.Grade(2, mix, (int)((256 + push * 114) * Factor(1)),
                        (int)((41 + push * 53) * Factor(0)), 100);
                    break;
                case Effect.Crt:
                    gpu.Spatial(0, outsideAlpha, Math.Max(2, height / 220), crtImperfections, CrtRoll(time),
                        gain * Factor(0), gain * Factor(1), gain * Factor(2), crtZoom, CrtSeed(time));
                    break;
                case Effect.Pixelate:
                    gpu.Spatial(1,
                        Math.Max(1, (int)Math.Min(Math.Max(width, height), Math.Max(2, height / 100.0) * gain * Factor(0))), 0, 0,
                        Math.Min(256, (int)Math.Round(mix * Factor(1))), 0, 0, 0);
                    break;
                case Effect.Refraction:
                    gpu.Spatial(2, 0, 0, 0, mix,
                        Math.Min(width, width * .013 * gain * Factor(0)), Math.Min(1, Factor(1)), Factor(2) / 3);
                    break;
                case Effect.LedWall:
                    gpu.Spatial(3,
                        Math.Max(2, (int)(Math.Max(3, height / 95) * Factor(0) * (1 + push))), 0, 0, mix,
                        Math.Max(.15, Factor(1) * .67), Math.Min(.5, Factor(2) * .13), Factor(3) * 1.24);
                    break;
                case Effect.Vhs:
                    gpu.Spatial(4, (int)Math.Max(1, Math.Min(width, width * gain * Factor(1) / 380)),
                        (int)Math.Round((6 * Math.Min(1, gain) + 22 * push) * Factor(2)),
                        Math.Min(256, (int)Math.Round((64 * Math.Min(1, gain) + 92 * push) * Factor(1))),
                        mix, gain * Factor(0), 0, 0);
                    break;
                case Effect.HomeVideo:
                    gpu.Spatial(5, (int)Math.Round(width * .002 * Factor(0)),
                        (int)Math.Round(width * .004 * Factor(1)), Math.Min(88, (int)Math.Round(16 * Factor(2) * (1 + push))),
                        mix, 0, 0, (int)Math.Round(width * .0028 * Factor(3) * (1 + push)));
                    break;
                case Effect.Oscilloscope:
                    gpu.Spatial(6, (int)Math.Round(100 * Factor(0) * (1 + push / 2)),
                        (int)Math.Round(22 * Factor(1)), (int)Math.Round(48 * Factor(2)), mix, 0, 0, 0);
                    break;
                case Effect.HandheldLcd:
                    gpu.Spatial(8, Math.Max(2, parameters[0] - (int)(push * 3)),
                        (int)((24 + 50 * push) * Factor(1)), 0, mix, 0, 0, 0);
                    break;
                case Effect.AmberTerminal:
                    gpu.Spatial(9, (int)((49 + 96 * push) * Factor(1)),
                        0, 0, mix, Factor(0), Factor(2), 0);
                    break;
                case Effect.ArcadeRgb:
                    gpu.Spatial(10, Math.Min(256, (int)((68 + 120 * push) * Factor(0))),
                        0, 0, mix, Factor(1), Factor(2), 0);
                    break;
                case Effect.Synthwave:
                    gpu.Spatial(11, (int)((256 + push * 114) * Factor(1)),
                        0, 0, mix, Factor(0), 0, 0);
                    break;
                case Effect.ComicPrint:
                    gpu.Spatial(12, Math.Max(1, (int)(Math.Max(3, height / 115) * Factor(2))),
                        parameters[0] - 1, Math.Max(0, 255 - (int)((113 + 75 * push) * Factor(1))), mix, 0, 0, 0);
                    break;
                default:
                    throw new InvalidOperationException("This filter has no OpenCL implementation.");
            }
        }

        private double Factor(int index) { return parameters[index] / 100.0; }

        private static double CrtZoom(double curvature)
        {
            if (curvature == 0) return 1;
            // Keep the corner's source coordinate inside the image without flattening the radial curve.
            double center = 1 / (1 + .064 * curvature), low = 0, high = 1;
            for (int step = 0; step < 32; step++)
            {
                double zoom = (low + high) / 2;
                if (zoom * (center + .27 * curvature * zoom * zoom) <= .99999) low = zoom;
                else high = zoom;
            }
            return low;
        }

        private void BuildCrtMap()
        {
            sample = new int[width * height];
            light = new byte[sample.Length];
            int pitch = Math.Max(2, height / 220);
            double curvature = gain * Factor(0);
            double center = 1 / (1 + .064 * curvature);
            double scanline = gain * Factor(1);
            double vignette = gain * Factor(2);
            for (int y = 0; y < height; y++)
            {
                double ny = (y + .5) * 2 / height - 1;
                double scan = y % pitch == pitch - 1 ? 1 / (1 + .43 * scanline) : 1;
                for (int x = 0; x < width; x++)
                {
                    double nx = (x + .5) * 2 / width - 1;
                    double radius = nx * nx + ny * ny;
                    double curve = crtZoom * (center + .135 * radius * curvature * crtZoom * crtZoom);
                    double sx = nx * curve, sy = ny * curve;
                    int pixel = y * width + x;
                    sample[pixel] = sx < -1 || sx >= 1 || sy < -1 || sy >= 1 ? -1 :
                        ((int)((sy + 1) * height / 2) * width + (int)((sx + 1) * width / 2)) * 4;
                    light[pixel] = (byte)(255 * scan / (1 + .19 * vignette * radius));
                }
            }
        }

        public void Apply(byte[] bgra, ReelFilterTime time)
        {
            if (mix == 0 || effect == Effect.None) return;
            if (effect >= Effect.NeonBlueprint) { ApplyCreative(bgra, CreativeOptions(time)); return; }
            switch (effect)
            {
                case Effect.Crt:
                    ApplyCrt(bgra, time);
                    break;
                case Effect.Vhs:
                    ApplyVhs(bgra);
                    break;
                case Effect.Pixelate:
                    ApplyPixels(bgra);
                    break;
                case Effect.HomeVideo:
                    ApplyHomeVideo(bgra);
                    break;
                case Effect.Oscilloscope:
                    ApplyScope(bgra);
                    break;
                case Effect.Refraction:
                    ApplyRefraction(bgra);
                    break;
                case Effect.Bloom:
                    bloom.Apply(bgra, gain, parameters[0], Factor(1), parameters[2]);
                    break;
                case Effect.Glitch:
                    ApplyGlitch(bgra, time);
                    break;
                case Effect.LedWall:
                    ApplyLedWall(bgra);
                    break;
                case Effect.BrightnessContrast:
                    var levels = new byte[256];
                    for (int i = 0; i < levels.Length; i++)
                        levels[i] = Blend(i, (int)Math.Min(255, Math.Max(0, ((i - 128) * Factor(1) + 128) * Factor(0))));
                    for (int i = 0; i < bgra.Length; i++) if ((i & 3) != 3) bgra[i] = levels[bgra[i]];
                    break;
                case Effect.LabOscilloscope:
                case Effect.LaserShow:
                    beam.Apply(bgra, time);
                    break;
                default:
                    ApplyColors(bgra);
                    break;
            }
        }

        private struct CreativeParameters
        {
            public int Mode, Count, Level, Pitch, Seed;
            public double First, Second, Third, Phase;
        }

        private CreativeParameters CreativeOptions(ReelFilterTime time)
        {
            var fx = new CreativeParameters { Mode = 13 + (int)(effect - Effect.NeonBlueprint) };
            switch (effect)
            {
                case Effect.NeonBlueprint:
                    fx.Pitch = Math.Max(5, height / 15);
                    fx.Count = Math.Max(1, height / 540);
                    fx.First = Math.Min(8, Factor(0) * (1 + push));
                    fx.Second = Math.Min(2, Factor(1));
                    fx.Third = Factor(2);
                    break;
                case Effect.PrismMirror:
                    fx.First = 2 * Math.PI / parameters[0];
                    fx.Second = Factor(1);
                    fx.Phase = Factor(2) == 0 ? 0 : time.Sweep(Math.Min(5, .26 * Factor(2)));
                    break;
                case Effect.LiquidGlass:
                    fx.First = 2 * Math.PI * parameters[1];
                    fx.Second = Math.Min(.24, .019 * Factor(0) * (1 + push));
                    fx.Third = Math.Min(2, Factor(3));
                    fx.Phase = Factor(2) == 0 ? 0 : 2 * Math.PI * time.Sweep(Math.Min(8, .37 * Factor(2)));
                    break;
                case Effect.FilmBurn:
                    fx.First = Math.Min(3, Factor(0) * (1 + push));
                    fx.Second = Math.Max(.01, Math.Min(1, .48 * Factor(1)));
                    fx.Level = (int)Math.Min(90, 22 * Factor(2));
                    fx.Phase = Factor(3) == 0 ? 0 : 2 * Math.PI * time.Sweep(Math.Min(6, .32 * Factor(3)));
                    fx.Seed = (int)(time.Frame % Int32.MaxValue);
                    break;
                case Effect.HolographicFoil:
                    fx.First = Math.Min(1, Factor(0));
                    fx.Second = 2 * Math.PI * parameters[1];
                    fx.Third = Math.Min(2, Factor(3) * (1 + push));
                    fx.Phase = Factor(2) == 0 ? 0 : 2 * Math.PI * time.Sweep(Math.Min(8, .28 * Factor(2)));
                    fx.Count = parameters[4];
                    break;
                case Effect.ThroughCrystal:
                case Effect.CrystalReflection:
                case Effect.GlassInclusions:
                    fx.Count = parameters[0]; fx.Level = parameters[1]; fx.Pitch = parameters[2];
                    fx.First = Math.Min(3, Factor(3) * (1 + push));
                    fx.Second = Math.Min(3, Factor(4));
                    fx.Third = Factor(5) == 0 ? 0 : 2 * Math.PI * time.Sweep(Math.Min(8, .34 * Factor(5)));
                    fx.Phase = effect == Effect.GlassInclusions ? Factor(9) : 1;
                    // Store the three selection controls in disjoint fields for the OpenCL dispatch.
                    if (effect == Effect.GlassInclusions) fx.Seed = parameters[6] | (parameters[7] << 3) | (parameters[8] << 6);
                    break;
            }
            return fx;
        }

        private void ApplyCreative(byte[] pixels, CreativeParameters fx)
        {
            Buffer.BlockCopy(pixels, 0, source, 0, pixels.Length);
            double burnCenter = .39 + .47 * Math.Cos(fx.Phase);
            Action<int> row = y =>
            {
                double v = (y + .5) / height;
                for (int x = 0; x < width; x++)
                {
                    int dst = (y * width + x) * 4;
                    int alpha = source[dst + 3];
                    double u = (x + .5) / width;
                    if (fx.Mode >= 18)
                    {
                        ApplyCrystal(pixels, dst, x, y, fx);
                        continue;
                    }
                    if (fx.Mode == 14 || fx.Mode == 15)
                    {
                        double sx, sy;
                        if (fx.Mode == 14)
                        {
                            double dx = (u - .5) * width / height, dy = v - .5;
                            double angle = Math.Atan2(dy, dx) / fx.First + fx.Phase;
                            double fold = angle - Math.Floor(angle);
                            angle = Math.Min(fold, 1 - fold) * fx.First + .22;
                            double radius = Math.Sqrt(dx * dx + dy * dy) / fx.Second;
                            sx = .5 + Math.Cos(angle) * radius * height / width;
                            sy = .5 + Math.Sin(angle) * radius;
                        }
                        else
                        {
                            sx = u + fx.Second * Math.Sin(v * fx.First + fx.Phase + .8 * Math.Sin(u * fx.First * .61)) * height / width;
                            sy = v + fx.Second * .7 * Math.Sin(u * fx.First - fx.Phase + .7 * Math.Cos(v * fx.First * .52));
                        }
                        int src = Pixel((int)(sx * width), (int)(sy * height));
                        int shine = fx.Mode == 15 ? (int)(Math.Pow(.5 + .5 * Math.Sin((sx + sy) * fx.First + fx.Phase), 4) *
                            fx.Third * Luma(source, src) * .46) : 0;
                        for (int channel = 0; channel < 3; channel++)
                            pixels[dst + channel] = Blend(source[dst + channel], source[src + channel] + shine);
                        pixels[dst + 3] = Blend(alpha, source[src + 3]);
                        continue;
                    }
                    if (alpha == 0) continue;
                    int luma = Luma(source, dst);
                    if (fx.Mode == 13)
                    {
                        int edge = Math.Abs(Luma(source, Pixel(x + fx.Count, y)) - Luma(source, Pixel(x - fx.Count, y))) +
                                   Math.Abs(Luma(source, Pixel(x, y + fx.Count)) - Luma(source, Pixel(x, y - fx.Count)));
                        double ink = Math.Min(1, edge * fx.First / 180);
                        double grid = x % fx.Pitch < fx.Count || y % fx.Pitch < fx.Count ? 27 * fx.Second : 0;
                        pixels[dst] = Blend(source[dst], (int)(32 + luma * .36 + ink * 172 + grid));
                        pixels[dst + 1] = Blend(source[dst + 1], (int)(13 + source[dst + 1] * fx.Third * .32 + ink * 205 + grid));
                        pixels[dst + 2] = Blend(source[dst + 2], (int)(5 + source[dst + 2] * fx.Third * .42 + ink * 136 + grid * .47));
                    }
                    else if (fx.Mode == 16)
                    {
                        double band = u - burnCenter + .23 * (v - .5);
                        double leak = Math.Max(0, 1 - Math.Abs(band) / fx.Second);
                        double flare = fx.First * leak * leak;
                        int noise = ((int)(MixBits((uint)(dst / 4) ^ (uint)fx.Seed) % 31) - 15) * fx.Level / 15;
                        pixels[dst] = Blend(source[dst], (int)(source[dst] + (255 - source[dst]) * flare * .22) + noise);
                        pixels[dst + 1] = Blend(source[dst + 1], (int)(source[dst + 1] + (255 - source[dst + 1]) * flare * .58) + noise);
                        pixels[dst + 2] = Blend(source[dst + 2], (int)(source[dst + 2] + (255 - source[dst + 2]) * flare) + noise);
                    }
                    else
                    {
                        double pattern = FoilPattern(fx.Count, u, v);
                        double angle = (pattern + luma / 765.0) * fx.Second + fx.Phase;
                        double specular = Math.Pow(.5 + .5 * Math.Sin(6 * pattern - fx.Phase), 6) * fx.Third;
                        for (int channel = 0; channel < 3; channel++)
                        {
                            double original = source[dst + channel];
                            double tint = luma * (.58 + .45 * Math.Cos(angle + channel * 2.0944));
                            pixels[dst + channel] = Blend((int)original, (int)(original + (tint - original) * fx.First +
                                (65 + luma * .38) * specular));
                        }
                    }
                }
            };
            if ((long)width * height >= 120000) Parallel.For(0, height, row);
            else for (int y = 0; y < height; y++) row(y);
        }

        private static double FoilPattern(int pattern, double u, double v)
        {
            double x = u - .5, y = v - .5;
            switch (pattern)
            {
                case 1: return Math.Sqrt(x * x + y * y) * 2.4;
                case 2: return .55 * (Math.Sin(u * 15) + Math.Cos(v * 16));
                case 3: return (Math.Atan2(y, x) + Math.PI) / (2 * Math.PI);
                case 4: return u + .5 * Math.Sin(v * 10 + Math.Sin(u * 12));
                default: return u + v * .73;
            }
        }

        private bool GlassPixel(int index, int cellX, int cellY, CreativeParameters fx)
        {
            if (fx.Phase <= 0) return false;
            double b = source[index] / 255.0, g = source[index + 1] / 255.0, r = source[index + 2] / 255.0;
            double high = Math.Max(r, Math.Max(g, b)), low = Math.Min(r, Math.Min(g, b));
            double range = high - low, light = Luma(source, index) / 255.0;
            int mode = fx.Seed & 7;
            bool selected;
            if (mode == 0)
            {
                double hue = range <= .02 ? -1 : (high == r ? (g - b) / range : high == g ? 2 + (b - r) / range : 4 + (r - g) / range) / 6;
                if (range <= .02) return false;
                if (hue < 0) hue++;
                int pick = (fx.Seed >> 3) & 7;
                double center = pick == 0 ? .55 : pick == 1 ? .33 : pick == 2 ? .035 : pick == 3 ? .83 : .16;
                double distance = Math.Abs(hue - center);
                selected = Math.Min(distance, 1 - distance) <= .025 + .475 * (fx.Seed >> 6) / 100;
            }
            else selected = mode == 1 ? light > .52 : mode == 2 ? light < .40 : mode == 3 ? range > .32 : true;
            if (!selected || fx.Phase >= 1) return selected;
            return (MixBits(unchecked((uint)(cellX * 73856093 ^ cellY * 19349663))) & 65535) < fx.Phase * 65536;
        }

        private void ApplyCrystal(byte[] pixels, int dst, int x, int y, CreativeParameters fx)
        {
            double shortEdge = Math.Min(width, height);
            double size = shortEdge / fx.Pitch;
            double gx = (x + .5) / size, gy = (y + .5) / size;
            if (fx.Level == 1) gx += ((int)gy & 1) * .5;
            int cellX = (int)Math.Floor(gx), cellY = (int)Math.Floor(gy);
            if (fx.Mode == 20 && !GlassPixel(dst, cellX, cellY, fx)) return;
            uint random = MixBits(unchecked((uint)(cellX * 73856093 ^ cellY * 19349663)));
            double u = gx - cellX - .5, v = gy - cellY - .5;
            if (fx.Count == 0)
            {
                const double hexHeight = 1.73205080757;
                double hx = gx - Math.Floor(gx + .5), hy = gy - hexHeight * Math.Floor(gy / hexHeight + .5);
                double ox = gx - .5 - Math.Floor(gx), oy = gy - hexHeight * (.5 + Math.Floor(gy / hexHeight));
                bool offset = ox * ox + oy * oy < hx * hx + hy * hy;
                u = offset ? ox : hx; v = offset ? oy : hy;
            }
            if (fx.Level == 2)
            {
                u += ((random & 255) / 255.0 - .5) * .33;
                v += (((random >> 8) & 255) / 255.0 - .5) * .33;
            }
            double spin = fx.Level == 3 ? Math.Atan2(y - height * .5, x - width * .5) : 0;
            double angle = Math.Atan2(v, u) + spin;
            double faces = fx.Count == 0 ? 6 : fx.Count == 1 ? 4 : fx.Count == 2 ? 3 : 3 + random % 5;
            double slice = 2 * Math.PI / faces;
            double side = Math.Floor(angle / slice + .5) * slice - spin;
            double nx = Math.Cos(side), ny = Math.Sin(side);
            double bevel = Math.Max(0, Math.Min(1, (u * nx + v * ny - .23) * 4.2));
            double depth = .65;
            if (fx.Mode == 20)
            {
                int max = Math.Max(source[dst], Math.Max(source[dst + 1], source[dst + 2]));
                int min = Math.Min(source[dst], Math.Min(source[dst + 1], source[dst + 2]));
                depth = .22 + .52 * Luma(source, dst) / 255.0 + .26 * (max - min) / 255.0;
            }
            double shift = size * fx.First * depth;
            double dx = fx.Mode == 19 ? -u * 1.75 + nx * .9 : nx * (.22 + .65 * bevel) - .38 * u;
            double dy = fx.Mode == 19 ? -v * 1.75 + ny * .9 : ny * (.22 + .65 * bevel) - .38 * v;
            int sample = Pixel((int)(x + shift * dx), (int)(y + shift * dy));
            int blue = Pixel((int)(x + shift * (dx - nx * .21)), (int)(y + shift * (dy - ny * .21)));
            int red = Pixel((int)(x + shift * (dx + nx * .21)), (int)(y + shift * (dy + ny * .21)));
            double intensity = .5 + .5 * (nx * Math.Cos(fx.Third) + ny * Math.Sin(fx.Third));
            int flare = (int)(fx.Second * (bevel * 68 * intensity + 32 * intensity * intensity * intensity * intensity));
            int shade = (int)(fx.Second * bevel * (1 - intensity) * 42);
            int blueValue = source[blue + 3] == 0 ? source[sample] : source[blue];
            int redValue = source[red + 3] == 0 ? source[sample + 2] : source[red + 2];
            pixels[dst] = Blend(source[dst], blueValue + flare - shade / 2);
            pixels[dst + 1] = Blend(source[dst + 1], source[sample + 1] + flare * 4 / 5 - shade);
            pixels[dst + 2] = Blend(source[dst + 2], redValue + flare * 2 / 3 - shade);
            pixels[dst + 3] = Blend(source[dst + 3], source[sample + 3]);
        }

        private void ApplyCrt(byte[] bgra, ReelFilterTime time)
        {
            if (sample == null) BuildCrtMap();
            int roll = CrtRoll(time), seed = CrtSeed(time);
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            for (int pixel = 0, dst = 0; pixel < sample.Length; pixel++, dst += 4)
            {
                int src = sample[pixel];
                if (src < 0)
                {
                    bgra[dst] = bgra[dst + 1] = bgra[dst + 2] = 0;
                    bgra[dst + 3] = outsideAlpha;
                    continue;
                }
                int level = light[pixel];
                bgra[dst] = (byte)(source[src] * level / 255);
                bgra[dst + 1] = (byte)(source[src + 1] * level / 255);
                bgra[dst + 2] = (byte)(source[src + 2] * level / 255);
                bgra[dst + 3] = source[src + 3];
                if (crtImperfections == 0 || bgra[dst + 3] == 0) continue;

                int x = pixel % width, y = pixel / width;
                int distance = Math.Abs(y - roll);
                distance = Math.Min(distance, height - distance);
                int band = Math.Max(1, height / 15);
                int pulse = Math.Max(0, band - distance) * 23 / band;
                int noise = (int)(MixBits((uint)pixel ^ (uint)seed) % 17) - 8;
                int phosphor = (x + (y / 3) % 2) % 3;
                for (int channel = 0; channel < 3; channel++)
                {
                    int value = bgra[dst + channel];
                    int shadow = pulse + (channel == phosphor ? 0 : 17);
                    bgra[dst + channel] = (byte)Shade(value + crtImperfections * (noise - value * shadow / 255) / 100);
                }
            }
        }

        private int CrtRoll(ReelFilterTime time) { return crtImperfections == 0 ? 0 : (int)(time.Sweep(.37) * height); }
        private int CrtSeed(ReelFilterTime time) { return unchecked((int)((ulong)time.Frame * 0x9e3779b9u)); }

        private void ApplyVhs(byte[] bgra)
        {
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            int bleed = (int)Math.Max(1, Math.Min(width, width * gain * Factor(1) / 380));
            int noise = (int)Math.Round((6 * Math.Min(1, gain) + 22 * push) * Factor(2));
            int spill = Math.Min(256, (int)Math.Round((64 * Math.Min(1, gain) + 92 * push) * Factor(1)));
            for (int y = 0; y < height; y++)
            {
                int row = y * width * 4;
                for (int x = 0; x < width; x++)
                {
                    int dst = row + x * 4;
                    int shifted = Math.Max(0, Math.Min(width - 1, x + tracking[y]));
                    int src = row + shifted * 4;
                    int cool = row + Math.Max(0, shifted - bleed) * 4;
                    int warm = row + Math.Min(width - 1, shifted + bleed) * 4;
                    int grain = (((x * 29 + y * 17) ^ (x * 11 + y * 37)) % 13 - 6) * noise / 6;
                    int blue = source[source[cool + 3] == 0 ? src : cool];
                    int red = source[(source[warm + 3] == 0 ? src : warm) + 2];
                    bgra[dst] = Shade((source[src] * (256 - spill) + blue * spill) / 256 + grain);
                    bgra[dst + 1] = Shade(source[src + 1] + grain);
                    bgra[dst + 2] = Shade((source[src + 2] * (256 - spill) + red * spill) / 256 + grain);
                    bgra[dst + 3] = source[src + 3];
                }
            }
        }

        private static byte Shade(int value) { return (byte)Math.Max(0, Math.Min(255, value)); }

        private byte Blend(int original, int filtered) { return Blend(original, filtered, mix); }

        private static byte Blend(int original, int filtered, int amount)
        {
            return (byte)((original * (256 - amount) + Shade(filtered) * amount + 128) >> 8);
        }

        private static int Ramp(int shade, int dark, int light) { return dark + (light - dark) * shade / 255; }

        private void ApplyColors(byte[] bgra)
        {
            int grid = Math.Max(2, height / 150), phosphor = Math.Max(1, width / 960);
            int dot = effect == Effect.ComicPrint ? Math.Max(1, (int)(Math.Max(3, height / 115) * Factor(2))) : 3;
            int levelCount = effect == Effect.HandheldLcd ? Math.Max(2, parameters[0] - (int)(push * 3)) : 4;
            int grayscaleContrast = (int)((256 + push * 114) * Factor(effect == Effect.Sepia || effect == Effect.Synthwave ? 1 : 0));
            int sepiaWarmth = (int)((41 + push * 53) * Factor(0));
            int lcdGrid = effect == Effect.HandheldLcd ? (int)((24 + 50 * push) * Factor(1)) : 0;
            int amberScan = effect == Effect.AmberTerminal ? (int)((49 + 96 * push) * Factor(1)) : 0;
            int arcadeMask = Math.Min(256, (int)((68 + 120 * push) * Factor(0)));
            for (int y = 0, i = 0; y < height; y++)
            {
                for (int x = 0; x < width; x++, i += 4)
                {
                    int b = bgra[i], g = bgra[i + 1], r = bgra[i + 2];
                    int luma = (29 * b + 150 * g + 77 * r) >> 8;
                    int tb, tg, tr;
                    switch (effect)
                    {
                        case Effect.HandheldLcd:
                            int band = ((luma * (levelCount - 1) + 127) / 255) * 255 / (levelCount - 1);
                            int darken = (x % grid == grid - 1 || y % grid == grid - 1) ? lcdGrid : 0;
                            tr = Ramp(band, 20, 192) - darken;
                            tg = Ramp(band, 49, 211) - darken;
                            tb = Ramp(band, 18, 106) - darken;
                            break;
                        case Effect.AmberTerminal:
                            int amber = (int)(luma * Factor(2));
                            tr = amber + (int)(amber * .125 * Factor(0));
                            tg = amber - (int)(amber * .33 * Factor(0));
                            tb = amber - (int)(amber * .89 * Factor(0));
                            if (y % phosphor == 0 && y / phosphor % 3 == 2) { tr -= amberScan; tg -= amberScan * 2 / 3; }
                            break;
                        case Effect.ArcadeRgb:
                            int channel = x / phosphor % 3;
                            int scan = y / phosphor % 4 == 3 ? (int)((26 + arcadeMask / 5) * Factor(1)) : 0;
                            int satR = luma + (int)((r - luma) * Factor(2));
                            int satG = luma + (int)((g - luma) * Factor(2));
                            int satB = luma + (int)((b - luma) * Factor(2));
                            tr = satR * (channel == 0 ? 256 + arcadeMask / 3 : 256 - arcadeMask) / 256 - scan;
                            tg = satG * (channel == 1 ? 256 + arcadeMask / 3 : 256 - arcadeMask) / 256 - scan;
                            tb = satB * (channel == 2 ? 256 + arcadeMask / 3 : 256 - arcadeMask) / 256 - scan;
                            break;
                        case Effect.Synthwave:
                            int contrast = Shade(128 + (luma - 128) * grayscaleContrast / 256);
                            bool bright = contrast >= 128;
                            int shade = bright ? (contrast - 128) * 2 : contrast * 2;
                            tr = bright ? Ramp(shade, 229, 48) : Ramp(shade, 11, 229);
                            tg = bright ? Ramp(shade, 45, 245) : Ramp(shade, 10, 45);
                            tb = bright ? Ramp(shade, 144, 225) : Ramp(shade, 42, 144);
                            tr = contrast + (int)((tr - contrast) * Factor(0));
                            tg = contrast + (int)((tg - contrast) * Factor(0));
                            tb = contrast + (int)((tb - contrast) * Factor(0));
                            break;
                        case Effect.ComicPrint:
                            int dx = x % dot - dot / 2, dy = y % dot - dot / 2;
                            bool ink = ((long)dx * dx + (long)dy * dy) * 512 < (255 - luma) * (long)dot * dot / 2;
                            int paper = ink ? Math.Max(0, 255 - (int)((113 + 75 * push) * Factor(1))) : 255;
                            int steps = parameters[0] - 1;
                            tr = ((r * steps + 127) / 255) * paper / steps;
                            tg = ((g * steps + 127) / 255) * paper / steps;
                            tb = ((b * steps + 127) / 255) * paper / steps;
                            break;
                        case Effect.Sepia:
                            int sepia = Shade(128 + (luma - 128) * grayscaleContrast / 256);
                            tr = sepia * (100 + sepiaWarmth / 2) / 100;
                            tg = sepia;
                            tb = sepia * (100 - sepiaWarmth / 2) / 100;
                            break;
                        default:
                            tr = tg = tb = 128 + (luma - 128) * grayscaleContrast / 256;
                            break;
                    }
                    bgra[i] = Blend(b, tb);
                    bgra[i + 1] = Blend(g, tg);
                    bgra[i + 2] = Blend(r, tr);
                    // Color effects preserve the source alpha.
                }
            }
        }


        private static int Luma(byte[] pixels, int offset)
        {
            return (29 * pixels[offset] + 150 * pixels[offset + 1] + 77 * pixels[offset + 2]) >> 8;
        }

        private int Pixel(int x, int y)
        {
            return (Math.Max(0, Math.Min(height - 1, y)) * width + Math.Max(0, Math.Min(width - 1, x))) * 4;
        }

        private void ApplyHomeVideo(byte[] bgra)
        {
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            int soft = (int)Math.Round(width * .002 * Factor(0));
            int lag = (int)Math.Round(width * .004 * Factor(1));
            int interlace = Math.Min(88, (int)Math.Round(16 * Factor(2) * (1 + push)));
            int trackingSize = (int)Math.Round(width * .0028 * Factor(3) * (1 + push));
            int line = Math.Max(1, height / 450);
            for (int y = 0; y < height; y++)
            {
                bool odd = y / line % 2 == 1;
                int track = (int)(trackingSize * Math.Sin((double)y * 121 / height));
                if (y * 100 / height > 92) track += trackingSize;
                for (int x = 0; x < width; x++)
                {
                    int dst = (y * width + x) * 4;
                    int src = Pixel(x + track, y);
                    int left = Pixel(x + track - soft, y), right = Pixel(x + track + soft, y);
                    int chroma = Pixel(x + track - lag, y);
                    if (source[chroma + 3] == 0) chroma = src;
                    int light = (Luma(source, left) + 2 * Luma(source, src) + Luma(source, right)) / 4;
                    int colorLight = Luma(source, chroma);
                    int field = odd ? interlace : 0;
                    for (int channel = 0; channel < 3; channel++)
                    {
                        int color = light + source[chroma + channel] - colorLight;
                        bgra[dst + channel] = Blend(source[dst + channel], color - field);
                    }
                    bgra[dst + 3] = Blend(source[dst + 3], source[src + 3]);
                }
            }
        }

        private void ApplyScope(byte[] bgra)
        {
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            int grid = Math.Max(4, height / 10);
            int band = Math.Max(6, height / 20);
            int stroke = Math.Max(1, height / 520);
            int trace = (int)Math.Round(100 * Factor(0) * (1 + push / 2));
            int marks = (int)Math.Round(22 * Factor(1));
            int glow = (int)Math.Round(48 * Factor(2));
            // Each horizontal lane plots the brightness signal sampled along its center line.
            for (int x = 0; x < width; x++)
            {
                for (int lane = 0; lane < height; lane += band)
                {
                    int midpoint = Math.Min(height - 1, lane + band / 2);
                    int signal = Luma(source, Pixel(x, midpoint));
                    int traceY = midpoint + (128 - signal) * (band - 2) / 300;
                    for (int y = lane; y < Math.Min(height, lane + band); y++)
                    {
                        int dst = (y * width + x) * 4;
                        int light = Luma(source, dst);
                        int gap = Math.Abs(y - traceY);
                        int emitted = gap <= stroke ? trace : Math.Max(0, glow - gap * glow / Math.Max(2, band / 2));
                        int overlay = (x % grid < stroke || y % grid < stroke) ? marks : 0;
                        bgra[dst] = Blend(source[dst], 6 + light / 7 + emitted / 3);
                        bgra[dst + 1] = Blend(source[dst + 1], 12 + light * 3 / 5 + emitted + overlay);
                        bgra[dst + 2] = Blend(source[dst + 2], 5 + light / 10 + emitted / 5);
                    }
                }
            }
        }

        private void ApplyRefraction(byte[] bgra)
        {
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            double distance = Math.Min(width, width * .013 * gain * Factor(0));
            double radial = Math.Min(1, Factor(1));
            double green = Factor(2) / 3;
            for (int y = 0, dst = 0; y < height; y++)
            {
                double fy = (y + .5) * 2 / height - 1;
                for (int x = 0; x < width; x++, dst += 4)
                {
                    if (source[dst + 3] == 0) continue;
                    double fx = (x + .5) * 2 / width - 1;
                    int dx = (int)Math.Round(distance * (1 - radial + fx * radial));
                    int dy = (int)Math.Round(distance * fy * radial * height / width);
                    // Do not pull colors from beyond the alpha matte.
                    int blue = Pixel(x - dx, y - dy), red = Pixel(x + dx, y + dy);
                    int mid = Pixel(x + (int)(dx * green), y - (int)(dy * green));
                    bgra[dst] = source[source[blue + 3] == 0 ? dst : blue];
                    bgra[dst + 1] = source[(source[mid + 3] == 0 ? dst : mid) + 1];
                    bgra[dst + 2] = source[(source[red + 3] == 0 ? dst : red) + 2];
                }
            }
        }


        private bool TryGlitchBurst(ReelFilterTime time, out uint burst, out int elapsed)
        {
            burst = 0;
            elapsed = 0;
            int density = parameters[2], hold = parameters[3];
            if (density == 0) return false;

            // Irregular windows contain zero, one or two bursts. A hash of the reel position makes
            // the pattern repeat exactly in the preview, export and subsequent loops.
            int window = Math.Max(Math.Max(10, time.Fps + time.Fps / 2), Math.Min(time.Fps * 60, hold * 2));
            long block = time.Frame / window;
            long start = block * window;
            int span = (int)Math.Min(window, time.Length - start);
            uint seed = MixBits((uint)block ^ (uint)(block >> 32) ^ 0xdf7c261du);
            if (block != 0 && seed % 100 >= 18 + density * 3 / 4) return false;

            int position = (int)(time.Frame - start);
            bool paired = span >= 9 && (seed >> 17) % 100 < density / 2;
            int first = paired ? span / 2 : span;
            return InBurst(position, first, hold, seed, out burst, out elapsed) ||
                (paired && InBurst(position - first, span - first, hold, MixBits(seed ^ 0xc14f60b9u), out burst, out elapsed));
        }

        private static bool InBurst(int position, int span, int hold, uint seed, out uint burst, out int elapsed)
        {
            int longest = Math.Max(1, Math.Min(hold * 3, span * 2 / 3));
            int length = 1 + (int)(MixBits(seed ^ 0xda3f2a74u) % (uint)longest);
            int start = (int)(MixBits(seed ^ 0x6371b40fu) % (uint)(span - length + 1));
            elapsed = position - start;
            burst = seed;
            return elapsed >= 0 && elapsed < length;
        }

        private void ApplyGlitch(byte[] bgra, ReelFilterTime time)
        {
            uint burst;
            int elapsed;
            if (!TryGlitchBurst(time, out burst, out elapsed)) return;

            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            int band = Math.Max(2, height / (14 + (int)(burst % 17)));
            int shiftLimit = (int)Math.Min(width, width * .045 * gain * Factor(0));
            int split = (int)Math.Min(width, width * .009 * gain * Factor(1));
            int affected = height * (30 + (int)((burst >> 8) % 71)) / 100;
            int from = (int)((burst >> 16) % (uint)(height - affected + 1));
            int power = 35 + (int)(burst % 66);
            int step = 1 + parameters[5] / 24;
            uint flicker = MixBits(burst ^ (uint)(elapsed / step));
            uint upcoming = MixBits(burst ^ (uint)(elapsed / step + 1));
            int blend = (elapsed % step) * parameters[4] / step;
            for (int y = from; y < from + affected; y++)
            {
                uint seed = MixBits(flicker ^ (0x46c9b73u * (uint)(1 + y / band)));
                if (y / band != from / band && seed % 100 >= 35 + parameters[2] / 2) continue;
                uint nextSeed = MixBits(upcoming ^ (0x46c9b73u * (uint)(1 + y / band)));
                int offset = (int)((seed >> 8) % 201) - 100;
                int next = (int)((nextSeed >> 8) % 201) - 100;
                int shift = (int)((long)(offset * (100 - blend) + next * blend) * shiftLimit * power / 1000000);
                if (parameters[5] > 45 && ((seed >> 16) % 100) < parameters[5] / 3)
                    shift = shift / Math.Max(1, band) * band;
                int separation = split * power / 100;
                int row = y * width * 4;
                for (int x = 0; x < width; x++)
                {
                    int dst = row + x * 4;
                    int src = Pixel(x + shift, y);
                    int blue = Pixel(x + shift - separation, y), red = Pixel(x + shift + separation, y);
                    bgra[dst] = source[source[blue + 3] == 0 ? src : blue];
                    bgra[dst + 1] = source[src + 1];
                    bgra[dst + 2] = source[(source[red + 3] == 0 ? src : red) + 2];
                    bgra[dst + 3] = source[src + 3];
                }
            }
        }

        private static uint MixBits(uint value)
        {
            unchecked
            {
                value ^= value >> 16;
                value *= 0x7feb352du;
                value ^= value >> 15;
                value *= 0x846ca68bu;
                return value ^ (value >> 16);
            }
        }

        private void ApplyLedWall(byte[] bgra)
        {
            Buffer.BlockCopy(bgra, 0, source, 0, bgra.Length);
            int pitch = Math.Max(2, (int)(Math.Max(3, height / 95) * Factor(0) * (1 + push)));
            double spread = Math.Max(.15, Factor(1) * .67);
            double leak = Math.Min(.5, Factor(2) * .13);
            double brightness = Factor(3) * 1.24;
            for (int y = 0, i = 0; y < height; y++)
            {
                double ny = (y % pitch + .5) / pitch * 2 - 1;
                for (int x = 0; x < width; x++, i += 4)
                {
                    int center = Pixel(x - x % pitch + pitch / 2, y - y % pitch + pitch / 2);
                    double nx = (x % pitch + .5) / pitch * 2 - 1;
                    double intensity = brightness * (leak + (1 - leak) * Math.Max(0, 1 - (nx * nx + ny * ny) / (spread * spread)));
                    for (int channel = 0; channel < 3; channel++)
                        bgra[i + channel] = Blend(source[i + channel], (int)(source[center + channel] * intensity));
                }
            }
        }

        private void ApplyPixels(byte[] bgra)
        {
            int block = Math.Max(1, (int)Math.Min(Math.Max(width, height), Math.Max(2, height / 100.0) * gain * Factor(0)));
            int pixelMix = Math.Min(256, (int)Math.Round(mix * Factor(1)));
            for (int y = 0; y < height; y += block)
            {
                for (int x = 0; x < width; x += block)
                {
                    int center = (Math.Min(height - 1, y + block / 2) * width + Math.Min(width - 1, x + block / 2)) * 4;
                    byte blue = bgra[center], green = bgra[center + 1], red = bgra[center + 2], alpha = bgra[center + 3];
                    for (int row = y; row < Math.Min(height, y + block); row++)
                    {
                        int end = (row * width + Math.Min(width, x + block)) * 4;
                        for (int dst = (row * width + x) * 4; dst < end; dst += 4)
                        {
                            bgra[dst] = Blend(bgra[dst], blue, pixelMix);
                            bgra[dst + 1] = Blend(bgra[dst + 1], green, pixelMix);
                            bgra[dst + 2] = Blend(bgra[dst + 2], red, pixelMix);
                            bgra[dst + 3] = Blend(bgra[dst + 3], alpha, pixelMix);
                        }
                    }
                }
            }
        }
    }



    internal sealed class ReelBeam
    {
        private const int DecaySteps = 1024;
        private readonly int width, height, lines, mix, cycling;
        private readonly bool colored;
        private readonly double speed, spot;
        private readonly int[] decay = new int[DecaySteps];
        private readonly int[] rowLine, rowLight;

        public ReelBeam(int width, int height, bool colored, int[] parameters, int mix, double gain)
        {
            this.width = width;
            this.height = height;
            this.colored = colored;
            this.mix = mix;
            speed = parameters[0] / 100.0 * (colored ? 1.15 : .85);
            spot = parameters[3] / 100.0 * Math.Min(2.5, gain);
            cycling = colored ? parameters[4] : 0;
            lines = Math.Min(height, parameters[2]);
            double persistence = .018 + parameters[1] / 100.0 * (colored ? .36 : .28);
            for (int i = 0; i < decay.Length; i++)
                decay[i] = (int)(255 * Math.Exp(-i / (persistence * decay.Length)));
            rowLine = new int[height];
            rowLight = new int[height];
            double rowHeight = (double)height / lines;
            double spread = Math.Max(.7, rowHeight * (colored ? .23 : .31));
            for (int y = 0; y < height; y++)
            {
                int line = Math.Min(lines - 1, (int)((y + .5) / rowHeight));
                double centered = (y + .5 - (line + .5) * rowHeight) / spread;
                rowLine[y] = line;
                rowLight[y] = (int)(255 * (.13 + .87 * Math.Exp(-centered * centered)));
            }
        }

        public void Apply(byte[] bgra, ReelFilterTime time)
        {
            int pathLength = width * lines;
            double phase = time.Sweep(speed);
            int head = Math.Min(pathLength - 1, (int)(phase * pathLength));
            int headLine = head / width;
            double hx = (colored && (headLine & 1) != 0 ? width - 1 - head % width : head % width) + .5;
            double hy = (headLine + .5) * height / lines;
            double sx = Math.Max(1.7, width * .0068), sy = Math.Max(1.2, height * .0095);
            for (int y = 0, pixel = 0; y < height; y++)
            {
                int line = rowLine[y];
                int begin = line * width;
                bool reverse = colored && (line & 1) != 0;
                double spotY = (y + .5 - hy) / sy;
                int blue = 0, green = 0, red = 0;
                if (cycling > 0)
                {
                    double hue = (phase * .65 + line / (double)lines) * 2 * Math.PI;
                    red = Pulse(hue);
                    green = Pulse(hue - 2 * Math.PI / 3);
                    blue = Pulse(hue - 4 * Math.PI / 3);
                }
                for (int x = 0; x < width; x++, pixel += 4)
                {
                    if (bgra[pixel + 3] == 0) continue;
                    int point = begin + (reverse ? width - 1 - x : x);
                    int age = head - point;
                    if (age < 0) age += pathLength;
                    int trace = decay[(int)((long)age * DecaySteps / pathLength)] * rowLight[y] / 255;
                    int inputB = bgra[pixel], inputG = bgra[pixel + 1], inputR = bgra[pixel + 2];
                    int luminance = (29 * inputB + 150 * inputG + 77 * inputR) >> 8;
                    int tip = 0;
                    if (spot > 0 && Math.Abs(spotY) < 2 && Math.Abs(x + .5 - hx) < 2 * sx)
                    {
                        double spotX = (x + .5 - hx) / sx;
                        tip = (int)Math.Max(0, 245 * spot * (1 - (spotX * spotX + spotY * spotY) / 4));
                    }
                    if (colored)
                    {
                        int beamB = (inputB * (100 - cycling) + blue * cycling * luminance / 255) / 100;
                        int beamG = (inputG * (100 - cycling) + green * cycling * luminance / 255) / 100;
                        int beamR = (inputR * (100 - cycling) + red * cycling * luminance / 255) / 100;
                        bgra[pixel] = Blend(inputB, 3 + trace * beamB / 220 + tip * (64 + blue) / 319);
                        bgra[pixel + 1] = Blend(inputG, 2 + trace * beamG / 220 + tip * (64 + green) / 319);
                        bgra[pixel + 2] = Blend(inputR, 3 + trace * beamR / 220 + tip * (64 + red) / 319);
                    }
                    else
                    {
                        int glow = trace * (30 + luminance) / 255;
                        bgra[pixel] = Blend(inputB, 3 + glow * 2 / 5 + tip * 3 / 5);
                        bgra[pixel + 1] = Blend(inputG, 8 + glow + tip);
                        bgra[pixel + 2] = Blend(inputR, 4 + glow * 2 / 5 + tip * 3 / 4);
                    }
                }
            }
        }

        private static int Pulse(double angle) { return (int)(127.5 + 127.5 * Math.Cos(angle)); }

        private byte Blend(int original, int target)
        {
            return (byte)((original * (256 - mix) + Math.Min(255, target) * mix + 128) >> 8);
        }
    }

    internal sealed class ReelBloom
    {
        private readonly int width, height, cols, rows;
        private readonly int[][] channels;
        private readonly int[] work;
        private readonly int[] xLookup, yLookup;

        public ReelBloom(int width, int height)
        {
            this.width = width;
            this.height = height;
            cols = Math.Min(width, 256);
            rows = Math.Max(1, height * cols / width);
            channels = new[] { new int[cols * rows], new int[cols * rows], new int[cols * rows] };
            work = new int[cols * rows];
            xLookup = Enumerable.Range(0, width).Select(x => x * cols / width).ToArray();
            yLookup = Enumerable.Range(0, height).Select(y => (y * rows / height) * cols).ToArray();
        }

        public void Apply(byte[] bgra, double gain, int thresholdPercent, double radiusFactor, int kneePercent)
        {
            int threshold = thresholdPercent * 255 / 100;
            int knee = Math.Max(1, kneePercent * 64 / 100);
            int radius = Math.Max(0, (int)(rows * radiusFactor / 28));
            for (int y = 0, pixel = 0; y < rows; y++)
                for (int x = 0; x < cols; x++, pixel++)
                {
                    int src = (Math.Min(height - 1, (y * height + height / 2) / rows) * width +
                        Math.Min(width - 1, (x * width + width / 2) / cols)) * 4;
                    int high = Math.Max(bgra[src], Math.Max(bgra[src + 1], bgra[src + 2]));
                    int emission = Math.Max(0, Math.Min(255, (high - threshold + knee) * 255 / (255 - threshold + knee)));
                    for (int channel = 0; channel < 3; channel++)
                        channels[channel][pixel] = bgra[src + channel] * emission * bgra[src + 3] / 65025;
                }
            if (radius > 0)
                foreach (var channel in channels)
                    for (int pass = 0; pass < 2; pass++)
                    {
                        ReelGlow.Blur(channel, work, rows, cols, cols, 1, radius);
                        ReelGlow.Blur(work, channel, cols, rows, 1, cols, radius);
                    }
            for (int y = 0, i = 0; y < height; y++)
                for (int x = 0; x < width; x++, i += 4)
                {
                    if (bgra[i + 3] == 0) continue;
                    int glow = yLookup[y] + xLookup[x];
                    for (int channel = 0; channel < 3; channel++)
                    {
                        int original = bgra[i + channel];
                        bgra[i + channel] = (byte)Math.Min(255, original + (255 - original) *
                            channels[channel][glow] * gain / (255 + channels[channel][glow] * gain));
                    }
                }
        }
    }


    public sealed class ReelSocialPreset
    {
        public readonly string Name, Guide, Description;
        public readonly int Width, Height, Fps, MaxSeconds, PremiumSeconds;
        public readonly long MaxBytes, PremiumBytes;
        public ReelSocialPreset(string name, int width, int height, int fps, int seconds, long bytes,
            string description, string guide, int premium = 0, long premiumBytes = 0)
        {
            Name = name; Width = width; Height = height; Fps = fps; MaxSeconds = seconds; MaxBytes = bytes;
            Description = description; Guide = guide; PremiumSeconds = premium; PremiumBytes = premiumBytes;
        }
        public int Seconds(bool premium) { return premium && PremiumSeconds > 0 ? PremiumSeconds : MaxSeconds; }
        public long Bytes(bool premium) { return premium && PremiumBytes > 0 ? PremiumBytes : MaxBytes; }
        public override string ToString() { return Name; }

        public static readonly ReelSocialPreset[] All =
        {
            new ReelSocialPreset("Instagram Reels", 1080, 1920, 30, 1200, 0,
                "Instagram Reels app: up to 20 minutes. Reels over three minutes may have limited recommendations.",
                "https://help.instagram.com/2720958398006062"),
            new ReelSocialPreset("Instagram Reels (publishing API)", 1080, 1920, 30, 900, 300000000L,
                "Meta publishing API: 3 seconds to 15 minutes and 300 MB. A 9:16 frame avoids letterboxing.",
                "https://www.postman.com/meta/instagram/documentation/6yqw8pt/instagram-api?entity=request-23987686-44282184-4e45-416a-97df-37f581b8679b"),
            new ReelSocialPreset("Facebook Reels", 1080, 1920, 30, 0, 0,
                "Facebook's unified Reel format has no published Reel-specific length cap.", "https://about.fb.com/news/2025/06/making-it-easier-create-videos-facebook/"),
            new ReelSocialPreset("YouTube Shorts", 1080, 1920, 30, 180, 0,
                "YouTube categorizes vertical or square uploads up to three minutes as Shorts.",
                "https://support.google.com/youtube/answer/15424877"),
            new ReelSocialPreset("TikTok Video post", 1080, 1920, 30, 3600, 0,
                "TikTok's app upload permits up to 60 minutes. Recording and API posting have separate limits.",
                "https://www.tiktok.com/support/faq_detail?id=7581821547946580492"),
            new ReelSocialPreset("TikTok Studio web upload", 1080, 1920, 30, 1800, 9999999999L,
                "TikTok Studio web uploads: up to 30 minutes and under 10 GB.",
                "https://www.tiktok.com/support/faq_detail?id=7581820704895703564"),
            new ReelSocialPreset("TikTok Video post (publishing API)", 1080, 1920, 30, 180, 4000000000L,
                "The Content Posting guide guarantees three minutes for all creators; longer access varies by account.",
                "https://developers.tiktok.com/docs/en/content-posting-api-media-transfer-guide"),
            new ReelSocialPreset("X Video post", 1062, 1888, 30, 140, 512000000L,
                "Standard web upload: 140 seconds and 512 MB. Premium: under four hours and up to 16 GB. The vertical preset fits the web height limit.",
                "https://help.x.com/en/using-x/x-videos", 14399, 16000000000L),
            new ReelSocialPreset("Bluesky Video post", 1080, 1920, 30, 600, 300000000L,
                "The Bluesky app supports clips up to ten minutes, with a 300 MB upload limit.",
                "https://github.com/bluesky-social/social-app/blob/main/src/lib/constants.ts")
        };
    }

    internal sealed class ReelProbe
    {
        public int Width, Height;
        public double Seconds;
        public bool HasAudio, AlphaVp9;
    }

    internal static class ReelMedia
    {
        private static string Quote(string value)
        {
            return "\"" + value.Replace("\"", "\\\"") + "\"";
        }

        private static Process Start(string ffmpeg, string args, bool feedFrames)
        {
            return Process.Start(new ProcessStartInfo(ffmpeg, args)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardError = true,
                RedirectStandardInput = feedFrames
            });
        }

        private static void Kill(Process process)
        {
            try { if (!process.HasExited) process.Kill(); }
            catch (InvalidOperationException) { }
            catch (System.ComponentModel.Win32Exception) { }
        }

        private static void Finish(Process process, Task<string> error, CancellationToken token)
        {
            process.WaitForExit();
            token.ThrowIfCancellationRequested();
            if (process.ExitCode != 0)
                throw new InvalidOperationException(error.Result.Trim());
        }


        public static void RenderGrid(string ffmpeg, string[] arguments, string output, CancellationToken token)
        {
            string command = "-hide_banner -loglevel error -nostdin " +
                String.Join(" ", arguments.Select(arg => Quote(arg == "__GRID_REEL_TARGET__" ? output : arg)));
            using (var process = Start(ffmpeg, command, false))
            using (token.Register(() => Kill(process)))
                Finish(process, process.StandardError.ReadToEndAsync(), token);
            if (!File.Exists(output)) throw new IOException("FFmpeg did not render the selected grid.");
        }

        public static ReelProbe Probe(string ffmpeg, string path, CancellationToken token)
        {
            if (!File.Exists(path)) throw new FileNotFoundException("Media file was not found.", path);
            using (var process = Start(ffmpeg, "-hide_banner -nostdin -i " + Quote(path), false))
            using (token.Register(() => Kill(process)))
            {
                string message = process.StandardError.ReadToEnd();
                process.WaitForExit();
                token.ThrowIfCancellationRequested();
                var time = System.Text.RegularExpressions.Regex.Match(message, @"Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)");
                var size = System.Text.RegularExpressions.Regex.Match(message, @"Video:[^\r\n]*?\b(\d{2,5})x(\d{2,5})\b");
                var info = new ReelProbe {
                    HasAudio = message.Contains("Audio:"),
                    AlphaVp9 = message.Contains("Video: vp9") && System.Text.RegularExpressions.Regex.IsMatch(message, @"alpha_mode\s*:\s*1\b")
                };
                if (time.Success)
                    info.Seconds = Int32.Parse(time.Groups[1].Value) * 3600d + Int32.Parse(time.Groups[2].Value) * 60d +
                        Double.Parse(time.Groups[3].Value, CultureInfo.InvariantCulture);
                if (size.Success)
                {
                    info.Width = Int32.Parse(size.Groups[1].Value);
                    info.Height = Int32.Parse(size.Groups[2].Value);
                    if (System.Text.RegularExpressions.Regex.IsMatch(message, @"rotation of -?(90|270)(\.0+)? degrees"))
                    { int temp = info.Width; info.Width = info.Height; info.Height = temp; }
                }
                return info;
            }
        }

        public static string[] PrepareClip(string ffmpeg, string path, int fps, string directory, CancellationToken token)
        {
            Directory.CreateDirectory(directory);
            string filter = "fps=" + fps.ToString(CultureInfo.InvariantCulture) + ",format=rgba";
            bool alphaVp9 = String.Equals(Path.GetExtension(path), ".webm", StringComparison.OrdinalIgnoreCase) && Probe(ffmpeg, path, token).AlphaVp9;
            string args = "-hide_banner -loglevel error -nostdin " + (alphaVp9 ? "-c:v libvpx-vp9 " : "") + "-i " +
                Quote(path) + " -map 0:v:0 -vf " + Quote(filter) + " -threads 2 -start_number 0 " + Quote(Path.Combine(directory, "%09d.png"));
            using (var process = Start(ffmpeg, args, false))
            using (token.Register(() => Kill(process)))
                Finish(process, process.StandardError.ReadToEndAsync(), token);
            var results = Directory.GetFiles(directory, "*.png");
            Array.Sort(results, StringComparer.Ordinal);
            return results;
        }


        private static string HardwareOptions(string ffmpeg, ReelSettings settings, CancellationToken token)
        {
            var p = settings.Production;
            bool av1 = p.Codec == "AV1";
            if (p.HardwareEncoder == "Software" || String.IsNullOrEmpty(p.HardwareEncoder) ||
                p.Compression == "Lossless" || settings.HasAlpha || settings.Width % 2 != 0 || settings.Height % 2 != 0 ||
                (settings.Format == "WebM" && !av1)) return null;

            string[] devices = p.HardwareEncoder == "Auto GPU" ? new[] { "nvenc", "qsv", "amf" } :
                p.HardwareEncoder == "NVIDIA NVENC" ? new[] { "nvenc" } :
                p.HardwareEncoder == "Intel Quick Sync" ? new[] { "qsv" } :
                p.HardwareEncoder == "AMD AMF" ? new[] { "amf" } : new string[0];

            foreach (string device in devices)
            {
                string encoder = (av1 ? "av1_" : "h264_") + device;
                string arguments = "-c:v " + encoder + " -pix_fmt " + (device == "nvenc" ? "yuv420p" : "nv12");
                if (p.Compression == "Target bitrate")
                    arguments += " -b:v " + p.Bitrate.ToString(CultureInfo.InvariantCulture) + "k";
                else if (device == "nvenc") arguments += " -rc vbr -b:v 0 -cq " + p.Crf;
                else if (device == "qsv") arguments += " -global_quality " + p.Crf;
                else arguments += " -rc cqp -qp_i " + p.Crf + " -qp_p " + p.Crf;

                token.ThrowIfCancellationRequested();
                string probe = "-hide_banner -loglevel error -nostdin -f lavfi -i color=black:s=" +
                    settings.Width + "x" + settings.Height + " -frames:v 1 " + arguments + " -f null -";
                using (var process = Start(ffmpeg, probe, false))
                using (token.Register(() => Kill(process)))
                {
                    var error = process.StandardError.ReadToEndAsync();
                    if (!process.WaitForExit(6000)) { Kill(process); process.WaitForExit(); }
                    token.ThrowIfCancellationRequested();
                    if (process.ExitCode == 0) return arguments + (settings.Format == "WebM" ? "" : " -movflags +faststart");
                    error.GetAwaiter().GetResult();
                }
            }
            return null;
        }

        private static string VideoOptions(ReelSettings settings)
        {
            var p = settings.Production;
            bool webm = settings.Format == "WebM", av1 = p.Codec == "AV1" && !settings.HasAlpha;
            string pixels = settings.HasAlpha ? "yuva420p" : settings.Width % 2 == 0 && settings.Height % 2 == 0 ? "yuv420p" : "yuv444p";
            string target = p.Bitrate.ToString(CultureInfo.InvariantCulture) + "k";
            string crf = p.Crf.ToString(CultureInfo.InvariantCulture);
            string encoder;
            if (av1)
            {
                encoder = "-c:v libaom-av1 -cpu-used 5 -pix_fmt " + (p.Compression == "Lossless" ? "gbrp" : pixels);
                encoder += p.Compression == "Lossless" ? " -crf 0 -b:v 0 -aom-params lossless=1" :
                    p.Compression == "Target bitrate" ? " -b:v " + target : " -crf " + crf + " -b:v 0";
            }
            else if (webm)
            {
                encoder = "-c:v libvpx-vp9 -cpu-used 2 -pix_fmt " + pixels + (settings.HasAlpha ? " -auto-alt-ref 0" : "");
                encoder += p.Compression == "Lossless" ? " -lossless 1" :
                    p.Compression == "Target bitrate" ? " -b:v " + target : " -b:v 0 -crf " + crf;
            }
            else
            {
                encoder = p.Compression == "Lossless" ? "-c:v libx264rgb -crf 0" :
                    "-c:v libx264 -pix_fmt " + pixels + (p.Compression == "Target bitrate" ? " -b:v " + target : " -crf " + crf);
                encoder += " -preset fast";
            }
            return encoder + (webm ? "" : " -movflags +faststart");
        }

        public static string[] PrepareVideo(string ffmpeg, ReelSettings settings, string directory, CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            Directory.CreateDirectory(directory);
            string filter = String.Format(CultureInfo.InvariantCulture,
                "fps={0},scale={1}:{2}:force_original_aspect_ratio=increase,crop={1}:{2},format=rgba",
                settings.Fps, settings.Width, settings.Height);
            string path = settings.BackgroundPath;
            string args = "-hide_banner -loglevel error -nostdin -i " + Quote(path) +
                " -map 0:v:0 -vf " + Quote(filter) + " -threads 2 -start_number 0 " + Quote(Path.Combine(directory, "%09d.png"));
            using (var process = Start(ffmpeg, args, false))
            using (token.Register(() => Kill(process)))
                Finish(process, process.StandardError.ReadToEndAsync(), token);

            var files = Directory.GetFiles(directory, "*.png");
            Array.Sort(files, StringComparer.Ordinal);
            return files;
        }

        public static string TimeText(BigInteger frames, int fps)
        {
            if (frames < 60L * fps)
                return ((double)frames / fps).ToString("0.##", CultureInfo.InvariantCulture) + " s";
            BigInteger remainder;
            var minutes = BigInteger.DivRem(frames, fps * 60L, out remainder);
            return minutes + " min " + ((double)remainder / fps).ToString("0.##", CultureInfo.InvariantCulture) + " s";
        }

        private static long SuggestedPeriod(BigInteger basePeriod, long period)
        {
            if (basePeriod % period == 0) return period;
            for (long offset = 1; offset <= 1000; offset++)
            {
                if (period > offset && basePeriod % (period - offset) == 0) return period - offset;
                if (basePeriod % (period + offset) == 0) return period + offset;
            }
            return (long)BigInteger.GreatestCommonDivisor(basePeriod, period);
        }

        public static string Recommend(ReelPlan plan, int fps, int warningSeconds)
        {
            var notes = new List<string>();
            string[] names = { "Background", "Frame overlay" };
            long[] periods = { plan.BackgroundPeriod, plan.OverlayPeriod };
            for (int i = 0; i < periods.Length; i++)
            {
                long period = periods[i];
                long suggestion = SuggestedPeriod(plan.BasePeriod, period);
                if (suggestion != period)
                    notes.Add(String.Format("{0}: use a loop of {1} frames at {2} FPS ({3}) instead of {4} output frames.",
                        names[i], suggestion, fps, TimeText(suggestion, fps), period));
            }
            if (notes.Count > 0) notes.Add("With those changes: " + TimeText(plan.BasePeriod, fps) + ".");
            if (plan.BasePeriod > (BigInteger)warningSeconds * fps)
                notes.Add("The strip and input GIFs alone require " + TimeText(plan.BasePeriod, fps) +
                    ". Try another strip speed, output FPS, or choose Full revolutions.");
            return String.Join(Environment.NewLine, notes);
        }

        public static void Export(string ffmpeg, ReelSettings settings, ReelInput[] inputs,
            string[] backgroundFrames, string target, bool overwrite, CancellationToken token, Action<long, long> progress)
        {
            string extension = settings.Format == "WebM" ? ".webm" : ".mp4";
            string stage = Path.Combine(Path.GetDirectoryName(target), ".animation-reel-" + Guid.NewGuid().ToString("N") + extension);
            string lockName;
            using (var sha = System.Security.Cryptography.SHA256.Create())
                lockName = "Local\\FFmpegAnimationTools-" + BitConverter.ToString(sha.ComputeHash(
                    Encoding.UTF8.GetBytes(target.ToUpperInvariant()))).Replace("-", "");

            using (var mutex = new Mutex(false, lockName))
            {
                bool acquired = false;
                try
                {
                    try { acquired = mutex.WaitOne(0); }
                    catch (AbandonedMutexException) { acquired = true; }
                    if (!acquired) throw new IOException("Another tool window is writing to this file.");
                    using (var plan = new ReelPlan(settings, inputs, backgroundFrames, false))
                        Encode(ffmpeg, settings, plan, stage, token, progress);
                    token.ThrowIfCancellationRequested();
                    if (!File.Exists(stage) || new FileInfo(stage).Length == 0) throw new IOException("FFmpeg did not create an output file.");
                    long limit = settings.SocialPreset == null ? 0 : settings.SocialPreset.Bytes(settings.Production.Premium);
                    if (limit > 0 && new FileInfo(stage).Length > limit)
                        throw new IOException("The export exceeds this platform's size limit. Try Target bitrate or lower the video quality.");
                    if (overwrite && File.Exists(target)) File.Replace(stage, target, null);
                    else File.Move(stage, target);
                }
                finally
                {
                    try { File.Delete(stage); }
                    finally { if (acquired) mutex.ReleaseMutex(); }
                }
            }
        }

        private static void Encode(string ffmpeg, ReelSettings settings, ReelPlan plan,
            string stage, CancellationToken token, Action<long, long> progress)
        {
            if (plan.FrameCount > Int64.MaxValue) throw new InvalidOperationException("The selected loop is too long to export. Choose a different duration.");
            long count = (long)plan.FrameCount;
            string audio = " -an ";
            if (!String.IsNullOrEmpty(settings.Production.AudioPath))
            {
                bool joint = settings.Production.AudioTiming == "Perfect audio and video loop";
                bool loop = settings.Production.AudioTiming == "Match video - repeat audio";
                string audioFilter = "apad";
                if (joint)
                {
                    long samples = Math.Max(1, (long)Math.Round((decimal)settings.AudioFrames * 48000 / settings.Fps));
                    audioFilter = "aresample=48000,apad,atrim=end_sample=" + samples + ",aloop=loop=-1:size=" + samples;
                }
                audio = (loop ? " -stream_loop -1" : "") + " -i " + Quote(settings.Production.AudioPath) +
                    " -map 0:v:0 -map 1:a:0 -af " + Quote(audioFilter) + " -c:a " + (settings.Format == "WebM" ? "libopus" : "aac") +
                    " -t " + ((decimal)count / settings.Fps).ToString("0.#########", CultureInfo.InvariantCulture) + " ";
            }
            string args = String.Format(CultureInfo.InvariantCulture,
                "-hide_banner -loglevel error -f rawvideo -pixel_format bgra -video_size {0}x{1} -framerate {2} -i pipe:0",
                settings.Width, settings.Height, settings.Fps) + audio +
                (HardwareOptions(ffmpeg, settings, token) ?? VideoOptions(settings)) + " " + Quote(stage);
            token.ThrowIfCancellationRequested();
            var filters = new ReelFilterChain(settings.Filters, settings.Width, settings.Height, settings.Format == "WebM");
            using (var process = Start(ffmpeg, args, true))
            using (token.Register(() => Kill(process)))
            using (var bitmap = new Bitmap(settings.Width, settings.Height, PixelFormat.Format32bppArgb))
            using (var graphics = Graphics.FromImage(bitmap))
            using (var gpu = settings.Production.GpuRendering && filters.HasAcceleratedStages
                ? ReelCompute.TryCreate(bitmap.Width, bitmap.Height) : null)
            {
                var error = process.StandardError.ReadToEndAsync();
                var bounds = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
                var pixels = new byte[bitmap.Width * 4 * bitmap.Height];
                var timer = Stopwatch.StartNew();
                try
                {
                    Stream stdin = process.StandardInput.BaseStream;
                    for (long frame = 0; frame < count; frame++)
                    {
                        token.ThrowIfCancellationRequested();
                        graphics.Clear(Color.Transparent);
                        if (gpu == null || !plan.HasMediaBackdrop || !gpu.Draw(plan, frame, bitmap, graphics, settings.Width, settings.Height))
                        {
                            plan.Draw(graphics, frame);
                        }
                        var data = bitmap.LockBits(bounds, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                        try { Marshal.Copy(data.Scan0, pixels, 0, pixels.Length); }
                        finally { bitmap.UnlockBits(data); }
                        filters.Apply(pixels, plan.FilterTime(frame), gpu);
                        stdin.Write(pixels, 0, pixels.Length);
                        if (timer.ElapsedMilliseconds >= 200 || frame == count - 1)
                        {
                            progress(frame + 1, count);
                            timer.Restart();
                        }
                    }
                    stdin.Close();
                    Finish(process, error, token);
                }
                catch (IOException)
                {
                    Kill(process);
                    Finish(process, error, token);
                    throw;
                }
                finally { Kill(process); }
            }
        }
    }

    internal static class ReelSuggestions
    {
        public static long[] Nearby(ReelPlan plan, int fps, int warningSeconds, int clones)
        {
            long limit = (long)fps * warningSeconds - clones - 1;
            if (limit < 1 || plan.AnimationPeriod > limit) return new long[0];
            long period = (long)plan.AnimationPeriod;
            long maxMultiple = limit / period;
            var faster = new SortedSet<long>();
            var slower = new SortedSet<long>();
            for (long divisor = 1; divisor <= period / divisor; divisor++)
            {
                if (period % divisor != 0) continue;
                AddNearby(faster, slower, divisor, period / divisor, maxMultiple, plan.MinimumStripFrames, plan.StripFrames);
                if (divisor != period / divisor)
                    AddNearby(faster, slower, period / divisor, divisor, maxMultiple, plan.MinimumStripFrames, plan.StripFrames);
            }
            return faster.Reverse().Take(2).Concat(slower.Take(2)).ToArray();
        }

        // If a strip lasts divisor * q frames, its loop with the animations lasts period * q
        // whenever q is coprime to period / divisor.
        private static void AddNearby(SortedSet<long> faster, SortedSet<long> slower, long divisor, long coprime,
            long maxMultiple, long minimum, long current)
        {
            long low = Math.Max(1, (minimum + divisor - 1) / divisor);
            long start = Math.Min(maxMultiple, (current - 1) / divisor);
            int found = 0;
            for (long q = start; q >= low && found < 2; q--)
                if (BigInteger.GreatestCommonDivisor(q, coprime) == 1) { faster.Add(q * divisor); found++; }
            found = 0;
            for (long q = Math.Max(low, current / divisor + 1); q <= maxMultiple && found < 2; q++)
                if (BigInteger.GreatestCommonDivisor(q, coprime) == 1) { slower.Add(q * divisor); found++; }
        }

        public static long SinglePass(ReelPlan plan, long limit)
        {
            if (plan.AnimationPeriod > limit || limit < plan.MinimumStripFrames) return 0;
            long unit = (long)plan.AnimationPeriod;
            long min = (plan.MinimumStripFrames + unit - 1) / unit;
            long max = limit / unit;
            if (min > max) return 0;
            long nearest = (long)Math.Round((double)plan.StripFrames / unit, MidpointRounding.AwayFromZero);
            return Math.Max(min, Math.Min(max, nearest)) * unit;
        }

        public static long ClosestPass(ReelPlan plan, long limit)
        {
            if (limit < plan.MinimumStripFrames) return 0;
            long target = Math.Max(plan.MinimumStripFrames, Math.Min(limit, plan.StripFrames));
            long radius = Math.Min(4000, Math.Max(10, target / 2));
            long best = target;
            double bestError = Double.PositiveInfinity;
            for (long length = Math.Max(plan.MinimumStripFrames, target - radius); length <= Math.Min(limit, target + radius); length++)
            {
                double error = 0;
                foreach (long period in plan.VisualPeriods)
                {
                    long phase = length % period;
                    error += Math.Min(phase, period - phase) / (double)period;
                }
                if (error < bestError || (error == bestError && Math.Abs(length - target) < Math.Abs(best - target)))
                {
                    bestError = error;
                    best = length;
                }
            }
            return best;
        }
    }

    internal sealed class ReelSuggestion
    {
        public long Frames;
        public int Fps;
        public string Description, Duration;
        public float[] Dividers;
        public override string ToString() { return Description; }
    }

    internal sealed class ReelCanvas : Panel
    {
        private Bitmap filteredFrame;
        private byte[] filteredPixels;
        private ReelFilterChain previewFilter;
        private ReelCompute previewGpu;
        private string filterKey;
        public bool ShowVideoEdge { get; set; }
        public double Aspect { get; set; }

        public ReelCanvas()
        {
            DoubleBuffered = true;
            ResizeRedraw = true;
            Aspect = 16.0 / 9;
            BackColor = Color.FromArgb(25, 30, 39);
        }

        public RectangleF Plot
        {
            get
            {
                float w = Math.Max(1f, Math.Min(ClientSize.Width - 16f, (ClientSize.Height - 16f) * (float)Aspect));
                float h = w / (float)Aspect;
                return new RectangleF((ClientSize.Width - w) / 2f, (ClientSize.Height - h) / 2f, w, h);
            }
        }

        public void Present(Graphics graphics, ReelPlan plan, int height, long frame, bool transparent, ReelFilterSpec[] filters = null, bool webm = false)
        {
            var plot = Plot;
            var state = graphics.Save();
            graphics.SetClip(plot, CombineMode.Intersect);
            graphics.FillRectangle(Brushes.DimGray, plot);
            if (transparent)
                for (int y = 0; y < plot.Height; y += 12)
                    for (int x = y % 24; x < plot.Width; x += 24)
                        graphics.FillRectangle(Brushes.Gray, plot.X + x, plot.Y + y, 12, 12);
            if (plan != null && ((plan.GpuRendering && plan.HasMediaBackdrop) ||
                (filters != null && filters.Any(filter => filter.Active))))
            {
                DrawFiltered(graphics, plan, plot, height, frame, webm, filters ?? new ReelFilterSpec[0]);
            }
            else if (plan != null)
            {
                using (var transform = new Matrix(plot.Width / (height * (float)Aspect), 0, 0,
                    plot.Height / height, plot.X, plot.Y)) graphics.Transform = transform;
                plan.Draw(graphics, frame);
            }
            graphics.Restore(state);
            if (ShowVideoEdge)
                graphics.DrawRectangle(SystemPens.ControlDarkDark, plot.X - 1, plot.Y - 1, plot.Width + 1, plot.Height + 1);
        }

        private void DrawFiltered(Graphics graphics, ReelPlan plan, RectangleF plot, int height, long frame,
            bool webm, ReelFilterSpec[] filters)
        {
            int nativeWidth = Math.Max(1, (int)Math.Round(height * Aspect));
            int width = Math.Max(1, Math.Min(nativeWidth, Math.Max((int)(450 * Aspect), ((int)plot.Width + 15) / 16 * 16)));
            int rasterHeight = Math.Max(1, (int)Math.Round(width / Aspect));
            string key = width + "x" + rasterHeight + "|" + webm + "|" + plan.GpuRendering + "|" +
                plan.HasMediaBackdrop + "|" + ReelFilterChain.Key(filters);
            if (key != filterKey)
            {
                if (filteredFrame != null) filteredFrame.Dispose();
                filteredFrame = new Bitmap(width, rasterHeight, PixelFormat.Format32bppArgb);
                filteredPixels = new byte[width * rasterHeight * 4];
                previewFilter = new ReelFilterChain(filters, width, rasterHeight, webm);
                if (previewGpu != null) previewGpu.Dispose();
                previewGpu = plan.GpuRendering && (plan.HasMediaBackdrop || previewFilter.HasAcceleratedStages)
                    ? ReelCompute.TryCreate(width, rasterHeight) : null;
                filterKey = key;
            }
            using (var raster = Graphics.FromImage(filteredFrame))
            {
                raster.ScaleTransform((float)width / nativeWidth, (float)rasterHeight / height);
                if (previewGpu == null || !plan.HasMediaBackdrop ||
                    !previewGpu.Draw(plan, frame, filteredFrame, raster, nativeWidth, height))
                {
                    raster.Clear(Color.Transparent);
                    plan.Draw(raster, frame);
                }
            }
            var bounds = new Rectangle(0, 0, width, rasterHeight);
            var bits = filteredFrame.LockBits(bounds, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            try
            {
                Marshal.Copy(bits.Scan0, filteredPixels, 0, filteredPixels.Length);
                previewFilter.Apply(filteredPixels, plan.FilterTime(frame), previewGpu);
                Marshal.Copy(filteredPixels, 0, bits.Scan0, filteredPixels.Length);
            }
            finally { filteredFrame.UnlockBits(bits); }
            graphics.InterpolationMode = InterpolationMode.Bilinear;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            graphics.DrawImage(filteredFrame, plot);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (filteredFrame != null) { filteredFrame.Dispose(); filteredFrame = null; }
                if (previewGpu != null) { previewGpu.Dispose(); previewGpu = null; }
            }
            base.Dispose(disposing);
        }
    }


    internal sealed class ReelLayoutDialog : Form
    {
        private readonly ReelCanvas canvas;
        private readonly ReelSettings options;
        private readonly ReelLayout layout;
        private readonly bool dual, wall;
        private readonly List<LayoutGrip> grips = new List<LayoutGrip>();
        private LayoutGrip active;
        private Point dragOrigin;
        private ReelLayout start;

        private sealed class LayoutGrip
        {
            public PointF Position;
            public string Text;
            public int Part;
            public bool Upper;
        }

        public ReelLayout Result { get { return layout.Copy(); } }

        public ReelLayoutDialog(ReelSettings options)
        {
            this.options = options;
            options.Production.GpuRendering = false;
            layout = ReelLayout.For(options).Copy();
            options.Production.Layout = layout;
            dual = options.Production.Template == "Double filmstrip";
            wall = options.Production.Template == "Diagonal wall";
            Text = "Edit layout - " + options.Production.Template;
            ShowIcon = false;
            StartPosition = FormStartPosition.CenterParent;
            MinimumSize = new Size(540, 420);
            ClientSize = new Size(880, 610);
            Padding = new Padding(12);
            var top = new FlowLayoutPanel { Dock = DockStyle.Top, Height = dual ? 91 : 54, WrapContents = true };
            top.Controls.Add(new Label {
                Text = "Drag the labeled handles. Turn rotates the strip. Size adjusts its height.",
                AutoSize = true, Margin = new Padding(4, 6, 8, 4)
            });
            if (dual)
            {
                var separate = new CheckBox { Text = "Move Main images independently", Checked = layout.SeparateMains, AutoSize = true };
                separate.CheckedChanged += (sender, e) =>
                {
                    if (separate.Checked && !layout.UpperMainX.HasValue)
                    { layout.UpperMainX = 100-layout.MainX; layout.UpperMainY = 100-layout.MainY; }
                    layout.SeparateMains = separate.Checked;
                    canvas.Invalidate();
                };
                top.Controls.Add(separate);
                var linked = new CheckBox { Text = "Link strip positions and angles", Checked = layout.LinkStrips, AutoSize = true };
                var frames = new CheckBox { Text = "Link frame offsets", Checked = layout.LinkFrames, AutoSize = true };
                linked.CheckedChanged += (sender, e) => { layout.LinkStrips = linked.Checked; };
                frames.CheckedChanged += (sender, e) => { layout.LinkFrames = frames.Checked; };
                top.Controls.Add(linked); top.Controls.Add(frames);
            }
            var lowerBehind = new CheckBox { Text = dual ? "Lower frame behind strip" : "Frame behind strip", Checked = layout.Lower.FrameBehind, AutoSize = true };
            CheckBox upperBehind = null;
            var frameDepth = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
            frameDepth.Controls.Add(lowerBehind);
            if (dual)
            {
                upperBehind = new CheckBox { Text = "Upper frame behind strip", Checked = layout.Upper.FrameBehind, AutoSize = true };
                frameDepth.Controls.Add(upperBehind);
                top.SetFlowBreak(top.Controls[top.Controls.Count - 1], true);
            }
            else top.SetFlowBreak(top.Controls[0], true);
            top.Controls.Add(frameDepth);
            canvas = new ReelCanvas { Dock = DockStyle.Fill, Aspect = (double)options.Width / options.Height };
            var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 36 };
            var apply = new Button { Text = "Apply", DialogResult = DialogResult.OK };
            var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
            var resetLayout = new Button { Text = "Reset layout", AutoSize = true };
            resetLayout.Click += (sender, e) =>
            {
                options.Production.Layout = null;
                var defaults = ReelLayout.For(options);
                layout.Lower.X = defaults.Lower.X; layout.Lower.Y = defaults.Lower.Y;
                layout.Lower.Angle = defaults.Lower.Angle; layout.Lower.Height = defaults.Lower.Height; layout.Lower.FrameOffset = 0;
                layout.Upper.X = defaults.Upper.X; layout.Upper.Y = defaults.Upper.Y;
                layout.Upper.Angle = defaults.Upper.Angle; layout.Upper.Height = defaults.Upper.Height; layout.Upper.FrameOffset = 0;
                layout.MainX = defaults.MainX; layout.MainY = defaults.MainY; layout.MainHeight = defaults.MainHeight;
                layout.UpperMainHeight = layout.MainAngle = layout.UpperMainAngle = 0;
                layout.UpperMainX = 100-defaults.MainX; layout.UpperMainY = 100-defaults.MainY;
                options.Production.Layout = layout;
                canvas.Invalidate();
            };
            footer.Controls.AddRange(new Control[] { apply, cancel, resetLayout });
            AcceptButton = apply; CancelButton = cancel;
            var order = new ListBox { Dock = DockStyle.Fill, AccessibleName = "Layer order" };
            var ordering = new Panel { Dock = DockStyle.Right, Width = 165, Padding = new Padding(6) };
            var orderLabel = new Label { Text = "Layers (front to back)", Dock = DockStyle.Top, Height = 23 };
            var layerButtons = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 62 };
            var up = new Button { Text = "Bring forward", AutoSize = true };
            var down = new Button { Text = "Send back", AutoSize = true };
            layerButtons.Controls.AddRange(new Control[] { up, down });
            ordering.Controls.Add(order); ordering.Controls.Add(orderLabel); ordering.Controls.Add(layerButtons);
            string lowerStrip = dual ? "Lower Strip" : wall ? "Wall" : "Strip";
            string lowerFrame = dual ? "Lower Frame" : "Frame";
            bool syncing = false;
            Action<string> refreshOrder = selected =>
            {
                var ordered = layout.OrderedLayers(options.Production.Template);
                order.Items.Clear();
                order.Items.AddRange(ordered.Reverse().ToArray());
                order.SelectedItem = selected;
                syncing = true;
                try
                {
                    lowerBehind.Checked = Array.IndexOf(ordered,lowerFrame) < Array.IndexOf(ordered,lowerStrip);
                    if (upperBehind != null)
                        upperBehind.Checked = Array.IndexOf(ordered,"Upper Frame") < Array.IndexOf(ordered,"Upper Strip");
                }
                finally { syncing = false; }
                canvas.Invalidate();
            };
            Action<string,string,bool> setDepth = (frameLayer, stripLayer, behind) =>
            {
                if (syncing) return;
                var layers = layout.OrderedLayers(options.Production.Template).ToList();
                layers.Remove(frameLayer);
                layers.Insert(layers.IndexOf(stripLayer) + (behind ? 0 : 1), frameLayer);
                layout.LayerOrder = layers.ToArray();
                refreshOrder(frameLayer);
            };
            lowerBehind.CheckedChanged += (sender, e) =>
            { if (!syncing) { layout.Lower.FrameBehind = lowerBehind.Checked; setDepth(lowerFrame,lowerStrip,lowerBehind.Checked); } };
            if (upperBehind != null)
                upperBehind.CheckedChanged += (sender, e) =>
                { if (!syncing) { layout.Upper.FrameBehind = upperBehind.Checked; setDepth("Upper Frame","Upper Strip",upperBehind.Checked); } };
            Action<int> move = delta =>
            {
                int index = order.SelectedIndex;
                if (index < 0 || index+delta < 0 || index+delta >= order.Items.Count) return;
                var layers = order.Items.Cast<string>().ToList();
                string selected = layers[index];
                layers.RemoveAt(index); layers.Insert(index+delta, selected);
                layout.LayerOrder = layers.AsEnumerable().Reverse().ToArray();
                refreshOrder(selected);
            };
            up.Click += (sender, e) => move(-1);
            down.Click += (sender, e) => move(1);
            refreshOrder(null);
            Controls.Add(canvas); Controls.Add(ordering); Controls.Add(top); Controls.Add(footer);
            canvas.Paint += (sender, e) => PaintLayout(e.Graphics);
            canvas.MouseDown += (sender, e) =>
            {
                if (e.Button != MouseButtons.Left) return;
                active = At(e.Location);
                if (active == null) return;
                dragOrigin = e.Location;
                start = layout.Copy();
                canvas.Capture = true;
            };
            canvas.MouseMove += (sender, e) =>
            {
                canvas.Cursor = active != null || At(e.Location) != null ? Cursors.SizeAll : Cursors.Default;
                if (active != null) Drag(e.Location);
            };
            canvas.MouseUp += (sender, e) => { canvas.Capture = false; active = null; };
            canvas.MouseCaptureChanged += (sender, e) => { if (!canvas.Capture) active = null; };
        }

        private PointF PointAt(float x, float y)
        {
            var plot = canvas.Plot;
            return new PointF(plot.Left + x * plot.Width / 100, plot.Top + y * plot.Height / 100);
        }

        private static PointF Offset(PointF center, float along, float perpendicular, float angle)
        {
            double theta = angle * Math.PI / 180;
            double ux = Math.Cos(theta), uy = Math.Sin(theta);
            return new PointF(center.X + (float)(along * ux - perpendicular * uy),
                center.Y + (float)(along * uy + perpendicular * ux));
        }

        private void AddStrip(ReelStrip strip, bool upper, Graphics g)
        {
            var center = PointAt(strip.X, strip.Y);
            float extent = canvas.Plot.Width * .7f;
            float half = canvas.Plot.Height * strip.Height / 200;
            g.DrawLine(Pens.AliceBlue, Offset(center, -extent, 0, strip.Angle), Offset(center, extent, 0, strip.Angle));
            grips.Add(new LayoutGrip { Position = wall ? center : Offset(center, -extent * .27f, 0, strip.Angle),
                Text = wall ? "Move wall" : "Strip", Part = 0, Upper = upper });
            grips.Add(new LayoutGrip { Position = Offset(center, -extent * .14f, half, strip.Angle), Text = "Size", Part = 1, Upper = upper });
            grips.Add(new LayoutGrip { Position = Offset(center, extent * .29f, 0, strip.Angle), Text = "Turn", Part = 2, Upper = upper });
            if (!wall)
                grips.Add(new LayoutGrip { Position = Offset(center, canvas.Plot.Width * strip.FrameOffset / 100, 0, strip.Angle),
                    Text = "Frame", Part = 3, Upper = upper });

        }

        private void PaintLayout(Graphics g)
        {
            using (var diagram = new ReelPlan(options, new ReelInput[0], null, true))
                canvas.Present(g, diagram, options.Height, 0, options.BackgroundMode == "Transparent");
            var plot = canvas.Plot;
            var state = g.Save();
            g.SetClip(plot, CombineMode.Intersect);
            grips.Clear();
            AddStrip(layout.Lower, false, g);
            if (dual) AddStrip(layout.Upper, true, g);
            AddMainGrips(false);
            if (dual) AddMainGrips(true);
            foreach (var grip in grips)
            {
                var bounds = GripRect(grip);
                g.FillRectangle(grip.Part >= 4 ? Brushes.DarkMagenta : Brushes.RoyalBlue, bounds);
                TextRenderer.DrawText(g, grip.Text, Font, Rectangle.Round(bounds), Color.White,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }
            g.Restore(state);
        }

        private void AddMainGrips(bool upper)
        {
            var center = PointAt(layout.MainPositionX(upper), layout.MainPositionY(upper));
            float angle = upper ? layout.UpperMainAngle : layout.MainAngle;
            float size = canvas.Plot.Height * (upper && layout.UpperMainHeight > 0 ? layout.UpperMainHeight : layout.MainHeight) / 200;
            size = Math.Max(30, size);
            grips.Add(new LayoutGrip { Position = center, Text = "Main", Part = 4, Upper = upper });
            grips.Add(new LayoutGrip { Position = Offset(center, size, size, angle), Text = "Size", Part = 5, Upper = upper });
            grips.Add(new LayoutGrip { Position = Offset(center, size, -size, angle), Text = "Turn", Part = 6, Upper = upper });
        }

        private static RectangleF GripRect(LayoutGrip grip)
        {
            float width = grip.Text == "Move wall" ? 65 : 46;
            return new RectangleF(grip.Position.X - width / 2, grip.Position.Y - 10, width, 20);
        }

        private LayoutGrip At(Point position)
        {
            return grips.LastOrDefault(grip => GripRect(grip).Contains(position));
        }

        private static float Clamp(float value, float min, float max) { return Math.Max(min, Math.Min(max, value)); }

        private void Drag(Point location)
        {
            var plot = canvas.Plot;
            float dx = location.X - dragOrigin.X, dy = location.Y - dragOrigin.Y;
            if (active.Part >= 4)
            {
                float sign = active.Upper ? -1 : 1;
                var center = PointAt(start.MainPositionX(active.Upper), start.MainPositionY(active.Upper));
                double first = Math.Atan2(dragOrigin.Y-center.Y, dragOrigin.X-center.X);
                double next = Math.Atan2(location.Y-center.Y, location.X-center.X);
                if (active.Part == 4)
                {
                    if (active.Upper && layout.SeparateMains)
                    {
                        layout.UpperMainX = Clamp(start.MainPositionX(true) + dx * 100 / plot.Width, -200, 300);
                        layout.UpperMainY = Clamp(start.MainPositionY(true) + dy * 100 / plot.Height, -200, 300);
                    }
                    else
                    {
                        layout.MainX = Clamp(start.MainX + sign * dx * 100 / plot.Width, -200, 300);
                        layout.MainY = Clamp(start.MainY + sign * dy * 100 / plot.Height, -200, 300);
                    }
                }
                else if (active.Part == 5)
                {
                    if (dual && layout.UpperMainHeight == 0) layout.UpperMainHeight = start.MainHeight;
                    float initial = active.Upper && start.UpperMainHeight > 0 ? start.UpperMainHeight : start.MainHeight;
                    float size = Clamp(initial + (float)(dx*Math.Cos(first)+dy*Math.Sin(first))*200/plot.Height, 1, 200);
                    if (active.Upper) layout.UpperMainHeight = size; else layout.MainHeight = size;
                }
                else
                {
                    float rotation = (float)((next-first)*180/Math.PI);
                    if (active.Upper) layout.UpperMainAngle = (start.UpperMainAngle + rotation) % 360;
                    else layout.MainAngle = (start.MainAngle + rotation) % 360;
                }
                canvas.Invalidate();
                return;
            }
            var strip = active.Upper ? layout.Upper : layout.Lower;
            var other = active.Upper ? layout.Lower : layout.Upper;
            var previous = active.Upper ? start.Upper : start.Lower;
            var otherStart = active.Upper ? start.Lower : start.Upper;
            double theta = previous.Angle * Math.PI / 180;
            switch (active.Part)
            {
                case 0:
                    float x = dx * 100 / plot.Width, y = dy * 100 / plot.Height;
                    if (dual && layout.LinkStrips)
                    {
                        x = Clamp(x, Math.Max(-200-previous.X, otherStart.X-300), Math.Min(300-previous.X, otherStart.X+200));
                        y = Clamp(y, Math.Max(-200-previous.Y, otherStart.Y-300), Math.Min(300-previous.Y, otherStart.Y+200));
                        other.X = otherStart.X - x; other.Y = otherStart.Y - y;
                    }
                    strip.X = Clamp(previous.X + x, -200, 300); strip.Y = Clamp(previous.Y + y, -200, 300);
                    break;
                case 1:
                    float normal = (float)(dy * Math.Cos(theta) - dx * Math.Sin(theta));
                    strip.Height = Clamp(previous.Height + normal * 200 / plot.Height, 1, 100);
                    break;
                case 2:
                    var center = PointAt(strip.X, strip.Y);
                    double initial = Math.Atan2(dragOrigin.Y - center.Y, dragOrigin.X - center.X);
                    double target = Math.Atan2(location.Y - center.Y, location.X - center.X);
                    float angle = (float)((target - initial) * 180 / Math.PI);
                    strip.Angle = (previous.Angle + angle + 540) % 360 - 180;
                    if (dual && layout.LinkStrips) other.Angle = (otherStart.Angle + angle + 540) % 360 - 180;
                    break;
                case 3:
                    float delta = (float)(dx * Math.Cos(theta) + dy * Math.Sin(theta)) * 100 / plot.Width;
                    if (dual && layout.LinkFrames)
                    {
                        delta = Clamp(delta, Math.Max(-60 - previous.FrameOffset, otherStart.FrameOffset - 60),
                            Math.Min(60 - previous.FrameOffset, otherStart.FrameOffset + 60));
                        other.FrameOffset = otherStart.FrameOffset - delta;
                    }
                    strip.FrameOffset = Clamp(previous.FrameOffset + delta, -60, 60);
                    break;
            }
            canvas.Invalidate();
        }
    }

    internal sealed class ReelSceneDialog : Form
    {
        private readonly ReelSettings options;
        private readonly ReelInput[] inputs;
        private readonly List<ReelElement> elements;
        private readonly ListBox layers = new ListBox { Dock = DockStyle.Fill };
        private readonly Panel fields = new Panel { Dock = DockStyle.Fill, AutoScroll = true };
        private readonly ComboBox source = new ComboBox { Dock = DockStyle.Top, DropDownStyle = ComboBoxStyle.DropDownList };
        private readonly ReelCanvas canvas;
        private readonly CheckBox tiltMode, distortMode;
        private int cornerIndex = -1;
        private string[] fontNames;
        private readonly List<Action> syncFields = new List<Action>();
        private readonly Dictionary<string, Image> editorImages = new Dictionary<string, Image>(StringComparer.OrdinalIgnoreCase);
        private Point origin;
        private ReelElement drag, initial;
        private string gesture;
        private bool updating;
        private ReelElement Selected { get { return layers.SelectedItem as ReelElement; } }
        public bool SaveTemplate { get; private set; }
        public ReelElement[] Result { get { return elements.Select(element => element.Copy()).ToArray(); } }

        public ReelSceneDialog(ReelSettings options, ReelInput[] inputs)
        {
            this.options = options;
            this.inputs = inputs;
            elements = (ReelElement.CopyScene(options.Production.Scene) ?? new ReelElement[0]).ToList();
            options.BackgroundMode = options.BackgroundMode == "Transparent" ? "Transparent" : "Color";
            options.Production.GpuRendering = false;
            options.EditorImages = editorImages;
            Text = "Edit layout - " + ReelPlan.TemplateTitle(options.Production.Template);
            ShowIcon = false;
            StartPosition = FormStartPosition.CenterParent;
            ClientSize = new Size(1110, 665);
            MinimumSize = new Size(825, 490);
            Padding = new Padding(9);

            var addList = new ComboBox { Dock = DockStyle.Fill, DropDownStyle = ComboBoxStyle.DropDownList, AccessibleName = "Add a layer" };
            addList.Items.AddRange(new[] { "Add a layer...", "Moving strip", "Moving strip with main", "Image", "Jumping strip",
                "Jumping grid", "Jumping list", "Moving strip with jumping frame", "Image carousel", "Color panel", "Caption", "Text" });
            addList.SelectedIndex = 0;
            addList.SelectedIndexChanged += (sender, e) =>
            {
                if (addList.SelectedIndex < 1) return;
                AddLayer(addList.Text);
                addList.SelectedIndex = 0;
            };

            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            var back = new Button { Text = "Send back", AutoSize = true };
            var forward = new Button { Text = "Bring forward", AutoSize = true };
            var remove = new Button { Text = "Remove", AutoSize = true };
            actions.Controls.AddRange(new Control[] { forward, back, remove });
            var inspector = new TableLayoutPanel { Dock = DockStyle.Right, Width = 350, ColumnCount = 1, RowCount = 5 };
            inspector.RowStyles.Add(new RowStyle(SizeType.Absolute, 26));
            inspector.RowStyles.Add(new RowStyle(SizeType.Absolute, 33));
            inspector.RowStyles.Add(new RowStyle(SizeType.Percent, 30));
            inspector.RowStyles.Add(new RowStyle(SizeType.Absolute, 36));
            inspector.RowStyles.Add(new RowStyle(SizeType.Percent, 70));
            inspector.Controls.Add(new Label { Text = "Layers (front to back)", AutoSize = true }, 0, 0);
            inspector.Controls.Add(addList, 0, 1);
            inspector.Controls.Add(layers, 0, 2);
            inspector.Controls.Add(actions, 0, 3);
            var editor = new Panel { Dock = DockStyle.Fill };
            editor.Controls.Add(fields);
            editor.Controls.Add(source);
            inspector.Controls.Add(editor, 0, 4);

            foreach (string name in inputs.Select(input => Path.GetFileName(input.Path)).Distinct(StringComparer.OrdinalIgnoreCase))
                source.Items.Add(name);
            source.AccessibleName = "Input image";
            source.SelectedIndexChanged += (sender, e) =>
            {
                if (updating || Selected == null || Selected.Kind != "Image") return;
                Selected.ImageName = source.SelectedItem as string;
                LoadImage(Selected.ImageName);
                canvas.Invalidate();
                layers.Refresh();
            };
            layers.FormattingEnabled = true;
            layers.Format += (sender, e) =>
            {
                var layer = e.ListItem as ReelElement;
                if (layer != null) e.Value = (elements.Count-elements.IndexOf(layer)) + ". " + layer;
            };
            layers.SelectedIndexChanged += (sender, e) => Inspect();
            remove.Click += (sender, e) =>
            {
                var selected = Selected;
                if (selected == null) return;
                int at = elements.IndexOf(selected);
                if (String.IsNullOrEmpty(selected.Group)) elements.RemoveAt(at);
                else elements.RemoveAll(layer => layer.Group == selected.Group);
                Reload(elements.Count == 0 ? null : elements[Math.Min(at, elements.Count-1)]);
            };
            back.Click += (sender, e) => MoveLayer(-1);
            forward.Click += (sender, e) => MoveLayer(1);

            canvas = new ReelCanvas { Dock = DockStyle.Fill, Aspect = (double)options.Width / options.Height, ShowVideoEdge = true };
            canvas.Paint += (sender, e) => PaintScene(e.Graphics);
            canvas.MouseDown += (sender, e) => BeginGesture(e);
            canvas.MouseMove += (sender, e) => DragGesture(e.Location);
            canvas.MouseUp += (sender, e) => { canvas.Capture = false; drag = null; };
            canvas.MouseCaptureChanged += (sender, e) => { if (!canvas.Capture) drag = null; };

            var strip = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 50, WrapContents = true };
            strip.Controls.Add(new Label { AutoSize = true, Text =
                "Drag a layer to move it. Use the square to resize and the circle to rotate." });
            tiltMode = new CheckBox { Text = "Tilt", Appearance = Appearance.Button, AutoSize = true };
            distortMode = new CheckBox { Text = "Distort corners", Appearance = Appearance.Button, AutoSize = true };
            tiltMode.CheckedChanged += (sender, e) => { if (tiltMode.Checked) distortMode.Checked = false; canvas.Invalidate(); };
            distortMode.CheckedChanged += (sender, e) => { if (distortMode.Checked) tiltMode.Checked = false; canvas.Invalidate(); };
            var resetCorners = new Button { Text = "Reset corners", AutoSize = true };
            resetCorners.Click += (sender, e) =>
            { if (Selected != null) { Selected.Corners = null; Selected.Perspective = 0; canvas.Invalidate(); } };
            strip.Controls.AddRange(new Control[] { tiltMode, distortMode, resetCorners });
            var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 38 };
            var apply = new Button { Text = "Apply", DialogResult = DialogResult.OK };
            var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
            var save = new Button { Text = "Save as template...", AutoSize = true };
            save.Click += (sender, e) => { SaveTemplate = true; DialogResult = DialogResult.OK; };
            footer.Controls.AddRange(new Control[] { cancel, apply, save });
            AcceptButton = apply; CancelButton = cancel;
            Controls.Add(canvas); Controls.Add(inspector); Controls.Add(strip); Controls.Add(footer);
            foreach (var element in elements.Where(layer => layer.Kind == "Image")) LoadImage(element.ImageName);
            Reload(elements.LastOrDefault());
        }

        private void LoadImage(string name)
        {
            if (String.IsNullOrEmpty(name) || editorImages.ContainsKey(name)) return;
            var input = inputs.FirstOrDefault(item => String.Equals(Path.GetFileName(item.Path), name, StringComparison.OrdinalIgnoreCase));
            if (input == null) return;
            try
            {
                using (var stream = File.OpenRead(input.Path))
                using (var image = Image.FromStream(stream)) editorImages[name] = new Bitmap(image);
            }
            catch (ArgumentException) { }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
                foreach (var image in editorImages.Values) image.Dispose();
            base.Dispose(disposing);
        }

        private void AddLayer(string kind)
        {
            var element = new ReelElement { Kind = kind, Id = Guid.NewGuid().ToString("N") };
            if (kind == "Image" || kind == "Image carousel")
            {
                element.Width = 35; element.Height = 45;
                if (kind == "Image" && source.Items.Count > 0) element.ImageName = source.Items[0] as string;
                LoadImage(element.ImageName);
            }
            if (kind == "Color panel") { element.Color = Color.FromArgb(32, 45, 59).ToArgb(); element.Height = 24; }
            if (kind == "Caption") element.Height = 14;
            if (kind == "Text") { element.Height = 30; element.Caption = "Text"; element.FontSize = 25; element.Bold = false; }
            if (ReelElement.HasMain(kind))
            {
                var pair = ReelElement.SplitPair(element, Guid.NewGuid().ToString("N")).ToArray();
                if (element.HasLockedGridShape) FitGridSize(element, false);
                elements.AddRange(pair);
            }
            else elements.Add(element);
            Reload(element);
        }

        private void MoveLayer(int delta)
        {
            int from = elements.IndexOf(Selected), to = from + delta;
            if (from < 0 || to < 0 || to >= elements.Count) return;
            var element = elements[from];
            elements.RemoveAt(from);
            elements.Insert(to, element);
            Reload(element);
        }

        private void Reload(ReelElement selection)
        {
            updating = true;
            try
            {
                layers.Items.Clear();
                layers.Items.AddRange(elements.AsEnumerable().Reverse().Cast<object>().ToArray());
                layers.SelectedItem = selection;
            }
            finally { updating = false; }
            Inspect();
        }

        private void Inspect()
        {
            if (updating) return;
            updating = true;
            try
            {
                foreach (Control old in fields.Controls.Cast<Control>().ToArray()) old.Dispose();
                syncFields.Clear();
                var element = Selected;
                source.Visible = element != null && element.Kind == "Image";
                source.SelectedIndex = element == null || String.IsNullOrEmpty(element.ImageName) ? -1 : source.Items.IndexOf(element.ImageName);
                if (element == null) return;
                var table = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
                table.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 113));
                table.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
                fields.Controls.Add(table);
                if (source.Visible && !String.IsNullOrEmpty(element.ImageName) && source.SelectedIndex < 0)
                    Row(table, "", new Label { Text = "Saved image is unavailable. Choose a replacement above." }, 42);
                Number(table, "Center X (%)", () => element.X, n => element.X = n, -10000, 10000, true);
                Number(table, "Center Y (%)", () => element.Y, n => element.Y = n, -10000, 10000, true);
                Action syncHeight = null;
                Action syncWidth = Number(table, "Width (%)", () => element.Width, n =>
                {
                    element.Width = n;
                    if (element.HasLockedGridShape) { FitGridSize(element, true); syncHeight(); }
                }, .1m, 10000, true);
                syncHeight = Number(table, "Height (%)", () => element.Height, n =>
                {
                    element.Height = n;
                    if (element.HasLockedGridShape) { FitGridSize(element, false); syncWidth(); }
                }, .1m, 10000, true);
                Action updateGridShape = () =>
                {
                    if (!element.HasLockedGridShape) return;
                    FitGridSize(element, true);
                    syncWidth(); syncHeight();
                };
                Number(table, "Rotation (°)", () => element.Rotation, n => element.Rotation = n, -3600, 3600, false);
                Number(table, "Tilt (°)", () => element.Tilt, n => element.Tilt = n, -82, 82, false);

                Number(table, "Opacity (%)", () => element.Opacity, n => element.Opacity = n, 0, 100, true);
                if (element.Kind == "Caption" || element.Kind == "Text") TextFields(table, element);
                if (element.Kind == "Color panel")
                    LayerColor(table, "Color", element.Color, value => element.Color = value);
                bool menu = element.Kind.StartsWith("Jumping ", StringComparison.Ordinal) || element.Kind.StartsWith("Moving ", StringComparison.Ordinal);
                if (menu || element.Kind == "Image carousel")
                {
                    Toggle(table, "Reverse strip direction", element.Reverse, value => element.Reverse = value);
                    Toggle(table, "Reverse strip order", element.ReverseOrder, value => element.ReverseOrder = value);
                }
                if (menu)
                {
                    if (element.Kind != "Jumping list")
                        Number(table, "Columns", () => element.Columns, n => { element.Columns = (int)n; updateGridShape(); }, 1, 64, false, 0);
                    if (element.Kind == "Jumping grid" || element.Kind == "Jumping list")
                        Number(table, "Rows", () => element.Rows, n => { element.Rows = (int)n; updateGridShape(); }, 1, 64, false, 0);
                    if (element.Kind == "Jumping grid")
                    {
                        Toggle(table, "Lock grid proportions", element.LockGridProportions, value =>
                        {
                            element.LockGridProportions = value;
                            updateGridShape();
                        });
                        Toggle(table, "Page through remaining images", element.PaginateGrid, value => element.PaginateGrid = value);
                    }
                    Toggle(table, "Frame behind images", element.FrameBehind, value => element.FrameBehind = value);
                }
            }
            finally { updating = false; canvas.Invalidate(); }
        }

        private void LayerColor(TableLayoutPanel table, string name, int current, Action<int> save)
        {
            var color = Color.FromArgb(current);
            var picker = new Button { Text = ColorTranslator.ToHtml(color), AccessibleName = name };
            picker.Click += (sender, e) =>
            {
                using (var dialog = new ColorDialog { Color = color, FullOpen = true })
                    if (dialog.ShowDialog(this) == DialogResult.OK)
                    {
                        color = dialog.Color;
                        picker.Text = ColorTranslator.ToHtml(color);
                        save(color.ToArgb());
                        canvas.Invalidate();
                    }
            };
            Row(table, name, picker);
        }

        private sealed class LayerTextEditor : RichTextBox
        {
            protected override bool ProcessCmdKey(ref Message message, Keys keyData)
            {
                if (Multiline && (keyData == Keys.Enter || keyData == (Keys.Shift | Keys.Enter)))
                {
                    SelectedText = "\n";
                    return true;
                }
                return base.ProcessCmdKey(ref message, keyData);
            }
        }

        private void TextFields(TableLayoutPanel table, ReelElement element)
        {
            bool multiline = element.Kind == "Text";
            var caption = new LayerTextEditor { Multiline = multiline, WordWrap = multiline, HideSelection = false, DetectUrls = false,
                ScrollBars = multiline ? RichTextBoxScrollBars.Vertical : RichTextBoxScrollBars.None, AccessibleName = "Text content",
                ForeColor = Color.Black, BackColor = Color.White };
            caption.Text = element.Caption ?? "";
            var fallback = element.BaseTextStyle();
            string lastText = caption.Text;
            var textColors = Enumerable.Repeat(element.Color, lastText.Length).ToArray();
            caption.SelectAll();
            SetTextStyle(caption, fallback);
            int start = 0;
            foreach (var run in element.TextRuns ?? new ReelTextRun[0])
            {
                int length = Math.Min(caption.TextLength - start, Math.Max(0, run.Length));
                if (length <= 0) continue;
                caption.Select(start, length);
                SetTextStyle(caption, run);
                for (int i = start; i < start + length; i++) textColors[i] = run.Color;
                start += length;
            }
            caption.Select(0, 0);
            Row(table, "Text", caption, multiline ? 116 : 43);
            Row(table, "", new Label { Text = "Select text to format it. Without a selection, formatting applies to the whole layer." }, 34);
            if (fontNames == null)
                using (var installed = new System.Drawing.Text.InstalledFontCollection())
                    fontNames = installed.Families.Select(family => family.Name)
                        .Distinct(StringComparer.CurrentCultureIgnoreCase).OrderBy(name => name,StringComparer.CurrentCultureIgnoreCase).ToArray();
            var font = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, AccessibleName = "Installed font" };
            font.Items.AddRange(fontNames);
            Row(table, "Font", font);
            var size = new NumericUpDown { Minimum = 1, Maximum = 1000, DecimalPlaces = 1, AccessibleName = "Font size (%)" };
            Row(table, "Font size (%)", size);
            var styles = new TableLayoutPanel { ColumnCount = 2, RowCount = 2, Margin = new Padding(0) };
            for (int i = 0; i < 2; i++)
            {
                styles.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
                styles.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
            }
            var buttons = new List<KeyValuePair<FontStyle, CheckBox>>();
            var color = new Button { AccessibleName = "Text color" };
            bool synchronizing = false;
            Action sync = () =>
            {
                if (synchronizing) return;
                synchronizing = true;
                try
                {
                    using (var selected = caption.SelectionFont)
                    {
                        var selection = GetTextFormat(caption);
                        font.SelectedIndex = (selection.Mask & TextFaceMask) == 0 ? -1 : Array.FindIndex(fontNames,
                            name => String.Equals(name, selection.Face, StringComparison.CurrentCultureIgnoreCase));
                        if (selected != null) size.Value = Math.Max(size.Minimum, Math.Min(size.Maximum, (decimal)selected.SizeInPoints * 2.5m));
                        foreach (var item in buttons)
                            item.Value.Checked = selected != null && (selected.Style & item.Key) != 0;
                    }
                    Color current = PreviewTextColor(textColors, caption.SelectionStart, caption.SelectionLength, element.Color);
                    color.Text = current.IsEmpty ? "Mixed colors" : ColorTranslator.ToHtml(current);
                }
                finally { synchronizing = false; }
            };
            Action save = () =>
            {
                int at = caption.SelectionStart, count = caption.SelectionLength;
                var runs = new List<ReelTextRun>();
                ReadTextStyles(caption, 0, caption.TextLength, textColors, runs);
                caption.Select(at, count);
                element.Caption = caption.Text;
                element.TextRuns = runs.ToArray();
                var style = runs.FirstOrDefault();
                if (style != null) element.SetBaseTextStyle(style);
                canvas.Invalidate();
            };
            Action<Action<ReelTextRun>> format = change =>
            {
                if (synchronizing) return;
                synchronizing = true;
                try
                {
                    int at = caption.SelectionStart, count = caption.SelectionLength;
                    if (count == 0) caption.SelectAll();
                    int begin = caption.SelectionStart;
                    var affected = new List<ReelTextRun>();
                    ReadTextStyles(caption, begin, caption.SelectionLength, textColors, affected);
                    if (affected.Count == 0) affected.Add(element.BaseTextStyle());
                    foreach (var run in affected)
                    {
                        caption.Select(begin, run.Length);
                        change(run);
                        for (int i = begin; i < begin + run.Length; i++) textColors[i] = run.Color;
                        SetTextStyle(caption, run);
                        if (caption.TextLength == 0) element.SetBaseTextStyle(run);
                        begin += run.Length;
                    }
                    caption.Select(at, count);
                    save();
                }
                finally { synchronizing = false; }
                sync();
            };
            font.SelectedIndexChanged += (sender, e) =>
            {
                if (synchronizing) return;
                string chosen = font.SelectedItem as string;
                if (chosen != null) format(run => run.Font = chosen);
            };
            size.ValueChanged += (sender, e) => format(run => run.Size = (float)size.Value);
            foreach (var flag in new[] { FontStyle.Bold, FontStyle.Italic, FontStyle.Underline, FontStyle.Strikeout })
            {
                string label = flag == FontStyle.Strikeout ? "Strikethrough" : flag.ToString();
                var button = new CheckBox { Text = label, AccessibleName = label, Appearance = Appearance.Button,
                    Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter, Margin = new Padding(2) };
                button.Click += (sender, e) => format(run => run.Style = button.Checked ? run.Style | flag : run.Style & ~flag);
                styles.Controls.Add(button);
                buttons.Add(new KeyValuePair<FontStyle, CheckBox>(flag, button));
            }
            Row(table, "", styles, 62);
            color.Click += (sender, e) =>
            {
                Color selectedColor = PreviewTextColor(textColors, caption.SelectionStart, caption.SelectionLength, element.Color);
                using (var dialog = new ColorDialog { Color = selectedColor.IsEmpty ? Color.FromArgb(element.Color) : selectedColor, FullOpen = true })
                    if (dialog.ShowDialog(this) == DialogResult.OK) format(run => run.Color = dialog.Color.ToArgb());
            };
            Row(table, "Text color", color);
            LayerColor(table, "Outline color", element.OutlineColor, value => element.OutlineColor = value);
            Number(table, "Outline (px at 1080p)", () => element.OutlineWidth, value => element.OutlineWidth = value, 0, 200, false);
            var align = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            align.Items.AddRange(new[] { "Left", "Center", "Right" });
            align.SelectedItem = element.TextAlignment ?? "Center";
            align.SelectedIndexChanged += (sender, e) => { element.TextAlignment = align.Text; canvas.Invalidate(); };
            Row(table, "Alignment", align);
            caption.SelectionChanged += (sender, e) => sync();
            caption.TextChanged += (sender, e) =>
            {
                if (synchronizing) return;
                synchronizing = true;
                try
                {
                    int at = caption.SelectionStart, count = caption.SelectionLength;
                    string current = caption.Text;
                    textColors = UpdateTextColors(lastText, current, at, textColors, element.Color);
                    lastText = current;
                    caption.SelectAll();
                    caption.SelectionColor = Color.Black;
                    caption.Select(at, count);
                    save();
                }
                finally { synchronizing = false; }
                sync();
            };
            sync();
        }

        private static Color PreviewTextColor(int[] colors, int start, int count, int defaultColor)
        {
            if (colors.Length == 0) return Color.FromArgb(defaultColor);
            int index = Math.Min(colors.Length - 1, count == 0 ? Math.Max(0, start - 1) : start);
            int color = colors[index];
            for (int i = start + 1; i < Math.Min(colors.Length, start + count); i++)
                if (colors[i] != color) return Color.Empty;
            return Color.FromArgb(color);
        }

        private static int[] UpdateTextColors(string previous, string current, int caret, int[] colors, int defaultColor)
        {
            if (previous == current) return colors;
            int suffix = 0;
            int maxSuffix = Math.Min(previous.Length, current.Length - Math.Min(caret, current.Length));
            while (suffix < maxSuffix && previous[previous.Length - suffix - 1] == current[current.Length - suffix - 1]) suffix++;
            int prefix = 0;
            int maxPrefix = Math.Min(previous.Length, current.Length) - suffix;
            while (prefix < maxPrefix && previous[prefix] == current[prefix]) prefix++;
            var updated = new int[current.Length];
            int colorIndex = previous.Length - suffix > prefix ? prefix : Math.Max(0, prefix - 1);
            int insertionColor = colors.Length > 0 ? colors[colorIndex] : defaultColor;
            Array.Copy(colors, updated, prefix);
            for (int i = prefix; i < updated.Length - suffix; i++) updated[i] = insertionColor;
            Array.Copy(colors, colors.Length - suffix, updated, updated.Length - suffix, suffix);
            return updated;
        }

        private static void SetTextStyle(RichTextBox caption, ReelTextRun run)
        {
            using (var font = ReelPlan.CreateLayerFont(run.Font, Math.Max(1, run.Size / 2.5f), run.Style, GraphicsUnit.Point))
                caption.SelectionFont = font;
            caption.SelectionColor = Color.Black;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct RichEditFormat
        {
            public uint Size, Mask, Effects;
            public int Height, Offset;
            public uint Color;
            public byte CharacterSet, PitchAndFamily;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string Face;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessage(IntPtr handle, int message, IntPtr parameter, ref RichEditFormat format);

        private const uint TextFaceMask = 0x20000000;
        private const uint TextStyleMask = TextFaceMask | 0x8000000F; // Face, size, bold, italic, underline and strikeout.

        private static RichEditFormat GetTextFormat(RichTextBox caption)
        {
            const int getCharFormat = 0x043A;
            var format = new RichEditFormat { Size = (uint)Marshal.SizeOf(typeof(RichEditFormat)) };
            SendMessage(caption.Handle, getCharFormat, new IntPtr(1), ref format);
            return format;
        }

        private static void ReadTextStyles(RichTextBox caption, int start, int count, int[] colors, List<ReelTextRun> result)
        {
            if (count == 0) return;
            caption.Select(start, count);
            var selection = GetTextFormat(caption);
            if (count > 1 && (selection.Mask & TextStyleMask) != TextStyleMask)
            {
                int half = count / 2;
                ReadTextStyles(caption, start, half, colors, result);
                ReadTextStyles(caption, start + half, count - half, colors, result);
                return;
            }
            using (var font = caption.SelectionFont)
            {
                var face = font ?? caption.Font;
                int stop = start + count;
                for (int index = start; index < stop;)
                {
                    int end = index + 1;
                    while (end < stop && colors[end] == colors[index]) end++;
                    var run = new ReelTextRun { Length = end - index, Color = colors[index],
                        Font = String.IsNullOrEmpty(selection.Face) ? face.Name : selection.Face,
                        Size = (float)Math.Round(face.SizeInPoints * 2.5, 2), Style = face.Style };
                    if (result.Count > 0 && result[result.Count - 1].SameStyle(run)) result[result.Count - 1].Length += run.Length;
                    else result.Add(run);
                    index = end;
                }
            }
        }

        private static void Row(TableLayoutPanel table, string name, Control field, int rowHeight = 30)
        {
            int row = table.RowCount++;
            table.RowStyles.Add(new RowStyle(SizeType.Absolute, rowHeight));
            field.Dock = DockStyle.Fill;
            if (String.IsNullOrEmpty(name))
            {
                table.Controls.Add(field, 0, row);
                table.SetColumnSpan(field, 2);
            }
            else
            {
                table.Controls.Add(new Label { Text = name, TextAlign = ContentAlignment.MiddleLeft, Dock = DockStyle.Fill }, 0, row);
                table.Controls.Add(field, 1, row);
            }
        }

        private void Toggle(TableLayoutPanel table, string label, bool checkedValue, Action<bool> write)
        {
            var check = new CheckBox { Text = label, Checked = checkedValue };
            check.CheckedChanged += (sender, e) => { write(check.Checked); canvas.Invalidate(); };
            Row(table, "", check);
        }

        private void FitGridSize(ReelElement layer, bool widthChanged)
        {
            float heightPerWidth = options.Width / (options.Height * layer.GridRatio);
            if (widthChanged) layer.Height = layer.Width * heightPerWidth;
            else layer.Width = layer.Height / heightPerWidth;
        }

        private Action Number(TableLayoutPanel table, string label, Func<float> read, Action<float> write,
            decimal min, decimal max, bool percent, int decimals = 1)
        {
            var field = new NumericUpDown { Minimum = min, Maximum = max, DecimalPlaces = decimals, Increment = 1,
                Dock = DockStyle.Right, Width = 78, AccessibleName = label };
            var row = new Panel();
            TrackBar slider = null;
            if (percent)
            {
                slider = new TrackBar { Dock = DockStyle.Fill, Minimum = 0, Maximum = (int)Math.Min(150, max),
                    TickStyle = TickStyle.None, AutoSize = false, AccessibleName = label + " slider" };
                row.Controls.Add(slider);
            }
            row.Controls.Add(field);
            bool syncing = false;
            Action sync = () =>
            {
                syncing = true;
                try
                {
                    float value = read();
                    if (Single.IsNaN(value) || Single.IsInfinity(value)) value = 0;
                    field.Value = Math.Round(Math.Max(min, Math.Min(max, (decimal)value)), decimals);
                    if (slider != null) slider.Value = Math.Max(0, Math.Min(slider.Maximum, (int)Math.Round(field.Value)));
                }
                finally { syncing = false; }
            };
            Action<decimal> update = value =>
            {
                if (syncing || value < min || value > max) return;
                write((float)value);
                syncing = true;
                try { if (slider != null) slider.Value = Math.Max(0, Math.Min(slider.Maximum, (int)Math.Round(value))); }
                finally { syncing = false; }
                canvas.Invalidate();
            };
            field.ValueChanged += (sender, e) => update(field.Value);
            field.TextChanged += (sender, e) =>
            {
                decimal typed;
                if (Decimal.TryParse(field.Text, NumberStyles.Number, CultureInfo.CurrentCulture, out typed)) update(typed);
            };
            if (slider != null) slider.ValueChanged += (sender, e) => { if (!syncing) field.Value = Math.Max(min, Math.Min(max, slider.Value)); };
            syncFields.Add(sync);
            sync();
            Row(table, label, row);
            return sync;
        }

        private PointF[] Outline(ReelElement layer, bool fitImage = false)
        {
            var plot = canvas.Plot;
            var box = ReelPlan.LayerBounds(layer,plot.Width,plot.Height);
            float cx = plot.Left+box.Left+box.Width/2, cy = plot.Top+box.Top+box.Height/2;
            float w = box.Width, h = box.Height;
            Image image;
            if (fitImage && layer.Kind == "Image" && !String.IsNullOrEmpty(layer.ImageName) &&
                layer.Corners == null && editorImages.TryGetValue(layer.ImageName,out image))
            {
                float scale = Math.Min(w / image.Width,h / image.Height);
                w = image.Width*scale; h = image.Height*scale;
            }
            var corners = ReelPlan.LayerCorners(layer,w,h);
            using (var rotation = new Matrix())
            {
                rotation.Translate(cx,cy);
                rotation.Rotate(layer.Rotation % 360);
                rotation.TransformPoints(corners);
            }
            return corners;
        }

        private void PaintScene(Graphics graphics)
        {
            options.Production.Scene = elements.ToArray();
            using (var scene = new ReelPlan(options, inputs, null, true))
                canvas.Present(graphics, scene, options.Height, scene.StripFrames / 5,
                    options.BackgroundMode == "Transparent");
            if (Selected == null) return;
            var corners = Outline(Selected);
            graphics.DrawPolygon(Pens.White, corners);
            if (distortMode.Checked)
            {
                foreach (var corner in corners) graphics.FillRectangle(Brushes.DeepSkyBlue, GripBounds(corner));
            }
            else if (tiltMode.Checked) graphics.FillRectangle(Brushes.DeepSkyBlue, GripBounds(corners[1]));
            else
            {
                graphics.FillEllipse(Brushes.DeepSkyBlue, GripBounds(RotationPoint(corners)));
                graphics.FillRectangle(Brushes.DeepSkyBlue, GripBounds(corners[2]));
            }
        }

        private static RectangleF GripBounds(PointF point) { return new RectangleF(point.X-6, point.Y-6, 12, 12); }
        private static PointF RotationPoint(PointF[] corners)
        {
            float x = (corners[0].X + corners[1].X) / 2, y = (corners[0].Y + corners[1].Y) / 2;
            float dx = corners[1].X-corners[0].X, dy = corners[1].Y-corners[0].Y;
            float length = Math.Max(1, (float)Math.Sqrt(dx*dx+dy*dy));
            return new PointF(x + 16*dy/length, y - 16*dx/length);
        }

        private void BeginGesture(MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            gesture = "Move";
            cornerIndex = -1;
            var selected = Selected;
            if (selected != null)
            {
                var outline = Outline(selected);
                if (distortMode.Checked)
                {
                    cornerIndex = Array.FindIndex(outline, point => GripBounds(point).Contains(e.Location));
                    if (cornerIndex >= 0) gesture = "Distort";
                }
                else if (tiltMode.Checked)
                {
                    if (GripBounds(outline[1]).Contains(e.Location)) gesture = "Tilt";
                }
                else if (GripBounds(outline[2]).Contains(e.Location)) gesture = "Resize";
                else if (GripBounds(RotationPoint(outline)).Contains(e.Location)) gesture = "Rotate";
            }
            if (gesture == "Move")
            {
                selected = null;
                for (int i = elements.Count-1; i >= 0; i--)
                    using (var path = new GraphicsPath())
                    {
                        if (elements[i].Opacity <= 0) continue;
                        path.AddPolygon(Outline(elements[i], true));
                        if (path.IsVisible(e.Location)) { selected = elements[i]; break; }
                    }
                if (selected == null) return;
                layers.SelectedItem = selected;
            }
            drag = selected;
            initial = selected.Copy();
            origin = e.Location;
            canvas.Capture = true;
        }

        private void DragGesture(Point point)
        {
            if (drag == null) return;
            var plot = canvas.Plot;
            if (plot.Width <= 0 || plot.Height <= 0) return;
            float dx = point.X-origin.X, dy = point.Y-origin.Y;
            if (gesture == "Move")
            {
                drag.X = initial.X + dx * 100 / plot.Width;
                drag.Y = initial.Y + dy * 100 / plot.Height;
            }
            else if (gesture == "Tilt") drag.Tilt = Math.Max(-82, Math.Min(82, initial.Tilt + dy * 150 / plot.Height));
            else if (gesture == "Distort")
            {
                var box = ReelPlan.LayerBounds(initial,plot.Width,plot.Height);
                double angle = initial.Rotation * Math.PI / 180;
                float px = (float)(dx*Math.Cos(angle)+dy*Math.Sin(angle))/box.Width;
                float py = (float)(-dx*Math.Sin(angle)+dy*Math.Cos(angle))/box.Height;
                if (drag.Corners == null || drag.Corners.Length != 8) drag.Corners = new float[8];
                drag.Corners[cornerIndex*2] = Math.Max(-5,Math.Min(5, (initial.Corners == null ? 0 : initial.Corners[cornerIndex*2])+px));
                drag.Corners[cornerIndex*2+1] = Math.Max(-5,Math.Min(5, (initial.Corners == null ? 0 : initial.Corners[cornerIndex*2+1])+py));
            }
            else
            {
                float cx = plot.Left + initial.X*plot.Width/100, cy = plot.Top + initial.Y*plot.Height/100;
                double before = Math.Atan2(origin.Y-cy, origin.X-cx), after = Math.Atan2(point.Y-cy, point.X-cx);
                if (gesture == "Rotate") drag.Rotation = (initial.Rotation + (float)((after-before)*180/Math.PI)) % 360;
                else
                {
                    double priorRadius = Math.Max(1, Math.Sqrt(Math.Pow(origin.X-cx,2)+Math.Pow(origin.Y-cy,2)));
                    double radius = Math.Sqrt(Math.Pow(point.X-cx,2)+Math.Pow(point.Y-cy,2));
                    drag.Width = Math.Max(.1f, (float)(initial.Width * radius / priorRadius));
                    drag.Height = Math.Max(.1f, (float)(initial.Height * radius / priorRadius));
                    if (drag.HasLockedGridShape) FitGridSize(drag, true);
                }
            }
            foreach (var sync in syncFields) sync();
            canvas.Invalidate();
        }
    }

    public sealed class ReelProfile
    {
        public string Name { get; set; }
        public string Template { get; set; }
        public bool IsTemplate { get; set; }
        public string Format { get; set; }
        public string BackgroundMode { get; set; }
        public string BackgroundImage { get; set; }
        public string BackgroundVideo { get; set; }
        public string Overlay { get; set; }
        public string Duration { get; set; }
        public string SpeedMode { get; set; }
        public int Fps { get; set; }
        public int Height { get; set; }
        public int Seconds { get; set; }
        public int Revolutions { get; set; }
        public int PaddingPixels { get; set; }
        public int SpeedSlider { get; set; }
        public decimal FirstGifLoops { get; set; }
        public decimal RevolutionSeconds { get; set; }
        public int FrameScale { get; set; }
        public bool ShowFrame { get; set; }
        public bool Glow { get; set; }
        public bool CloneLastFrame { get; set; }
        public int CloneFrames { get; set; }
        public int BackgroundColor { get; set; }
        public int FrameColor { get; set; }
        public int GlowColor { get; set; }
        public int GlowIntensity { get; set; }
        public int GlowReach { get; set; }
        public string GlowStyle { get; set; }
        public ReelFilterSpec[] Filters { get; set; }
        public ReelProduction Production { get; set; }
        public string VideoFilter { get; set; }
        public int VideoFilterStrength { get; set; }
        public bool CrtTransparentBorder { get; set; }

        public ReelProfile() { VideoFilterStrength = 100; }

        public float[] Dividers { get; set; }
        public override string ToString() { return Name; }
    }

    internal static class ReelProfiles
    {
        public static bool SameTemplate(string left, string right)
        {
            if (left == "Filtered media") left = "Custom Video Input";
            if (right == "Filtered media") right = "Custom Video Input";
            return String.Equals(left, right, StringComparison.OrdinalIgnoreCase);
        }

        private const string Section = "demo_reel_profiles:";
        private const string Format = @"^  (profile_[a-f0-9]{32}):\s*(\{.*\})\s*$";

        private static Dictionary<string, ReelProfile> Parse(IEnumerable<string> lines)
        {
            var result = new Dictionary<string, ReelProfile>();
            bool inside = false;
            var serializer = new System.Web.Script.Serialization.JavaScriptSerializer();
            foreach (string line in lines)
            {
                if (line.Length > 0 && !Char.IsWhiteSpace(line[0]) && line[0] != '#')
                    inside = line.Split('#')[0].TrimEnd() == Section;
                if (!inside) continue;
                var match = System.Text.RegularExpressions.Regex.Match(line, Format);
                if (match.Success) result.Add(match.Groups[1].Value, serializer.Deserialize<ReelProfile>(match.Groups[2].Value));
            }
            return result;
        }

        public static ReelProfile[] Read(string path, string template)
        {
            if (!File.Exists(path)) return new ReelProfile[0];
            return Parse(File.ReadAllLines(path)).Values.Where(p => p != null && !p.IsTemplate &&
                (template == null || SameTemplate(p.Template, template)))
                .OrderBy(p => p.Name, StringComparer.CurrentCultureIgnoreCase).ToArray();
        }

        public static ReelProfile[] ReadTemplates(string path)
        {
            if (!File.Exists(path)) return new ReelProfile[0];
            return Parse(File.ReadAllLines(path)).Values.Where(p => p != null && p.IsTemplate &&
                ReelPlan.IsCustomTemplate(p.Template) && p.Production != null)
                .OrderBy(p => p.Name, StringComparer.CurrentCultureIgnoreCase).ToArray();
        }

        public static void Save(string path, ReelProfile profile)
        {
            string lockName;
            using (var sha = System.Security.Cryptography.SHA256.Create())
                lockName = "Local\\AnimationTools-ReelProfiles-" + BitConverter.ToString(sha.ComputeHash(
                    Encoding.UTF8.GetBytes(path.ToUpperInvariant()))).Replace("-", "");
            using (var mutex = new Mutex(false, lockName))
            {
                bool acquired = false;
                string stage = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
                try
                {
                    try { acquired = mutex.WaitOne(2000); }
                    catch (AbandonedMutexException) { acquired = true; }
                    if (!acquired) throw new IOException("Another window is saving profiles. Try again.");
                    var lines = File.Exists(path) ? File.ReadAllLines(path).ToList() : new List<string>();
                    var known = Parse(lines);
                    string name = known.Where(pair => pair.Value != null && pair.Value.IsTemplate == profile.IsTemplate &&
                        SameTemplate(pair.Value.Template, profile.Template)
                        && String.Equals(pair.Value.Name, profile.Name, StringComparison.OrdinalIgnoreCase)).Select(pair => pair.Key).FirstOrDefault();
                    if (name == null) name = "profile_" + Guid.NewGuid().ToString("N");
                    var serializer = new System.Web.Script.Serialization.JavaScriptSerializer();
                    string entry = "  " + name + ": " + serializer.Serialize(profile);
                    int at = lines.FindIndex(line => line.Split('#')[0].TrimEnd() == Section);
                    if (at < 0)
                    {
                        if (lines.Count > 0 && lines[lines.Count - 1].Length > 0) lines.Add("");
                        at = lines.Count;
                        lines.Add(Section);
                    }
                    int insert = at + 1;
                    while (insert < lines.Count)
                    {
                        string line = lines[insert];
                        if (line.Trim().Length != 0 && !Char.IsWhiteSpace(line[0]) && line[0] != '#') break;
                        if (line.StartsWith("  " + name + ":", StringComparison.Ordinal)) break;
                        insert++;
                    }
                    if (insert < lines.Count && lines[insert].StartsWith("  " + name + ":", StringComparison.Ordinal))
                        lines[insert] = entry;
                    else lines.Insert(at + 1, entry);
                    File.WriteAllLines(stage, lines.ToArray(), new UTF8Encoding(false));
                    if (File.Exists(path)) File.Replace(stage, path, null);
                    else File.Move(stage, path);
                }
                finally
                {
                    try { File.Delete(stage); }
                    finally { if (acquired) mutex.ReleaseMutex(); }
                }
            }
        }
    }


    internal sealed class ReelFilterDialog : Form
    {
        private readonly List<ReelFilterSpec> chain;
        private readonly Action<ReelFilterSpec[]> changed;
        private readonly bool webm;
        private readonly ListBox list;
        private readonly ComboBox choices;
        private readonly Panel editor;
        private readonly Button up, down, remove;
        private bool updatingList;

        public ReelFilterDialog(ReelFilterSpec[] filters, bool webm, Action<ReelFilterSpec[]> changed)
        {
            chain = ReelFilterSpec.CopyList(filters).ToList();
            this.webm = webm;
            this.changed = changed;
            Text = "Video filters";
            StartPosition = FormStartPosition.CenterParent;
            ShowIcon = false;
            ClientSize = new Size(765, 440);
            MinimumSize = new Size(655, 375);
            Padding = new Padding(12);

            var columns = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 3 };
            columns.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 245));
            columns.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            columns.RowStyles.Add(new RowStyle(SizeType.Absolute, 36));
            columns.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            columns.RowStyles.Add(new RowStyle(SizeType.Absolute, 39));
            Controls.Add(columns);
            var hint = new Label { Text = "Filters apply from top to bottom. Changes appear in the reel preview.",
                Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft };
            columns.Controls.Add(hint, 0, 0);
            columns.SetColumnSpan(hint, 2);

            var order = new TableLayoutPanel { ColumnCount = 1, RowCount = 3, Dock = DockStyle.Fill };
            order.RowStyles.Add(new RowStyle(SizeType.Absolute, 35));
            order.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            order.RowStyles.Add(new RowStyle(SizeType.Absolute, 38));
            columns.Controls.Add(order, 0, 1);
            choices = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Dock = DockStyle.Fill };
            choices.Items.Add("Add a filter...");
            choices.Items.Add("Brightness and contrast");
            choices.Items.AddRange(ReelVideoFilter.Choices.Skip(1).Where(style => style != "Brightness and contrast")
                .OrderBy(style => style, StringComparer.OrdinalIgnoreCase).ToArray());
            choices.SelectedIndex = 0;
            order.Controls.Add(choices, 0, 0);

            list = new ListBox { Dock = DockStyle.Fill, IntegralHeight = false, AccessibleName = "Filter order" };
            order.Controls.Add(list, 0, 1);
            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            up = new Button { Text = "Move up", AutoSize = true, Margin = new Padding(1, 3, 1, 3) };
            down = new Button { Text = "Move down", AutoSize = true, Margin = new Padding(1, 3, 1, 3) };
            remove = new Button { Text = "Remove", AutoSize = true, Margin = new Padding(1, 3, 1, 3) };
            actions.Controls.AddRange(new Control[] { up, down, remove });
            order.Controls.Add(actions, 0, 2);

            var group = new GroupBox { Text = "Filter settings", Dock = DockStyle.Fill, Padding = new Padding(8) };
            editor = new Panel { Dock = DockStyle.Fill, AutoScroll = true };
            group.Controls.Add(editor);
            columns.Controls.Add(group, 1, 1);
            var footer = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft, WrapContents = false };
            var apply = new Button { Text = "Apply", DialogResult = DialogResult.OK };
            var back = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
            footer.Controls.AddRange(new Control[] { apply, back });
            columns.Controls.Add(footer, 0, 2);
            columns.SetColumnSpan(footer, 2);
            AcceptButton = apply;
            CancelButton = back;

            list.SelectedIndexChanged += (sender, e) => { if (!updatingList) ShowSelection(); };
            choices.SelectionChangeCommitted += (sender, e) =>
            {
                if (choices.SelectedIndex <= 0) return;
                chain.Add(new ReelFilterSpec { Style = choices.Text });
                choices.SelectedIndex = 0;
                Reload(chain.Count - 1);
                Notify();
            };
            remove.Click += (sender, e) =>
            {
                int selected = list.SelectedIndex;
                if (selected < 0) return;
                chain.RemoveAt(selected);
                Reload(Math.Min(selected, chain.Count - 1));
                Notify();
            };
            up.Click += (sender, e) => MoveFilter(-1);
            down.Click += (sender, e) => MoveFilter(1);
            Reload(chain.Count > 0 ? 0 : -1);
        }

        public ReelFilterSpec[] Result { get { return ReelFilterSpec.CopyList(chain); } }

        private void Notify() { changed(Result); }

        private void MoveFilter(int step)
        {
            int from = list.SelectedIndex, to = from + step;
            if (from < 0 || to < 0 || to >= chain.Count) return;
            var filter = chain[from];
            chain.RemoveAt(from);
            chain.Insert(to, filter);
            Reload(to);
            Notify();
        }

        private void Reload(int selection)
        {
            updatingList = true;
            try
            {
                list.BeginUpdate();
                try
                {
                    list.Items.Clear();
                    list.Items.AddRange(chain.ToArray());
                    list.SelectedIndex = selection;
                }
                finally { list.EndUpdate(); }
            }
            finally { updatingList = false; }
            ShowSelection();
        }

        private void ShowSelection()
        {
            int index = list.SelectedIndex;
            up.Enabled = index > 0;
            down.Enabled = index >= 0 && index < chain.Count - 1;
            remove.Enabled = index >= 0;
            foreach (Control old in editor.Controls.Cast<Control>().ToArray()) old.Dispose();
            if (index < 0) return;

            var current = chain[index];
            var rows = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 140));
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            editor.Controls.Add(rows);
            string description = ReelVideoFilter.Describe(current.Style);
            if (description.Length > 0)
            {
                int row = rows.RowCount++;
                rows.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
                var label = new Label { Text = description, Dock = DockStyle.Fill };
                rows.Controls.Add(label, 0, row);
                rows.SetColumnSpan(label, 2);
            }
            AddSlider(rows, "Strength (%)", current.Strength, 0, Int32.MaxValue, 0, 200,
                value => { current.Strength = value; Notify(); });
            const string intensity = "Imperfection intensity (%)";
            ComboBox glassSelection = null, glassHue = null;
            Control hueSpread = null;
            foreach (var setting in ReelVideoFilter.ControlsFor(current.Style))
            {
                if (setting.Name == intensity)
                {
                    var imperfections = AddCheck(rows, "Show CRT imperfections", current.ShowImperfections);
                    var level = AddSlider(rows, setting.Name, current.Value(setting), setting.InputMin, setting.InputMax,
                        setting.Minimum, setting.Maximum, value => { current.Parameters[setting.Name] = value; Notify(); });
                    level.Enabled = current.ShowImperfections;
                    imperfections.CheckedChanged += (sender, e) =>
                    {
                        current.ShowImperfections = level.Enabled = imperfections.Checked;
                        Notify();
                    };
                }
                else if (setting.Labels != null)
                {
                    var choice = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Dock = DockStyle.Fill, AccessibleName = setting.Name };
                    if (setting.Name == "Glass selection") glassSelection = choice;
                    if (setting.Name == "Hue") glassHue = choice;
                    choice.Items.AddRange(setting.Labels);
                    choice.SelectedIndex = current.Value(setting);
                    choice.SelectedIndexChanged += (sender, e) => { current.Parameters[setting.Name] = choice.SelectedIndex; Notify(); };
                    int row = rows.RowCount++;
                    rows.RowStyles.Add(new RowStyle(SizeType.Absolute, 30));
                    rows.Controls.Add(new Label { Text = setting.Name, TextAlign = ContentAlignment.MiddleLeft, Dock = DockStyle.Fill }, 0, row);
                    rows.Controls.Add(choice, 1, row);
                }
                else
                {
                    var field = AddSlider(rows, setting.Name, current.Value(setting), setting.InputMin, setting.InputMax, setting.Minimum,
                        setting.Maximum, value => { current.Parameters[setting.Name] = value; Notify(); });
                    if (setting.Name == "Hue spread (%)") hueSpread = field;
                }
            }
            if (glassSelection != null && glassHue != null && hueSpread != null)
            {
                Action showHue = () => glassHue.Enabled = hueSpread.Enabled = glassSelection.SelectedIndex == 0;
                glassSelection.SelectedIndexChanged += (sender, e) => showHue();
                showHue();
            }
            if (current.Style == "CRT")
            {
                var fill = AddCheck(rows, "Fill frame (remove CRT border)", current.FillFrame);
                var border = AddCheck(rows, "Transparent CRT border (WebM)", current.TransparentBorder);
                border.Enabled = webm && !current.FillFrame;
                fill.CheckedChanged += (sender, e) =>
                {
                    current.FillFrame = fill.Checked;
                    border.Enabled = webm && !fill.Checked;
                    Notify();
                };
                border.CheckedChanged += (sender, e) => { current.TransparentBorder = border.Checked; Notify(); };
            }
        }

        private static CheckBox AddCheck(TableLayoutPanel rows, string label, bool value)
        {
            var field = new CheckBox { Text = label, AutoSize = true, Checked = value };
            int row = rows.RowCount++;
            rows.RowStyles.Add(new RowStyle(SizeType.Absolute, 28));
            rows.Controls.Add(field, 0, row);
            rows.SetColumnSpan(field, 2);
            return field;
        }

        private static Control AddSlider(TableLayoutPanel rows, string label, int value, int minimum, int maximum,
            int sliderMinimum, int sliderMaximum, Action<int> changed)
        {
            int row = rows.RowCount++;
            rows.RowStyles.Add(new RowStyle(SizeType.Absolute, 37));
            rows.Controls.Add(new Label { Text = label, Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft }, 0, row);
            var slider = new TrackBar { Dock = DockStyle.Fill, AutoSize = false, Minimum = sliderMinimum, Maximum = sliderMaximum,
                Value = Math.Max(sliderMinimum, Math.Min(value, sliderMaximum)), TickFrequency = Math.Max(1, (sliderMaximum - sliderMinimum) / 4) };
            var number = new NumericUpDown { AccessibleName = label, Minimum = minimum, Maximum = maximum, Value = value,
                Width = maximum > 999 ? 97 : 63, Dock = DockStyle.Right, ThousandsSeparator = true };
            var field = new Panel { Dock = DockStyle.Fill };
            field.Controls.Add(slider);
            field.Controls.Add(number);
            rows.Controls.Add(field, 1, row);
            bool syncing = false;
            slider.ValueChanged += (sender, e) => { if (!syncing) number.Value = slider.Value; };
            number.ValueChanged += (sender, e) =>
            {
                syncing = true;
                try { slider.Value = Math.Max(sliderMinimum, Math.Min(sliderMaximum, (int)number.Value)); }
                finally { syncing = false; }
                changed((int)number.Value);
            };
            return field;
        }
    }



    internal sealed class ReelProductionDialog : Form
    {
        private readonly string ffmpeg;
        public readonly ReelProduction Options;
        public event Action<ReelProduction> Changed;
        private readonly ListBox media;
        private readonly NumericUpDown width, height;
        private readonly CheckBox sourceSize, lockAspect;
        private double sourceAspect = 16.0 / 9;
        private bool updatingSize;

        public ReelProductionDialog(ReelProduction options, string executable)
        {
            Options = options.Copy();
            Options.Media = Options.Media == null ? new string[0] : (string[])Options.Media.Clone();
            ffmpeg = executable;
            Text = "Production settings - " + Options.Template;
            ShowIcon = false;
            ClientSize = new Size(800, 515);
            MinimumSize = new Size(550, 455);
            StartPosition = FormStartPosition.CenterParent;
            Padding = new Padding(12);
            var tabs = new TabControl { Dock = DockStyle.Fill };
            var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 36 };
            var okay = new Button { Text = "Apply", DialogResult = DialogResult.OK };
            var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
            footer.Controls.AddRange(new Control[] { okay, cancel });
            Controls.Add(tabs); Controls.Add(footer);
            AcceptButton = okay; CancelButton = cancel;

            var video = Page(tabs, "Encoding");
            Choice(video, "Codec", Options.Codec, value => Options.Codec = value, "Default", "AV1");
            var compression = Choice(video, "Compression", Options.Compression, value => Options.Compression = value,
                "Lossless", "Constant quality", "Target bitrate");
            var crf = Number(video, "CRF (lower is better)", Options.Crf, 1, 51, value => Options.Crf = value);
            var bitrate = Number(video, "Target bitrate (kb/s)", Options.Bitrate, 1, 2147483, value => Options.Bitrate = value);
            Action visibility = () =>
            {
                ShowOption(crf, compression.Text == "Constant quality");
                ShowOption(bitrate, compression.Text == "Target bitrate");
            };
            compression.SelectedIndexChanged += (sender, e) => visibility(); visibility();
            Choice(video, "Encoder", Options.HardwareEncoder, value => Options.HardwareEncoder = value,
                "Auto GPU", "Software", "NVIDIA NVENC", "Intel Quick Sync", "AMD AMF");
            Check(video, "Rendering", "Use OpenCL when available", Options.GpuRendering, value => Options.GpuRendering = value);
            Note(video, "GPU encoding is used only when the selected codec and driver pass a test encode. Lossless and transparent output use the software path. Social presets use H.264 MP4.");

            var audio = Page(tabs, "Audio");
            var audioPath = new Label { Text = String.IsNullOrEmpty(Options.AudioPath) ? "No external audio" : Path.GetFileName(Options.AudioPath),
                Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true };
            var pickAudio = new Button { Text = "Choose audio...", AutoSize = true };
            var removeAudio = new Button { Text = "Clear", AutoSize = true };
            pickAudio.Click += (sender, e) =>
            {
                using (var picker = new OpenFileDialog { Filter = "Audio|*.wav;*.mp3;*.m4a;*.aac;*.flac;*.ogg;*.opus;*.wma;*.aiff;*.aif;*.alac;*.ac3;*.mka;*.mp4|All files|*.*" })
                    if (picker.ShowDialog(this) == DialogResult.OK) { Options.AudioPath = picker.FileName; audioPath.Text = Path.GetFileName(picker.FileName); }
            };
            removeAudio.Click += (sender, e) => { Options.AudioPath = null; audioPath.Text = "No external audio"; };
            Row(audio, "Audio track", Buttons(pickAudio, removeAudio));
            Row(audio, "", audioPath);
            Choice(audio, "Timing", Options.AudioTiming, value => Options.AudioTiming = value, "Match video - repeat audio",
                "Match video - pad silence", "Use full audio", "Perfect audio and video loop");
            Note(audio, "The video duration is the default. Use full audio sets the duration to the selected track. The joint loop aligns both periods.");
            AddTransitions(Page(tabs, "Transitions"));

            if (Options.Template == "Custom Video Input")
            {
                var files = Page(tabs, "Source clips");
                media = new ListBox { Dock = DockStyle.Fill, HorizontalScrollbar = true, IntegralHeight = false };
                Row(files, "Playback order", media, 135);
                var add = new Button { Text = "Add files...", AutoSize = true };
                var remove = new Button { Text = "Remove", AutoSize = true };
                var up = new Button { Text = "Up" };
                var down = new Button { Text = "Down" };
                add.Click += (sender, e) =>
                {
                    using (var picker = new OpenFileDialog { Multiselect = true,
                        Filter = "Video and images|*.mp4;*.mov;*.webm;*.mkv;*.avi;*.mpeg;*.mpg;*.gif;*.png;*.jpg;*.jpeg|All files|*.*" })
                        if (picker.ShowDialog(this) == DialogResult.OK)
                        {
                            Options.Media = Options.Media.Concat(picker.FileNames).ToArray();
                            FillMedia(Options.Media.Length - 1); RefreshAspect();
                        }
                };
                remove.Click += (sender, e) =>
                {
                    int index = media.SelectedIndex;
                    if (index < 0) return;
                    Options.Media = Options.Media.Where((value, i) => i != index).ToArray();
                    FillMedia(Math.Min(index, Options.Media.Length - 1)); RefreshAspect();
                };
                up.Click += (sender, e) => MoveMedia(-1);
                down.Click += (sender, e) => MoveMedia(1);
                Row(files, "", Buttons(add, remove, up, down));
                sourceSize = Check(files, "Size", "Use first source resolution", Options.SourceSize,
                    value => { Options.SourceSize = value; UpdateDimensions(); });
                lockAspect = Check(files, "", "Lock source aspect ratio", Options.LockAspect,
                    value => { Options.LockAspect = value; UpdateDimensions(); });
                width = Number(files, "Width (px)", Options.CustomWidth, 2, 8192, value =>
                {
                    Options.CustomWidth = value;
                    if (!updatingSize && Options.LockAspect) SetOther(height, value / sourceAspect);
                });
                height = Number(files, "Height (px)", Options.CustomHeight, 2, 8192, value =>
                {
                    Options.CustomHeight = value;
                    if (!updatingSize && Options.LockAspect) SetOther(width, value * sourceAspect);
                });
                Choice(files, "Fit mode", Options.Resize, value => Options.Resize = value, "Fill (crop)", "Stretch");
                FillMedia(Options.Media.Length == 0 ? -1 : 0); RefreshAspect(); UpdateDimensions();
            }
            else if (Options.Template != "Grid")
            {
                if (Options.Template == "Diagonal wall")
                {
                    var wall = Page(tabs, "Wall and vignette");
                    Slider(wall, "Strip opacity (%)", Options.WallOpacity, 0, 100, 0, 100, value => Options.WallOpacity = value);
                    Slider(wall, "Row stagger (% of a tile)", Options.RowStagger, 0, 100, -10000, 10000, value => Options.RowStagger = value);
                    Choice(wall, "Vignette corner", Options.VignetteCorner, value => Options.VignetteCorner = value,
                        "Nearest corner to Main", "Top left", "Top right", "Bottom left", "Bottom right");
                    Slider(wall, "Vignette intensity (%)", Options.Vignette, 0, 100, 0, 100, value => Options.Vignette = value);
                    Slider(wall, "Vignette reach (%)", Options.VignetteReach, 1, 150, 1, 10000, value => Options.VignetteReach = value);
                    AddColorOption(wall, "Vignette color", Options.VignetteColor, value => Options.VignetteColor = value);
                    Note(wall, "Move the frame in Edit layout to shift the whole wall.");
                }
                var backdrop = Page(tabs, "Image backdrop");
                Check(backdrop, "", "Show image backdrop", Options.Backdrop, value => Options.Backdrop = value);
                AddBackdropSource(backdrop);
                Check(backdrop, "", "Follow the selected source's transition", Options.BackdropTransition, value => Options.BackdropTransition = value);
                Check(backdrop, "", "Random position at each switch", Options.RandomBackdropPosition, value => Options.RandomBackdropPosition = value);
                Check(backdrop, "", "Random size at each switch", Options.RandomBackdropSize, value => Options.RandomBackdropSize = value);
                Slider(backdrop, "Variation (%)", Options.BackdropVariation, 0, 200, 0, 10000, value => Options.BackdropVariation = value);
                Slider(backdrop, "Horizontal position (%)", Options.BackdropX, 0, 100, -10000, 10000, value => Options.BackdropX = value);
                Slider(backdrop, "Vertical position (%)", Options.BackdropY, 0, 100, -10000, 10000, value => Options.BackdropY = value);
                Slider(backdrop, "Size (%)", Options.BackdropScale, 1, 200, 1, 10000, value => Options.BackdropScale = value);
                Slider(backdrop, "Opacity (%)", Options.BackdropOpacity, 0, 100, 0, 100, value => Options.BackdropOpacity = value);
            }

            var social = Page(tabs, "Social video");
            Func<ReelSocialPreset, string> platformOf = p => p.Name.Substring(0, p.Name.IndexOf(' '));
            var labels = ReelSocialPreset.All.Select(platformOf).Distinct().ToArray();
            var initial = ReelSocialPreset.All.FirstOrDefault(p => p.Name == Options.Platform) ?? ReelSocialPreset.All[0];
            var platform = Choice(social, "Platform", platformOf(initial), value => { }, labels);
            var use = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            Row(social, "Use", use);
            var portrait = Check(social, "Mode", "Use vertical social preset", Options.Social, value => Options.Social = value);
            var premium = Check(social, "Account", "Premium upload limits", Options.Premium, value => Options.Premium = value);
            var info = new Label { Dock = DockStyle.Fill };
            Row(social, "", info, 112);
            var link = new LinkLabel { Text = "Official upload guidelines", Dock = DockStyle.Fill };
            Row(social, "", link);
            ReelSocialPreset[] placements = null;
            bool switching = false;
            Action update = () =>
            {
                if (switching || use.SelectedIndex < 0) return;
                var spec = placements[use.SelectedIndex];
                Options.Platform = spec.Name;
                premium.Enabled = spec.PremiumSeconds > 0;
                info.Text = spec.Width + " x " + spec.Height + " | " + spec.Fps + " FPS" + Environment.NewLine +
                    spec.Description + Environment.NewLine +
                    (premium.Enabled ? "Current length limit: " + spec.Seconds(premium.Checked) + " seconds." :
                    "No separate premium limit is published for this preset.");
                link.Tag = spec.Guide;
            };
            Action reload = () =>
            {
                switching = true;
                try
                {
                    placements = ReelSocialPreset.All.Where(p => platformOf(p) == platform.Text).ToArray();
                    use.Items.Clear();
                    use.Items.AddRange(placements.Select(p => p.Name.Substring(p.Name.IndexOf(' ') + 1)).ToArray());
                    use.SelectedIndex = Math.Max(0, Array.FindIndex(placements, p => p.Name == Options.Platform));
                }
                finally { switching = false; }
                update();
            };
            platform.SelectedIndexChanged += (sender, e) => reload();
            use.SelectedIndexChanged += (sender, e) => update();
            premium.CheckedChanged += (sender, e) => update();
            portrait.CheckedChanged += (sender, e) => update();
            link.LinkClicked += (sender, e) => Process.Start((string)link.Tag);
            reload();
            TrackChanges(tabs);
        }

        private void AddBackdropSource(TableLayoutPanel page)
        {
            if (Options.Template == "Double filmstrip")
            {
                Choice(page, "Follow", Options.BackdropSource == "upper-main" ? "Upper Main" : "Lower Main",
                    value => Options.BackdropSource = value == "Upper Main" ? "upper-main" : "lower-main",
                    "Lower Main", "Upper Main");
                return;
            }
            if (!ReelPlan.IsCustomTemplate(Options.Template)) return;

            var layers = Options.ImageLayers().ToArray();
            var labels = new List<string> { "Automatic (frontmost Main or carousel)" };
            var ids = new List<string> { "" };
            foreach (var layer in layers)
            {
                labels.Add((Options.Scene.Length - Array.IndexOf(Options.Scene, layer)) + ". " + layer);
                ids.Add(layer.Id);
            }
            string target = Options.BackdropSource ?? "";
            int selected = ids.IndexOf(target);
            if (selected < 0)
            {
                selected = ids.Count;
                labels.Add("Unavailable layer");
                ids.Add(target);
            }
            var choice = Choice(page, "Follow", labels[selected], value => Options.BackdropSource = ids[labels.IndexOf(value)], labels.ToArray());
            choice.Enabled = layers.Length > 0;
            Note(page, layers.Length == 0 ? "Add an image layer in Edit layout to use a backdrop." :
                "Automatic uses the frontmost Main or carousel, then the frontmost image layer. A chosen layer stays selected when you reorder the layout.");
        }

        private void AddTransitions(TableLayoutPanel page)
        {
            var names = new List<string> { "Project default" };
            if (Options.Template == "Custom Video Input") Note(page, "Applies between source clips.");
            else if (Options.Template == "Grid") Note(page, "Applies at the grid loop seam.");
            var read = new List<Func<ReelTransition>> { Options.DefaultTransition };
            var write = new List<Action<ReelTransition>> { Options.SetDefaultTransition };
            if (Options.Template == "Double filmstrip")
            {
                names.Add("Upper Main"); read.Add(() => Options.UpperMainTransition); write.Add(value => Options.UpperMainTransition = value);
                names.Add("Lower Main"); read.Add(() => Options.LowerMainTransition); write.Add(value => Options.LowerMainTransition = value);
            }
            var layers = Options.Scene ?? new ReelElement[0];
            for (int i = layers.Length-1; i >= 0; i--)
            {
                var layer = layers[i];
                if (layer.Kind != "Main" && layer.Kind != "Image carousel") continue;
                names.Add(layer.Kind + " (layer " + (layers.Length-i) + ")");
                read.Add(() => layer.MainTransition);
                write.Add(value => layer.MainTransition = value);
            }

            var target = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            target.Items.AddRange(names.ToArray());
            if (names.Count > 1) Row(page, "Apply to", target);
            var editor = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
            editor.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 164));
            editor.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            int editorRow = page.RowCount++;
            page.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            page.Controls.Add(editor, 0, editorRow);
            page.SetColumnSpan(editor, 2);

            Action rebuild = null;
            rebuild = () =>
            {
                foreach (Control old in editor.Controls.Cast<Control>().ToArray()) old.Dispose();
                editor.RowStyles.Clear();
                editor.RowCount = 0;
                int index = Math.Max(0, target.SelectedIndex);
                var value = (read[index]() ?? Options.DefaultTransition()).Copy();
                Action update = () => { write[index](value.Copy()); Notify(); };
                var effect = Choice(editor, "Transition", value.Effect, option => { value.Effect = option; update(); },
                    "Cut", "Crossfade", "Slide", "Glitch", "Flash", "Pixel burn", "Laser wipe");
                var length = Number(editor, "Length (ms)", value.Length, 0, Int32.MaxValue, amount => { value.Length = amount; update(); });
                var glitch = Choice(editor, "Glitch style", value.Glitch, option => { value.Glitch = option; update(); },
                    "Block scramble", "Horizontal tearing", "RGB split", "Classic");
                var direction = new FlowLayoutPanel { WrapContents = false, Margin = new Padding(0) };
                var custom = new NumericUpDown { Minimum = -360, Maximum = 360, DecimalPlaces = 1, Increment = 1,
                    Width = 75, AccessibleName = "Custom laser direction in degrees", Value = (decimal)(value.Angle % 360) };
                var presets = new List<RadioButton>();
                foreach (int angle in Enumerable.Range(0, 8).Select(i => i * 45))
                {
                    int degrees = angle;
                    var preset = new RadioButton { Appearance = Appearance.Button, Text = degrees + "°", TextAlign = ContentAlignment.MiddleCenter,
                        Width = 42, Height = 25, Margin = new Padding(1), Checked = custom.Value == degrees, Tag = degrees };
                    preset.Click += (sender, e) => custom.Value = degrees;
                    presets.Add(preset);
                    direction.Controls.Add(preset);
                }
                direction.Controls.Add(custom);
                custom.ValueChanged += (sender, e) =>
                {
                    value.Angle = (float)custom.Value;
                    foreach (var preset in presets) preset.Checked = custom.Value == (int)preset.Tag;
                    update();
                };
                Row(editor, "Laser direction", direction);
                var color = AddColorOption(editor, "Laser color", value.Color, argb => { value.Color = argb; update(); });
                if (index > 0)
                {
                    var reset = new Button { Text = "Use project default" };
                    reset.Click += (sender, e) => { write[index](null); Notify(); rebuild(); };
                    Row(editor, "", reset);
                }
                Action visibility = () =>
                {
                    ShowOption(length, effect.Text != "Cut");
                    ShowOption(glitch, effect.Text == "Glitch");
                    ShowOption(direction, effect.Text == "Laser wipe");
                    ShowOption(color, effect.Text == "Laser wipe");
                };
                effect.SelectedIndexChanged += (sender, e) => visibility();
                visibility();
            };
            target.SelectedIndexChanged += (sender, e) => rebuild();
            target.SelectedIndex = 0;
            if (names.Count == 1) target.Dispose();
        }

        private void TrackChanges(Control parent)
        {
            foreach (Control child in parent.Controls)
            {
                var choice = child as ComboBox;
                var number = child as NumericUpDown;
                var toggle = child as CheckBox;
                var button = child as Button;
                if (choice != null) choice.SelectedIndexChanged += (sender, e) => Notify();
                if (number != null) number.ValueChanged += (sender, e) => Notify();
                if (toggle != null) toggle.CheckedChanged += (sender, e) => Notify();
                if (button != null) button.Click += (sender, e) => Notify();
                TrackChanges(child);
            }
        }

        private void Notify()
        {
            if (Changed != null) Changed(Options.Copy());
        }

        private Button AddColorOption(TableLayoutPanel rows, string label, int argb, Action<int> save)
        {
            var color = Color.FromArgb(argb);
            var field = new Button { Text = "Pick color...  " + ColorTranslator.ToHtml(color) };
            field.Click += (sender, e) =>
            {
                using (var picker = new ColorDialog { Color = color, FullOpen = true })
                    if (picker.ShowDialog(this) == DialogResult.OK)
                    {
                        color = picker.Color; save(color.ToArgb());
                        field.Text = "Pick color...  " + ColorTranslator.ToHtml(color);
                    }
            };
            Row(rows, label, field);
            return field;
        }

        private static void ShowOption(Control field, bool visible)
        {
            var rows = (TableLayoutPanel)field.Parent;
            int row = rows.GetRow(field);
            rows.RowStyles[row].Height = visible ? 32 : 0;
            rows.GetControlFromPosition(0, row).Visible = visible;
            field.Visible = visible;
        }

        private void FillMedia(int selection)
        {
            media.Items.Clear();
            media.Items.AddRange(Options.Media.Select(path => (object)Path.GetFileName(path)).ToArray());
            media.SelectedIndex = selection;
        }
        private void MoveMedia(int delta)
        {
            int from = media.SelectedIndex, to = from + delta;
            if (from < 0 || to < 0 || to >= Options.Media.Length) return;
            var item = Options.Media[from]; Options.Media[from] = Options.Media[to]; Options.Media[to] = item;
            FillMedia(to); RefreshAspect();
        }
        private void RefreshAspect()
        {
            if (Options.Media.Length == 0) return;
            try
            {
                var info = ReelMedia.Probe(ffmpeg, Options.Media[0], CancellationToken.None);
                if (info.Width > 0 && info.Height > 0) sourceAspect = (double)info.Width / info.Height;
                if (lockAspect.Checked && !sourceSize.Checked) SetOther(height, (double)width.Value / sourceAspect);
            }
            catch (Exception ex) { MessageBox.Show(this, ex.Message, "Could not read the source size"); }
        }
        private void UpdateDimensions()
        {
            if (width == null || height == null) return;
            width.Enabled = height.Enabled = lockAspect.Enabled = !sourceSize.Checked;
            if (lockAspect.Checked && !sourceSize.Checked) SetOther(height, (double)width.Value / sourceAspect);
        }
        private void SetOther(NumericUpDown field, double value)
        {
            updatingSize = true;
            try { field.Value = Math.Max(field.Minimum, Math.Min(field.Maximum, (decimal)Math.Round(value))); }
            finally { updatingSize = false; }
        }
        private static TableLayoutPanel Page(TabControl tabs, string name)
        {
            var tab = new TabPage(name);
            var viewport = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Padding = new Padding(9) };
            var rows = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 164));
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            viewport.Controls.Add(rows); tab.Controls.Add(viewport); tabs.TabPages.Add(tab);
            return rows;
        }
        private static void Row(TableLayoutPanel rows, string label, Control field, int rowHeight = 32)
        {
            int row = rows.RowCount++;
            rows.RowStyles.Add(new RowStyle(SizeType.Absolute, rowHeight));
            rows.Controls.Add(new Label { Text = label, TextAlign = ContentAlignment.MiddleLeft, Dock = DockStyle.Fill }, 0, row);
            if (!(field is CheckBox)) field.Dock = DockStyle.Fill;
            rows.Controls.Add(field, 1, row);
        }
        private static void Note(TableLayoutPanel rows, string text)
        {
            int row = rows.RowCount++;
            rows.RowStyles.Add(new RowStyle(SizeType.Absolute, 51));
            var note = new Label { Text = text, Dock = DockStyle.Fill };
            rows.Controls.Add(note, 0, row); rows.SetColumnSpan(note, 2);
        }
        private static FlowLayoutPanel Buttons(params Control[] controls)
        {
            var panel = new FlowLayoutPanel { WrapContents = false };
            panel.Controls.AddRange(controls);
            return panel;
        }
        private static ComboBox Choice(TableLayoutPanel rows, string name, string selected, Action<string> write, params string[] choices)
        {
            var field = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            field.Items.AddRange(choices);
            field.SelectedItem = selected;
            if (field.SelectedIndex < 0) field.SelectedIndex = 0;
            field.SelectedIndexChanged += (sender, e) => write(field.Text);
            Row(rows, name, field);
            return field;
        }
        private static CheckBox Check(TableLayoutPanel rows, string name, string label, bool value, Action<bool> write)
        {
            var field = new CheckBox { Text = label, Checked = value, AutoSize = true };
            field.CheckedChanged += (sender, e) => write(field.Checked);
            Row(rows, name, field);
            return field;
        }
        private static NumericUpDown Number(TableLayoutPanel rows, string name, int value, int min, int max, Action<int> write)
        {
            var field = new NumericUpDown { AccessibleName = name, Minimum = min, Maximum = max, Value = Math.Max(min, Math.Min(max, value)) };
            field.ValueChanged += (sender, e) => write((int)field.Value);
            Row(rows, name, field);
            return field;
        }
        private static void Slider(TableLayoutPanel rows, string name, int value, int sliderMin, int sliderMax, int min, int max, Action<int> write)
        {
            var slider = new TrackBar { Dock = DockStyle.Fill, AutoSize = false, Minimum = sliderMin, Maximum = sliderMax,
                Value = Math.Max(sliderMin, Math.Min(sliderMax, value)), TickFrequency = Math.Max(1, (sliderMax - sliderMin) / 4) };
            var number = new NumericUpDown { AccessibleName = name, Dock = DockStyle.Right, Width = 94, Minimum = min, Maximum = max,
                Value = Math.Max(min, Math.Min(max, value)) };
            var field = new Panel();
            field.Controls.Add(slider); field.Controls.Add(number);
            bool syncing = false;
            slider.ValueChanged += (sender, e) => { if (!syncing) number.Value = slider.Value; };
            number.ValueChanged += (sender, e) =>
            {
                syncing = true;
                try { slider.Value = Math.Max(sliderMin, Math.Min(sliderMax, (int)number.Value)); }
                finally { syncing = false; }
                write((int)number.Value);
            };
            Row(rows, name, field, 37);
        }
    }

    public sealed class ReelWindow : Form
    {
        private readonly string ffmpeg, outputDirectory, profilePath;
        private readonly string[] gridArguments;
        private readonly string gridExtension, gridSnapshotError;
        private string gridSnapshot;
        private readonly ReelInput[] inputs;
        private readonly int warnSeconds;
        private readonly ComboBox fps, resolution, format, background, duration, speedMode, glowStyle, glowTarget, loopTarget;
        private string[] glowTargetIds = new string[0];
        private bool updatingGlowTargets;
        private readonly GroupBox layerTimingBox;
        private readonly TableLayoutPanel layerSpeedRows;
        private Button layerSuggestions;
        private string layerTimingKey;
        private bool updatingTiming, findingLoops;
        private readonly NumericUpDown customFps, firstLoops, revolutionSeconds, loops, seconds, stripGap, glowIntensity, glowRadius, cloneFrames;
        private readonly TrackBar speedSlider, frameScale;
        private readonly NumericUpDown framePercent, speedValue;
        private readonly Control speedEntry, speedTrack;
        private readonly CheckBox frame, glow, clone;
        private readonly Button filtersButton;
        private ReelFilterSpec[] filterSelection;
        private readonly Button glowPicker, speedIdeas, recommended;
        private readonly Button backgroundPicker, framePicker, overlayPicker, overlayClear, export, cancel;
        private readonly ToolTip tooltips = new ToolTip();
        private readonly ProgressBar progress;
        private readonly Label opening, timing, status;
        private readonly ReelCanvas viewer;
        private readonly List<ReelCanvas> thumbnails = new List<ReelCanvas>();
        private readonly List<ReelPlan> thumbnailPlans = new List<ReelPlan>();
        private readonly Dictionary<string, Button> templateButtons = new Dictionary<string, Button>();
        private readonly Dictionary<string, ReelProduction> templateSettings = new Dictionary<string, ReelProduction>();
        private readonly Dictionary<string, ReelFilterSpec[]> templateFilters = new Dictionary<string, ReelFilterSpec[]>();
        private readonly Button productionButton;
        private readonly GroupBox stripOptionBox, glowOptionBox;
        private readonly CheckBox socialMode;

        private ReelProduction production = new ReelProduction();
        private string clipKey, clipDirectory;
        private string[][] cachedClips;
        private ReelProbe cachedSource, cachedAudio;
        private string sourceKey, audioKey;
        private readonly System.Windows.Forms.Timer animation = new System.Windows.Forms.Timer { Interval = 25 };
        private readonly System.Windows.Forms.Timer refresh = new System.Windows.Forms.Timer { Interval = 180 };
        private readonly Stopwatch clock = new Stopwatch();
        private readonly Stopwatch thumbnailClock = Stopwatch.StartNew();
        private readonly string mediaRoot = Path.Combine(Path.GetTempPath(), "animation-reel-" + Guid.NewGuid().ToString("N"));
        private Color backColor, frameColor, glowColor;
        private float[] dividers = { 1 / 6f, 2 / 6f, 3 / 6f, 4 / 6f, 5 / 6f };
        private string imagePath, videoPath, overlayPath, decodedKey;
        private string[] decodedFrames;
        private ReelSettings settings;
        private ReelPlan plan;
        private CancellationTokenSource preparation, exportCancellation;
        private int generation;
        private bool exporting, closing, ready, switchingFormat;
        private string activeTemplate = "Filmstrip";
        private long lastFrame = -1;
        private Bitmap stillPreview;
        private string stillPreviewKey;
        private bool livePreview;
        private string profileBaseline;
        private readonly FlowLayoutPanel templateCards;
        private ReelCanvas gridThumbnail;
        private int thumbnailColumns, thumbnailRows, thumbnailTile, thumbnailPad, thumbnailOuter;
        private HashSet<long> thumbnailBlocked, thumbnailOccupied;
        private readonly Dictionary<string, ReelProduction> savedTemplates = new Dictionary<string, ReelProduction>(StringComparer.OrdinalIgnoreCase);

        public ReelWindow(string version, string executable, string directory, ReelInput[] input, int spacing,
            int warningSeconds, int defaultFps, int defaultHeight, string defaultFormat, string defaultSpeedMode,
            decimal defaultSpeed, int defaultSpeedSlider, string defaultDuration, int defaultLoops, int defaultSeconds,
            string defaultBackground, string defaultFrame, bool showFrame, int defaultFrameScale,
            bool defaultGlow, string defaultGlowStyle, string defaultGlowColor, int defaultIntensity, int defaultRadius, bool defaultClone, int defaultClones,
            string defaultVideoFilter, int defaultFilterStrength, bool defaultCrtBorder, string defaultFilterChain, string productionDefaults, string yamlPath,
            string[] selectedGridArguments, string selectedGridExtension, string selectedGridError)
        {
            ffmpeg = executable;
            outputDirectory = directory;
            inputs = input;
            warnSeconds = warningSeconds;
            profilePath = yamlPath;
            gridArguments = selectedGridArguments;
            gridExtension = selectedGridExtension;
            gridSnapshotError = selectedGridError;
            production = new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<ReelProduction>(productionDefaults) ?? new ReelProduction();
            string[] templatesAvailable = { "Filmstrip", "Double filmstrip", "Diagonal wall", "Grid", "Custom Video Input" };
            foreach (var template in ReelProfiles.ReadTemplates(profilePath))
                savedTemplates[template.Template] = template.Production;
            if (production.Template == "Filtered media") production.Template = "Custom Video Input";
            if (production.Template != null && savedTemplates.ContainsKey(production.Template))
            {
                var defaults = savedTemplates[production.Template];
                if (production.Scene == null) production.Scene = defaults.Copy().Scene;
            }
            else if (!templatesAvailable.Contains(production.Template) && production.Template != ReelPlan.SandboxTemplate)
                production.Template = "Filmstrip";
            activeTemplate = production.Template;
            filterSelection = String.IsNullOrWhiteSpace(defaultFilterChain) ?
                ReelFilterSpec.FromLegacy(defaultVideoFilter, defaultFilterStrength, defaultCrtBorder) :
                ReelFilterSpec.CopyList(new System.Web.Script.Serialization.JavaScriptSerializer()
                    .Deserialize<ReelFilterSpec[]>(defaultFilterChain));
            backColor = ColorTranslator.FromHtml("#" + defaultBackground);
            frameColor = ColorTranslator.FromHtml("#" + defaultFrame);
            glowColor = ColorTranslator.FromHtml("#" + defaultGlowColor);
            Text = "Demo Reels - Animation Tools " + version;
            Font = new Font("Segoe UI", 9);
            ShowIcon = false;
            StartPosition = FormStartPosition.CenterParent;
            MinimumSize = new Size(900, 590);
            ClientSize = new Size(1230, 790);
            Padding = new Padding(10);
            var columns = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, RowCount = 1 };
            columns.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 184));
            columns.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 355));
            columns.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            Controls.Add(columns);

            var templates = Box("Templates");
            columns.Controls.Add(templates, 0, 0);
            templateCards = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true };
            templates.Controls.Add(templateCards);

            foreach (string template in templatesAvailable.Concat(savedTemplates.Keys))
            {
                string name = template;
                var card = new Button { Width = 152, Height = 108, Padding = new Padding(3), FlatStyle = FlatStyle.Flat,
                    AccessibleName = name + " template", Cursor = Cursors.Hand, UseVisualStyleBackColor = false };
                card.FlatAppearance.BorderColor = Color.FromArgb(92, 161, 239);
                var title = new Label { Text = ReelPlan.TemplateTitle(name), Dock = DockStyle.Top, Height = 23, ForeColor = Color.White,
                    TextAlign = ContentAlignment.MiddleCenter, Cursor = Cursors.Hand };
                var tile = new ReelCanvas { Dock = DockStyle.Fill, Cursor = Cursors.Hand };
                card.Controls.Add(tile); card.Controls.Add(title); templateCards.Controls.Add(card);
                templateButtons.Add(name, card);
                title.Click += (sender, e) => card.PerformClick();
                tile.Click += (sender, e) => card.PerformClick();
                card.Click += (sender, e) => { SelectTemplate(name); card.Focus(); };
                if (name == "Grid")
                {
                    gridThumbnail = tile;
                    tile.Paint += (sender, e) => PaintGridThumbnail(e.Graphics);
                    continue;
                }
                thumbnails.Add(tile);
                var sampleSettings = new ReelSettings { Fps = 25, Height = 720, Speed = 450, Gap = 15, Loops = 1,
                    Duration = "Full revolutions", BackgroundColor = Color.FromArgb(32, 45, 59),
                    FrameColor = Color.Goldenrod, ShowFrame = true, Dividers = (float[])dividers.Clone(),
                    Production = savedTemplates.ContainsKey(name) ? savedTemplates[name].Copy() : NewTemplateProduction(name) };
                var sample = new ReelPlan(sampleSettings, new ReelInput[0], null, true);
                thumbnailPlans.Add(sample);
                tile.Paint += (sender, e) => tile.Present(e.Graphics, sample, sampleSettings.Height,
                    (long)(thumbnailClock.Elapsed.TotalSeconds * sampleSettings.Fps / 2) % sample.StripFrames, false);
            }
            MarkTemplate();

            var options = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Padding = new Padding(3) };
            columns.Controls.Add(options, 1, 0);
            var optionStack = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink,
                FlowDirection = FlowDirection.TopDown, WrapContents = false };
            options.Controls.Add(optionStack);
            var general = Box("Video settings");
            general.Dock = DockStyle.None;
            general.Size = new Size(323, 265);
            var generalRows = Rows(general);
            optionStack.Controls.Add(general);

            string[] fpsChoices = { "10", "15", "25", "30", "50", "60", "Custom" };
            string fpsChoice = defaultFps.ToString(CultureInfo.InvariantCulture);
            fps = Choice(fpsChoices.Contains(fpsChoice) ? fpsChoice : "Custom", fpsChoices);
            customFps = Number(defaultFps, 1, 1000);
            AddRow(generalRows, "FPS", Inline(fps, customFps));
            resolution = Choice(defaultHeight + "p", "1080p", "720p");
            AddRow(generalRows, "Resolution", resolution);
            format = Choice(defaultFormat, "MP4", "WebM");
            AddRow(generalRows, "Format", format);
            background = Choice("Color", "Color", "Image", "Video / Animation");
            if (format.Text == "WebM") background.Items.Add("Transparent");
            AddRow(generalRows, "Background", background);
            backgroundPicker = Button("Pick color...");
            AddRow(generalRows, "", backgroundPicker);
            duration = Choice(defaultDuration == "Strip passes" ? "Full revolutions" : defaultDuration,
                "Perfect loop", "Full revolutions", "Seconds");
            AddRow(generalRows, "Duration", duration);
            loopTarget = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, AccessibleName = "Loop reference" };
            loopTarget.SelectedIndexChanged += (sender,e) =>
            {
                if (updatingTiming || loopTarget.SelectedIndex < 0) return;
                var layers = TimedLayers();
                int index = loopTarget.SelectedIndex-1;
                string id = index >= 0 && index < layers.Length ? layers[index].Id : null;
                if (duration.Text == "Perfect loop") production.PerfectLoopLayer=id;
                else production.RevolutionLayer=id;
                Schedule();
            };
            AddRow(generalRows, "Loop reference", loopTarget);
            loops = Number(defaultLoops, 1, Int32.MaxValue);
            seconds = Number(defaultSeconds, 1, Int32.MaxValue);
            AddRow(generalRows, "", Inline(loops, seconds));
            clone = new CheckBox { Text = "Clone last frame", Checked = defaultClone, AutoSize = true, Margin = new Padding(3, 5, 0, 0) };
            cloneFrames = Number(defaultClones, 0, Int32.MaxValue);
            AddRow(generalRows, "End hold", Inline(clone, cloneFrames));
            filtersButton = Button("Edit filters...");
            filtersButton.AutoSize = false;
            filtersButton.AutoEllipsis = true;
            filtersButton.Click += (sender, e) => EditFilters();
            AddRow(generalRows, "Video filters", filtersButton);
            UpdateFilterCaption();
            socialMode = new CheckBox { Text = "Vertical social video", Checked = production.Social, AutoSize = true };
            socialMode.CheckedChanged += (sender, e) =>
            {
                if (switchingFormat) return;
                production.Social = socialMode.Checked;
                UpdateProductionCaption();
                UpdateControls();
            };
            AddRow(generalRows, "Video mode", socialMode);
            FitOptionsBox(generalRows);
            layerTimingBox = Box("Layer speeds");
            layerTimingBox.Dock = DockStyle.None;
            layerTimingBox.Width = 323;
            layerSpeedRows = Rows(layerTimingBox);
            optionStack.Controls.Add(layerTimingBox);

            var specific = stripOptionBox = Box("Filmstrip settings");
            specific.Dock = DockStyle.None;
            specific.Size = new Size(323, 380);
            var specificRows = Rows(specific);
            optionStack.Controls.Add(specific);
            speedMode = Choice(defaultSpeedMode, "First GIF loops", "Seconds per revolution", "Slow to fast");
            AddRow(specificRows, "Strip speed", speedMode);
            firstLoops = DecimalNumber(defaultSpeed);
            revolutionSeconds = DecimalNumber(defaultSpeed);
            speedEntry = Inline(firstLoops, revolutionSeconds);
            speedTrack = new Panel { Height = 32 };
            speedSlider = Slider(Math.Max(0, Math.Min(100, defaultSpeedSlider)), 0, 100, 25);
            speedValue = Number(defaultSpeedSlider, -200, 300);
            speedValue.AccessibleName = "Manual strip speed";
            speedTrack.Controls.Add(PercentRow(speedSlider, speedValue, 56));
            speedTrack.Controls[0].Dock = DockStyle.Fill;
            var speedValueRow = new Panel();
            speedTrack.Dock = speedEntry.Dock = DockStyle.Fill;
            speedValueRow.Controls.Add(speedTrack);
            speedValueRow.Controls.Add(speedEntry);
            AddRow(specificRows, "", speedValueRow, 36);
            tooltips.SetToolTip(firstLoops, "Time the first GIF is centered before the next image. With only still images, one loop equals one second.");
            tooltips.SetToolTip(revolutionSeconds, "Seconds for one full strip revolution.");
            tooltips.SetToolTip(speedSlider, "Drag left for slower movement or right for faster movement.");
            tooltips.SetToolTip(speedValue, "Enter a value below 0 for slower movement or above 100 for faster movement.");
            speedIdeas = Button("Suggest nearby speeds...");
            AddRow(specificRows, "", speedIdeas);
            stripGap = Number(spacing, 0, Int32.MaxValue - 32768);
            AddRow(specificRows, "Strip padding", Inline(stripGap, new Label { Text = "px", AutoSize = true, Margin = new Padding(3, 6, 0, 0) }));
            var layout = Button("Edit layout...");
            AddRow(specificRows, "Layout", layout);
            frame = new CheckBox { Text = "Show frame", Checked = showFrame, AutoSize = true };
            AddRow(specificRows, "Selection frames", frame);
            frameScale = Slider(Math.Max(50, Math.Min(200, defaultFrameScale)), 50, 200, 25);
            framePercent = Number(defaultFrameScale, 1, 10000);
            tooltips.SetToolTip(framePercent, "Set all selection frames to 1 to 10,000 percent of their base size.");
            AddRow(specificRows, "Frame size", PercentRow(frameScale, framePercent, 62), 35);
            framePicker = Button("Pick color...");
            AddRow(specificRows, "", framePicker);
            overlayPicker = new Button { Text = "Use PNG / GIF...", Dock = DockStyle.Fill,
                Margin = new Padding(0, 0, 4, 0) };
            overlayClear = new Button { Text = "Clear", Dock = DockStyle.Fill, Margin = new Padding(0) };
            var overlayRow = new TableLayoutPanel { ColumnCount = 2, RowCount = 1, Margin = framePicker.Margin };
            overlayRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            overlayRow.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, TextRenderer.MeasureText(overlayClear.Text, Font).Width + 18));
            overlayRow.Controls.Add(overlayPicker, 0, 0);
            overlayRow.Controls.Add(overlayClear, 1, 0);
            AddRow(specificRows, "Custom overlay", overlayRow);
            opening = new Label { AutoSize = false, Dock = DockStyle.Fill, TextAlign = ContentAlignment.TopLeft,
                Margin = new Padding(4, 2, 4, 2) };
            int openingRow = specificRows.RowCount++;
            specificRows.RowStyles.Add(new RowStyle(SizeType.Absolute, opening.Font.Height * 2 + opening.Margin.Vertical));
            specificRows.Controls.Add(opening, 0, openingRow);
            specificRows.SetColumnSpan(opening, 2);
            FitOptionsBox(specificRows);

            var effects = glowOptionBox = Box("Image shadow / glow");
            effects.Dock = DockStyle.None;
            effects.Size = new Size(323, 153);
            var effectRows = Rows(effects);
            optionStack.Controls.Add(effects);
            glow = new CheckBox { Text = "Enable shadow / glow", Checked = defaultGlow, AutoSize = true };
            glowPicker = Button("Pick color...");
            glowIntensity = Number(defaultIntensity, 0, Int32.MaxValue);
            glowRadius = Number(defaultRadius, 1, Int32.MaxValue);
            glowStyle = Choice(defaultGlowStyle, "Even outline", "Rounded outline", "Soft blur",
                "Even outline + blur", "Rounded outline + blur");
            tooltips.SetToolTip(glowStyle, "Even outline keeps square corners bright. Rounded outline curves the glow around corners. Soft blur fades from the image.");
            AddRow(effectRows, "Effect", glow);
            glowTarget = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
            glowTarget.AccessibleName = "Shadow / glow target";
            AddRow(effectRows, "Apply to", glowTarget);
            AddRow(effectRows, "Style", glowStyle);
            AddRow(effectRows, "Color", glowPicker);
            var intensitySlider = Slider(Math.Min(100, defaultIntensity), 0, 100, 25);
            var reachSlider = Slider(Math.Min(120, defaultRadius), 1, 120, 25);
            AddRow(effectRows, "Intensity (%)", PercentRow(intensitySlider, glowIntensity, 88, "%"), 35);
            AddRow(effectRows, "Reach (px)", PercentRow(reachSlider, glowRadius, 88, "px"), 35);
            BindPercent(intensitySlider, glowIntensity, Schedule);
            BindPercent(reachSlider, glowRadius, Schedule);
            tooltips.SetToolTip(glowRadius, "Reach in pixels at 1080p. It scales with the output to keep the same appearance at 720p.");
            FitOptionsBox(effectRows);

            var profiles = Box("Profiles");
            profiles.Dock = DockStyle.Bottom;
            var profileButtons = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, RowCount = 2,
                Margin = new Padding(0) };
            profileButtons.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
            profileButtons.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 116));
            profileButtons.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
            profileButtons.RowStyles.Add(new RowStyle(SizeType.Absolute, 32));
            profileButtons.RowStyles.Add(new RowStyle(SizeType.Absolute, 32));
            var create = new Button { Text = ReelPlan.SandboxTemplate, AutoSize = true, Anchor = AnchorStyles.None,
                UseVisualStyleBackColor = false, FlatStyle = FlatStyle.Flat, ForeColor = Color.White };
            templateButtons.Add(ReelPlan.SandboxTemplate, create);
            create.Click += (sender, e) => SelectTemplate(ReelPlan.SandboxTemplate);
            var sandboxRow = new TableLayoutPanel { Dock = DockStyle.Bottom, Height = 38,
                ColumnCount = 1, RowCount = 1 };
            sandboxRow.Controls.Add(create, 0, 0);
            MarkTemplate();
            var saveProfile = new Button { Text = "Save profile...", Size = new Size(110, 26), Anchor = AnchorStyles.None };
            var loadProfile = new Button { Text = "Load profile...", Size = saveProfile.Size, Anchor = AnchorStyles.None };
            saveProfile.Click += (sender, e) => SaveProfile();
            loadProfile.Click += (sender, e) => LoadProfile();
            profileButtons.Controls.Add(saveProfile, 1, 0);
            profileButtons.Controls.Add(loadProfile, 1, 1);
            profiles.Controls.Add(profileButtons);
            FitOptionsBox(profileButtons);
            templates.Controls.Add(sandboxRow);
            templates.Controls.Add(profiles);

            var preview = Box("Preview");
            columns.Controls.Add(preview, 2, 0);
            viewer = new ReelCanvas { Dock = DockStyle.Fill, BackColor = SystemColors.Control, ShowVideoEdge = true };
            timing = new Label { Dock = DockStyle.Fill, Padding = new Padding(5), Text = "Preparing preview..." };
            var bottom = new Panel { Dock = DockStyle.Fill, Padding = new Padding(4) };
            var actions = new FlowLayoutPanel { Dock = DockStyle.Right, Width = 180, FlowDirection = FlowDirection.RightToLeft, WrapContents = false };
            export = Button("Export...");
            export.Enabled = false;
            cancel = Button("Cancel export");
            cancel.Visible = false;
            actions.Controls.AddRange(new Control[] { export, cancel });
            status = new Label { Dock = DockStyle.Fill, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft };
            progress = new ProgressBar { Dock = DockStyle.Bottom, Height = 13, Maximum = 1000, Visible = false };
            bottom.Controls.Add(status);
            bottom.Controls.Add(actions);
            bottom.Controls.Add(progress);
            var previewRows = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4 };
            previewRows.RowStyles.Add(new RowStyle(SizeType.Absolute, 44));
            previewRows.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            previewRows.RowStyles.Add(new RowStyle(SizeType.Absolute, 62));
            previewRows.RowStyles.Add(new RowStyle(SizeType.Absolute, 63));
            recommended = Button("Recommended settings...");
            var recommendations = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(2), WrapContents = true };
            productionButton = Button("Production settings...");
            productionButton.Click += (sender, e) => EditProduction();
            var mode = new ReelPreviewSwitch();
            mode.CheckedChanged += (sender, e) => { livePreview = mode.Checked; viewer.Invalidate(); };
            tooltips.SetToolTip(mode, "Preview shows filtered placeholders. Result plays the actual reel.");
            recommendations.Controls.AddRange(new Control[] { productionButton, recommended,
                Inline(new Label { Text = "Preview", AutoSize = true }, mode, new Label { Text = "Result", AutoSize = true }) });
            previewRows.Controls.Add(timing, 0, 0);
            previewRows.Controls.Add(viewer, 0, 1);
            previewRows.Controls.Add(recommendations, 0, 2);
            previewRows.Controls.Add(bottom, 0, 3);
            preview.Controls.Add(previewRows);

            foreach (var choice in new[] { fps, resolution, format, background, duration, speedMode })
                choice.SelectedIndexChanged += (sender, e) => UpdateControls();
            foreach (var number in new[] { customFps, firstLoops, revolutionSeconds, loops, seconds, stripGap, glowIntensity, glowRadius, cloneFrames })
                number.ValueChanged += (sender, e) => Schedule();
            BindPercent(speedSlider, speedValue, Schedule);
            BindPercent(frameScale, framePercent, Schedule);
            glowStyle.SelectedIndexChanged += (sender, e) => Schedule();
            glowTarget.SelectedIndexChanged += (sender, e) =>
            {
                if (updatingGlowTargets || glowTarget.SelectedIndex < 0) return;
                production.GlowTarget = glowTargetIds[glowTarget.SelectedIndex];
                Schedule();
            };
            clone.CheckedChanged += (sender, e) => UpdateControls();
            glow.CheckedChanged += (sender, e) => UpdateControls();
            glowPicker.Click += (sender, e) => { glowColor = PickColor(glowColor); UpdateControls(); };
            recommended.Click += (sender, e) => ShowSuggestions(true);
            speedIdeas.Click += (sender, e) => ShowSuggestions(false);
            frame.CheckedChanged += (sender, e) => UpdateControls();
            backgroundPicker.Click += (sender, e) => ChooseBackground();
            framePicker.Click += (sender, e) => { frameColor = PickColor(frameColor); UpdateControls(); };
            overlayPicker.Click += (sender, e) =>
            {
                string pick = PickFile("Transparent PNG or GIF|*.png;*.gif", overlayPath);
                if (pick != null) { overlayPath = pick; UpdateControls(); }
            };
            overlayClear.Click += (sender, e) => { overlayPath = null; UpdateControls(); };
            layout.Click += (sender, e) =>
            {
                if (ReelPlan.IsCustomTemplate(activeTemplate))
                {
                    using (var dialog = new ReelSceneDialog(ReadSettings(), inputs))
                    {
                        if (dialog.ShowDialog(this) != DialogResult.OK) return;
                        production.Scene = dialog.Result;
                        if (dialog.SaveTemplate) SaveCustomTemplate();
                        UpdateControls();
                    }
                }
                else using (var dialog = new ReelLayoutDialog(ReadSettings()))
                    if (dialog.ShowDialog(this) == DialogResult.OK)
                    {
                        production.Layout = dialog.Result;
                        Schedule();
                    }
            };
            refresh.Tick += (sender, e) => { refresh.Stop(); Rebuild(); };
            animation.Tick += (sender, e) =>
            {
                foreach (var tile in thumbnails) if (tile.Visible) tile.Invalidate();
                long frameIndex = CurrentFrame();
                if (livePreview && frameIndex != lastFrame) { lastFrame = frameIndex; viewer.Invalidate(); }
            };
            viewer.Paint += (sender, e) =>
            {
                if (!ready) return;
                if (!livePreview) PaintStillPreview(e.Graphics);
                else if (settings != null) viewer.Present(e.Graphics, plan, settings.Height, CurrentFrame(),
                    settings.HasAlpha, settings.Filters, settings.Format == "WebM");
            };
            export.Click += (sender, e) => StartExport();
            cancel.Click += (sender, e) => { if (exportCancellation != null) exportCancellation.Cancel(); };
            FormClosing += (sender, e) =>
            {
                if (exporting)
                {
                    e.Cancel = true;
                    if (MessageBox.Show(this, "Cancel the export and close Demo Reels?", "Export in progress",
                        MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
                    closing = true;
                    exportCancellation.Cancel();
                    return;
                }
                if (preparation != null)
                {
                    closing = true;
                    e.Cancel = true;
                    preparation.Cancel();
                }
            };
            FormClosed += (sender, e) =>
            {
                animation.Dispose();
                refresh.Dispose();
                tooltips.Dispose();
                if (stillPreview != null) stillPreview.Dispose();
                foreach (var sample in thumbnailPlans) sample.Dispose();
                if (plan != null) plan.Dispose();
                RemoveCache(mediaRoot);
            };
            Shown += (sender, e) =>
            {
                ready = true;
                UpdateProductionCaption();
                UpdateControls();
                animation.Start();
                clock.Start();
                MarkProfileClean();
            };
        }

        public void SetGridThumbnail(int columns, int rows, int tile, int pad, int extra, long[] blocked, long[] occupied)
        {
            thumbnailColumns = columns; thumbnailRows = rows; thumbnailTile = tile; thumbnailPad = pad; thumbnailOuter = extra;
            thumbnailBlocked = new HashSet<long>(blocked);
            thumbnailOccupied = new HashSet<long>(occupied);
            gridThumbnail.AccessibleDescription = String.Format("{0} columns by {1} rows", columns, rows);
            gridThumbnail.Invalidate();
        }

        private void PaintGridThumbnail(Graphics graphics)
        {
            if (thumbnailColumns == 0 || gridThumbnail.Width < 2 || gridThumbnail.Height < 2) return;
            int pitch = thumbnailTile + 2 * thumbnailPad;
            double width = (double)thumbnailColumns * pitch + 2 * thumbnailOuter;
            double height = (double)thumbnailRows * pitch + 2 * thumbnailOuter;
            double scale = Math.Min((gridThumbnail.Width - 2) / width, (gridThumbnail.Height - 2) / height);
            float left = (float)((gridThumbnail.Width - width * scale) / 2);
            float top = (float)((gridThumbnail.Height - height * scale) / 2);
            float step = (float)(pitch * scale);
            using (var background = new SolidBrush(Color.FromArgb(24, 34, 49)))
            using (var empty = new SolidBrush(Color.FromArgb(65, 87, 116)))
            using (var occupied = new SolidBrush(Color.FromArgb(132, 188, 243)))
            {
                graphics.FillRectangle(background, left, top, (float)(width * scale), (float)(height * scale));
                if (step < 2) return;
                float inset = Math.Max(.5f, (float)(thumbnailPad * scale));
                float side = Math.Max(1, step - inset * 2);
                left += (float)(thumbnailOuter * scale) + inset;
                top += (float)(thumbnailOuter * scale) + inset;
                for (int row = 0; row < thumbnailRows; row++)
                    for (int column = 0; column < thumbnailColumns; column++)
                    {
                        long slot = (long)row * thumbnailColumns + column;
                        if (!thumbnailBlocked.Contains(slot))
                            graphics.FillRectangle(thumbnailOccupied.Contains(slot) ? occupied : empty,
                                left + column * step, top + row * step, side, side);
                    }
            }
        }

        private void PaintStillPreview(Graphics graphics)
        {
            if (viewer.Width < 2 || viewer.Height < 2) return;
            string key = generation + "|" + viewer.Width + "x" + viewer.Height;
            if (stillPreviewKey != key)
            {
                var snapshot = ReadSettings();
                if (settings != null && ReelProfiles.SameTemplate(settings.Production.Template, activeTemplate) && ReelPlan.IsClipTemplate(activeTemplate))
                {
                    snapshot.OutputWidth = settings.Width;
                    snapshot.Height = settings.Height;
                }
                snapshot.BackgroundMode = snapshot.BackgroundMode == "Transparent" ? "Transparent" : "Color";
                viewer.Aspect = (double)snapshot.Width / snapshot.Height;
                if (stillPreview != null) stillPreview.Dispose();
                stillPreview = new Bitmap(viewer.Width, viewer.Height, PixelFormat.Format32bppArgb);
                using (var raster = Graphics.FromImage(stillPreview))
                using (var sample = new ReelPlan(snapshot, inputs, null, true))
                {
                    raster.Clear(viewer.BackColor);
                    viewer.Present(raster, sample, snapshot.Height, sample.StripFrames / 5,
                        snapshot.HasAlpha, snapshot.Filters, snapshot.Format == "WebM");
                }
                stillPreviewKey = key;
            }
            graphics.DrawImageUnscaled(stillPreview, 0, 0);
        }

        private static GroupBox Box(string title) { return new GroupBox { Text = title, Dock = DockStyle.Fill, Padding = new Padding(8) }; }

        private static TableLayoutPanel Rows(Control owner)
        {
            var rows = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 104));
            rows.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            owner.Controls.Add(rows);
            return rows;
        }

        private static void AddRow(TableLayoutPanel rows, string label, Control field, int height = 30)
        {
            int row = rows.RowCount++;
            rows.RowStyles.Add(new RowStyle(SizeType.Absolute, height));
            rows.Controls.Add(new Label { Text = label, TextAlign = ContentAlignment.MiddleLeft, Dock = DockStyle.Fill }, 0, row);
            if (!(field is CheckBox)) field.Dock = DockStyle.Fill;
            rows.Controls.Add(field, 1, row);
        }

        private static void FitOptionsBox(TableLayoutPanel rows)
        {
            var group = rows.Parent;
            group.Height = (int)Math.Ceiling(rows.RowStyles.Cast<RowStyle>().Sum(row => row.Height)) +
                group.Font.Height + group.Padding.Vertical + 4;
        }

        private static FlowLayoutPanel Inline(params Control[] fields)
        {
            var row = new FlowLayoutPanel { WrapContents = false, Margin = new Padding(0) };
            row.Controls.AddRange(fields);
            return row;
        }

        private static ComboBox Choice(string selected, params string[] choices)
        {
            var box = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 74 };
            box.Items.AddRange(choices);
            box.SelectedItem = choices.First(option => String.Equals(option, selected, StringComparison.OrdinalIgnoreCase));
            return box;
        }

        private static NumericUpDown Number(int value, int min, int max)
        {
            return new NumericUpDown { Minimum = min, Maximum = max, Value = value, Width = 84, ThousandsSeparator = true };
        }

        private static NumericUpDown DecimalNumber(decimal value)
        {
            return new NumericUpDown { Minimum = .001m, Maximum = Int32.MaxValue, DecimalPlaces = 3,
                Increment = .25m, Value = value, Width = 108 };
        }

        private static Control PercentRow(TrackBar slider, NumericUpDown number, int width, string units = "%")
        {
            number.Width = width;
            var value = Inline(number, new Label { Text = units, AutoSize = true, Margin = new Padding(0, 7, 0, 0) });
            value.Dock = DockStyle.Right;
            value.Width = width + 24;
            var row = new Panel();
            slider.Dock = DockStyle.Fill;
            row.Controls.Add(slider);
            row.Controls.Add(value);
            return row;
        }

        private static void BindPercent(TrackBar slider, NumericUpDown field, Action changed)
        {
            bool syncing = false;
            slider.ValueChanged += (sender, e) =>
            {
                if (!syncing) field.Value = slider.Value;
            };
            field.ValueChanged += (sender, e) =>
            {
                syncing = true;
                try { slider.Value = Math.Max(slider.Minimum, Math.Min(slider.Maximum, (int)field.Value)); }
                finally { syncing = false; }
                changed();
            };
        }

        private static TrackBar Slider(int value, int minimum, int maximum, int frequency)
        {
            return new TrackBar { Minimum = minimum, Maximum = maximum, Value = value, TickFrequency = frequency,
                AutoSize = false };
        }

        private static Button Button(string text) { return new Button { Text = text, AutoSize = true }; }

        private static void RemoveCache(string directory)
        {
            try { if (Directory.Exists(directory)) Directory.Delete(directory, true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        private Color PickColor(Color original)
        {
            using (var dialog = new ColorDialog { Color = original, FullOpen = true })
                return dialog.ShowDialog(this) == DialogResult.OK ? dialog.Color : original;
        }

        private string PickFile(string filter, string current)
        {
            using (var dialog = new OpenFileDialog { Filter = filter, InitialDirectory = outputDirectory })
            {
                if (!String.IsNullOrEmpty(current)) dialog.FileName = current;
                return dialog.ShowDialog(this) == DialogResult.OK ? dialog.FileName : null;
            }
        }

        private void ChooseBackground()
        {
            if (background.Text == "Color") backColor = PickColor(backColor);
            else if (background.Text == "Image")
                imagePath = PickFile("JPEG or PNG|*.jpg;*.jpeg;*.png", imagePath) ?? imagePath;
            else if (background.Text == "Video / Animation")
                videoPath = PickFile("Video or GIF|*.gif;*.mp4;*.mov;*.webm;*.mpeg;*.mpg;*.mkv", videoPath) ?? videoPath;
            UpdateControls();
        }

        private void UpdateControls()
        {
            if (!ready || switchingFormat) return;
            switchingFormat = true;
            try
            {
                if (format.Text == "WebM" && !background.Items.Contains("Transparent")) background.Items.Add("Transparent");
                if (format.Text != "WebM" && background.Items.Contains("Transparent"))
                {
                    if (background.Text == "Transparent") background.SelectedItem = "Color";
                    background.Items.Remove("Transparent");
                }
            }
            finally { switchingFormat = false; }
            fps.Enabled = customFps.Enabled = format.Enabled = !production.Social;
            resolution.Enabled = !production.Social && !ReelPlan.IsClipTemplate(activeTemplate);
            stripOptionBox.Visible = glowOptionBox.Visible = !ReelPlan.IsClipTemplate(activeTemplate);
            bool custom = ReelPlan.IsCustomTemplate(activeTemplate);
            var stripRows = (TableLayoutPanel)speedMode.Parent;
            foreach (var control in new[] { (Control)speedMode, speedTrack.Parent, speedIdeas })
            {
                int row = stripRows.GetRow(control);
                if (row < 0) continue;
                stripRows.RowStyles[row].Height = custom ? 0 : (control == speedTrack.Parent ? 36 : 32);
                var caption = stripRows.GetControlFromPosition(0, row);
                if (caption != null) caption.Visible = !custom;
                control.Visible = !custom;
            }
            recommended.Visible = !custom;
            stripRows.GetControlFromPosition(0, stripRows.GetRow(stripGap.Parent)).Text = custom ? "Tile spacing" : "Strip padding";
            stripRows.GetControlFromPosition(0, stripRows.GetRow(speedMode)).Text =
                activeTemplate == "Double filmstrip" ? "Shared strip speed" : "Strip speed";
            FitOptionsBox(stripRows);
            UpdateLayerTiming(custom);
            UpdateGlowTargets(custom);
            customFps.Visible = fps.Text == "Custom";
            loops.Visible = duration.Text == "Full revolutions";
            seconds.Visible = duration.Text == "Seconds";
            clone.Enabled = duration.Text != "Seconds";
            cloneFrames.Enabled = clone.Enabled && clone.Checked;
            firstLoops.Visible = speedMode.Text == "First GIF loops";
            revolutionSeconds.Visible = speedMode.Text == "Seconds per revolution";
            speedTrack.Visible = speedMode.Text == "Slow to fast";
            speedEntry.Visible = speedMode.Text != "Slow to fast";
            frame.Enabled = ReelPlan.HasSelectionFrames(production);
            bool showFrames = frame.Enabled && frame.Checked;
            frameScale.Enabled = framePercent.Enabled = showFrames;
            glow.Enabled = !custom || production.ImageLayers().Any();
            glowIntensity.Enabled = glowRadius.Enabled = glowPicker.Enabled = glowStyle.Enabled = glowTarget.Enabled = glow.Enabled && glow.Checked;
            glowPicker.Text = "Pick color...  " + ColorTranslator.ToHtml(glowColor);
            tooltips.SetToolTip(loops, "Number of complete strip passes.");
            tooltips.SetToolTip(seconds, "Exact export duration in seconds.");
            backgroundPicker.Enabled = background.Text != "Transparent";
            string source = background.Text == "Image" ? imagePath : videoPath;
            backgroundPicker.Text = background.Text == "Color" ? "Pick color...  " + ColorTranslator.ToHtml(backColor) :
                String.IsNullOrEmpty(source) ? "Browse..." : Path.GetFileName(source);
            backgroundPicker.AutoSize = false;
            backgroundPicker.AutoEllipsis = true;
            tooltips.SetToolTip(backgroundPicker, source ?? "");
            framePicker.Enabled = showFrames && String.IsNullOrEmpty(overlayPath);
            framePicker.Text = "Pick color...  " + ColorTranslator.ToHtml(frameColor);
            overlayPicker.Enabled = showFrames;
            overlayClear.Enabled = showFrames && !String.IsNullOrEmpty(overlayPath);
            tooltips.SetToolTip(overlayPicker, overlayPath ?? "");
            overlayPicker.Text = String.IsNullOrEmpty(overlayPath) ? "Use PNG / GIF..." : "Change file...";
            Schedule();
        }


        private void UpdateGlowTargets(bool custom)
        {
            var labels = new List<string> { "All main images" };
            var ids = new List<string> { "" };
            if (custom)
            {
                var layers = production.Scene ?? new ReelElement[0];
                foreach (var layer in layers.Reverse().Where(ReelPlan.SupportsGlow))
                {
                    labels.Add(LayerLabel(layer));
                    ids.Add(layer.Id);
                }
            }
            else
            {
                labels.Add(activeTemplate == "Double filmstrip" ? "Lower main" : "Main image");
                ids.Add("lower-main");
                if (activeTemplate == "Double filmstrip") { labels.Add("Upper main"); ids.Add("upper-main"); }
            }

            string target = production.GlowTarget ?? "";
            int selected = ids.IndexOf(target);
            if (custom && selected < 0)
            {
                selected = ids.Count;
                labels.Add("Unavailable layer");
                ids.Add(target);
            }
            updatingGlowTargets = true;
            try
            {
                if (!ids.SequenceEqual(glowTargetIds) || !labels.SequenceEqual(glowTarget.Items.Cast<string>()))
                {
                    glowTargetIds = ids.ToArray();
                    glowTarget.Items.Clear();
                    glowTarget.Items.AddRange(labels.ToArray());
                }
                glowTarget.SelectedIndex = Math.Max(0, selected);
            }
            finally { updatingGlowTargets = false; }
        }

        private ReelElement[] TimedLayers()
        {
            return (production.Scene ?? new ReelElement[0]).Where(ReelPlan.HasLayerTiming).Reverse().ToArray();
        }

        private string LayerLabel(ReelElement layer)
        {
            return (production.Scene.Length-Array.IndexOf(production.Scene,layer)) + ". " + layer.Kind;
        }

        private void UpdateLayerTiming(bool custom)
        {
            if (custom && production.Scene != null && production.Scene.Any(layer => layer == null || String.IsNullOrEmpty(layer.Id)))
                production.Scene = ReelElement.CopyScene(production.Scene);
            var layers = custom ? TimedLayers() : new ReelElement[0];
            if (custom)
            {
                if (!layers.Any(layer => layer.Id == production.RevolutionLayer)) production.RevolutionLayer = null;
                if (!layers.Any(layer => layer.Id == production.PerfectLoopLayer)) production.PerfectLoopLayer = null;
            }
            bool visible = layers.Length > 0;
            layerTimingBox.Visible = visible;
            var generalRows = (TableLayoutPanel)loopTarget.Parent;
            int at = generalRows.GetRow(loopTarget);
            bool showReference = visible && duration.Text != "Seconds";
            generalRows.RowStyles[at].Height = showReference ? 30 : 0;
            generalRows.GetControlFromPosition(0,at).Visible = loopTarget.Visible = showReference;
            FitOptionsBox(generalRows);
            updatingTiming = true;
            try
            {
                if (showReference)
                {
                    loopTarget.Items.Clear();
                    loopTarget.Items.Add("All timed layers (shared loop)");
                    loopTarget.Items.AddRange(layers.Select(LayerLabel).ToArray());
                    string reference = duration.Text == "Perfect loop" ? production.PerfectLoopLayer : production.RevolutionLayer;
                    loopTarget.SelectedIndex = Array.FindIndex(layers,layer => layer.Id == reference)+1;
                }
                string key = String.Join("|",layers.Select(layer => layer.Id + ":" + layer.Speed.ToString("R",CultureInfo.InvariantCulture)));
                if (layerTimingKey == key) return;
                layerTimingKey = key;
                foreach (Control old in layerSpeedRows.Controls.Cast<Control>().ToArray()) old.Dispose();
                layerSpeedRows.RowStyles.Clear();
                layerSpeedRows.RowCount = 0;
                foreach (var layer in layers)
                {
                    string id = layer.Id, caption = LayerLabel(layer);
                    float configured = Single.IsNaN(layer.Speed) || Single.IsInfinity(layer.Speed) ? 100 : layer.Speed;
                    var speed = new NumericUpDown { Minimum=0, Maximum=10000, DecimalPlaces=2, Increment=1, AccessibleName=caption+" speed (%)",
                        Value=(decimal)Math.Max(0,Math.Min(10000,configured)) };
                    var slider = Slider(Math.Max(0,Math.Min(150,(int)Math.Round(speed.Value))),0,150,25);
                    BindPercent(slider,speed,() =>
                    {
                        var current = TimedLayers().FirstOrDefault(candidate => candidate.Id == id);
                        if (current == null) return;
                        current.Speed = (float)speed.Value;
                        Schedule();
                    });
                    AddRow(layerSpeedRows,caption,PercentRow(slider,speed,67),34);
                    tooltips.SetToolTip(speed,"At 100%, the layer advances by one image per second. Zero holds the first image.");
                }
                if (visible)
                {
                    layerSuggestions = Button("Suggest shorter loops...");
                    layerSuggestions.Click += (sender,e) => SuggestLayerLoops();
                    AddRow(layerSpeedRows,"",layerSuggestions);
                }
                else layerSuggestions = null;
                FitOptionsBox(layerSpeedRows);
            }
            finally { updatingTiming=false; }
        }

        private async void SuggestLayerLoops()
        {
            if (plan == null || !export.Enabled || findingLoops) return;
            var originalPlan = plan;
            var layers = TimedLayers();
            if (layers.Length == 0) return;
            findingLoops = true;
            try
            {
                status.Text = "Checking compatible loop lengths...";
                var suggestions = await Task.Run(() => originalPlan.SuggestLayerLoops(warnSeconds));
                if (IsDisposed || closing || !Object.ReferenceEquals(plan,originalPlan) || !export.Enabled) return;
                status.Text = "";
                if (suggestions.Length > 0)
                {
                    int selected = PickOption("Shorter loops", "Choose speed adjustments. Each layer changes by at most 15%.",
                        suggestions.Cast<object>().ToArray());
                    if (selected < 0) return;
                    foreach (var layer in TimedLayers())
                    {
                        float speed;
                        if (suggestions[selected].Speeds.TryGetValue(layer.Id,out speed)) layer.Speed=speed;
                    }
                    production.PerfectLoopLayer = null;
                }
                else
                {
                    int selected = PickOption("Shorter loops", "No shorter shared loop fits the limit with speed changes of 15% or less. " +
                        "Choose a reference layer if the others can cut at the loop point.", layers.Select(LayerLabel).Cast<object>().ToArray());
                    if (selected < 0) return;
                    production.PerfectLoopLayer=layers[selected].Id;
                }
                duration.SelectedItem="Perfect loop";
                UpdateControls();
            }
            catch (Exception ex) { if (!closing) MessageBox.Show(this,ex.Message,"Could not calculate loop options"); }
            finally { findingLoops=false; }
        }

        private ReelProfile CaptureProfile(string name)
        {
            var current = ReadSettings();
            return new ReelProfile
            {
                Name = name, Template = activeTemplate, Format = current.Format, Fps = current.Fps, Height = current.Height,
                BackgroundMode = current.BackgroundMode, BackgroundImage = imagePath, BackgroundVideo = videoPath,
                BackgroundColor = backColor.ToArgb(), FrameColor = frameColor.ToArgb(), GlowColor = glowColor.ToArgb(),
                Duration = current.Duration, Seconds = current.Seconds, Revolutions = current.Loops, SpeedMode = current.SpeedMode,
                FirstGifLoops = firstLoops.Value, RevolutionSeconds = revolutionSeconds.Value, SpeedSlider = (int)speedValue.Value,
                PaddingPixels = current.Gap, FrameScale = current.FrameScale, ShowFrame = current.ShowFrame,
                Overlay = overlayPath, Glow = current.Glow, GlowIntensity = current.GlowIntensity, GlowReach = current.GlowRadius, GlowStyle = current.GlowStyle,
                Filters = ReelFilterSpec.CopyList(current.Filters), Production = production.Copy(),
                CloneLastFrame = clone.Checked, CloneFrames = (int)cloneFrames.Value, Dividers = current.Dividers
            };
        }

        private string ProfileState()
        {
            return new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(CaptureProfile(""));
        }

        private void MarkProfileClean() { profileBaseline = ProfileState(); }

        private bool ConfirmProfileChange()
        {
            if (profileBaseline == null || profileBaseline == ProfileState()) return true;
            var result = MessageBox.Show(this, "Save the current settings as a profile before continuing?",
                "Unsaved profile changes", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            return result == DialogResult.No || (result == DialogResult.Yes && SaveProfile());
        }

        private string AskSaveName(string title, string[] existing, string initial = null)
        {
            using (var dialog = new Form { Text = title, ShowIcon = false, StartPosition = FormStartPosition.CenterParent,
                FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false,
                ClientSize = new Size(430, 119), Padding = new Padding(12), Font = Font })
            {
                var name = new ComboBox { Dock = DockStyle.Top, MaxLength = 100, DropDownStyle = ComboBoxStyle.DropDown };
                name.Items.AddRange(existing);
                name.Text = initial ?? "";
                var caption = new Label { Dock = DockStyle.Top, Height = 22, Text = "Enter a new name or choose one to replace." };
                var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 35 };
                var save = new Button { Text = "Save", DialogResult = DialogResult.OK, Enabled = !String.IsNullOrWhiteSpace(name.Text) };
                var back = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
                name.TextChanged += (sender, e) => save.Enabled = !String.IsNullOrWhiteSpace(name.Text);
                footer.Controls.AddRange(new Control[] { save, back });
                dialog.Controls.Add(name); dialog.Controls.Add(caption); dialog.Controls.Add(footer);
                dialog.AcceptButton = save; dialog.CancelButton = back;
                if (dialog.ShowDialog(this) != DialogResult.OK) return null;
                string value = name.Text.Trim();
                if (existing.Any(item => String.Equals(item, value, StringComparison.OrdinalIgnoreCase)) &&
                    MessageBox.Show(this, "Replace \"" + value + "\"?", title, MessageBoxButtons.YesNo,
                        MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return null;
                return value;
            }
        }

        private bool SaveProfile()
        {
            try
            {
                string value = AskSaveName("Save " + ReelPlan.TemplateTitle(activeTemplate) + " profile",
                    ReelProfiles.Read(profilePath, activeTemplate).Select(profile => profile.Name).ToArray());
                if (value == null) return false;
                ReelProfiles.Save(profilePath, CaptureProfile(value));
                status.Text = "Profile saved: " + value;
                MarkProfileClean();
                return true;
            }
            catch (Exception ex) { MessageBox.Show(this, ex.Message, "Could not save profile", MessageBoxButtons.OK, MessageBoxIcon.Error); return false; }
        }

        private void RegisterTemplate(string id, ReelProduction definition)
        {
            if (!savedTemplates.ContainsKey(id))
            {
                var card = new Button { Text = ReelPlan.TemplateTitle(id), Width = 152, Height = 46, UseVisualStyleBackColor = false,
                    FlatStyle = FlatStyle.Flat, ForeColor = Color.White, AutoEllipsis = true, AccessibleName = ReelPlan.TemplateTitle(id) + " template" };
                card.Click += (sender, e) => SelectTemplate(id);
                templateButtons[id] = card;
                templateCards.Controls.Add(card);
            }
            savedTemplates[id] = definition.Copy();
        }

        private void SaveCustomTemplate()
        {
            try
            {
                var existing = savedTemplates.Keys.Select(ReelPlan.TemplateTitle).ToArray();
                string value = AskSaveName("Save custom template", existing, activeTemplate == ReelPlan.SandboxTemplate ? null : ReelPlan.TemplateTitle(activeTemplate));
                if (value == null) return;
                string id = savedTemplates.Keys.FirstOrDefault(key =>
                    String.Equals(ReelPlan.TemplateTitle(key), value, StringComparison.OrdinalIgnoreCase)) ?? ReelPlan.CustomPrefix + value;
                var definition = NewTemplateProduction(id);
                definition.Scene = production.Copy().Scene;
                ReelProfiles.Save(profilePath, new ReelProfile { Name = ReelPlan.TemplateTitle(id), Template = id,
                    Production = definition, IsTemplate = true });
                RegisterTemplate(id, definition);
                activeTemplate = production.Template = id;

                MarkTemplate();
                status.Text = "Template saved: " + value;
            }
            catch (Exception ex) { MessageBox.Show(this, ex.Message, "Could not save template", MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private ReelProfile PickProfile(ReelProfile[] profiles)
        {
            using (var dialog = new Form { Text = "Load profile", StartPosition = FormStartPosition.CenterParent, ShowIcon = false,
                ClientSize = new Size(680, 330), MinimumSize = new Size(500, 300), Padding = new Padding(10), Font = Font })
            {
                var lists = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2 };
                lists.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
                lists.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
                lists.RowStyles.Add(new RowStyle(SizeType.Absolute, 26));
                lists.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
                var current = new ListBox { Dock = DockStyle.Fill };
                var all = new ListBox { Dock = DockStyle.Fill };
                current.Items.AddRange(profiles.Where(p => ReelProfiles.SameTemplate(p.Template, activeTemplate)).ToArray());
                all.Items.AddRange(profiles.Select(p => p.Name + " (" + ReelPlan.TemplateTitle(p.Template) + ")").ToArray());
                lists.Controls.Add(new Label { Text = "Current template", AutoSize = true }, 0, 0);
                lists.Controls.Add(new Label { Text = "All profiles", AutoSize = true }, 1, 0);
                lists.Controls.Add(current, 0, 1); lists.Controls.Add(all, 1, 1);
                var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, FlowDirection = FlowDirection.RightToLeft, Height = 36 };
                var load = new Button { Text = "Load", DialogResult = DialogResult.OK, Enabled = false };
                var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
                current.SelectedIndexChanged += (sender, e) =>
                {
                    if (current.SelectedIndex >= 0) all.ClearSelected();
                    load.Enabled = current.SelectedIndex >= 0 || all.SelectedIndex >= 0;
                };
                all.SelectedIndexChanged += (sender, e) =>
                {
                    if (all.SelectedIndex >= 0) current.ClearSelected();
                    load.Enabled = current.SelectedIndex >= 0 || all.SelectedIndex >= 0;
                };
                footer.Controls.AddRange(new Control[] { load, cancel });
                dialog.Controls.Add(lists); dialog.Controls.Add(footer);
                dialog.AcceptButton = load; dialog.CancelButton = cancel;
                if (dialog.ShowDialog(this) != DialogResult.OK) return null;
                return all.SelectedIndex >= 0 ? profiles[all.SelectedIndex] : current.SelectedItem as ReelProfile;
            }
        }

        private void LoadProfile()
        {
            try
            {
                var profiles = ReelProfiles.Read(profilePath, null);
                if (profiles.Length == 0)
                {
                    MessageBox.Show(this, "No profiles are saved in env.yaml.", "Load profile");
                    return;
                }
                var choice = PickProfile(profiles);
                if (choice == null || !ConfirmProfileChange()) return;
                string template = choice.Template == "Filtered media" ? "Custom Video Input" : choice.Template;
                if (!templateButtons.ContainsKey(template))
                {
                    if (!ReelPlan.IsCustomTemplate(template) || choice.Production == null)
                        throw new InvalidOperationException("The selected profile has no usable template.");
                    var definition = NewTemplateProduction(template);
                    definition.Scene = choice.Production.Copy().Scene;
                    ReelProfiles.Save(profilePath, new ReelProfile { Name = ReelPlan.TemplateTitle(template),
                        Template = template, Production = definition, IsTemplate = true });
                    RegisterTemplate(template, definition);
                }
                SwitchTemplate(template);
                ApplyProfile(choice);
                MarkProfileClean();
                status.Text = "Profile loaded: " + choice.Name;
            }
            catch (Exception ex) { MessageBox.Show(this, ex.Message, "Could not load profile", MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private static void SetNumber(NumericUpDown field, decimal value)
        {
            field.Value = Math.Max(field.Minimum, Math.Min(field.Maximum, value));
        }

        private void SetFps(int value)
        {
            string label = value.ToString(CultureInfo.InvariantCulture);
            SetNumber(customFps, value);
            fps.SelectedItem = fps.Items.Contains(label) ? label : "Custom";
        }

        private void ApplyProfile(ReelProfile profile)
        {
            if (!ReelProfiles.SameTemplate(profile.Template, activeTemplate))
                throw new InvalidOperationException("This profile belongs to a different template.");
            switchingFormat = true;
            try
            {
                SetFps(profile.Fps);
                resolution.SelectedItem = profile.Height == 720 ? "720p" : "1080p";
                format.SelectedItem = profile.Format == "WebM" ? "WebM" : "MP4";
                if (format.Text == "WebM" && !background.Items.Contains("Transparent")) background.Items.Add("Transparent");
                background.SelectedItem = background.Items.Contains(profile.BackgroundMode ?? "") ? profile.BackgroundMode : "Color";
                duration.SelectedItem = duration.Items.Contains(profile.Duration ?? "") ? profile.Duration : "Perfect loop";
                speedMode.SelectedItem = speedMode.Items.Contains(profile.SpeedMode ?? "") ? profile.SpeedMode : "First GIF loops";
                imagePath = profile.BackgroundImage;
                videoPath = profile.BackgroundVideo;
                overlayPath = profile.Overlay;
                backColor = Color.FromArgb(profile.BackgroundColor);
                frameColor = Color.FromArgb(profile.FrameColor);
                glowColor = Color.FromArgb(profile.GlowColor);
                SetNumber(firstLoops, profile.FirstGifLoops);
                SetNumber(revolutionSeconds, profile.RevolutionSeconds);
                SetNumber(stripGap, profile.PaddingPixels);
                SetNumber(loops, profile.Revolutions);
                SetNumber(seconds, profile.Seconds);
                SetNumber(glowIntensity, profile.GlowIntensity);
                SetNumber(glowRadius, profile.GlowReach);
                SetNumber(cloneFrames, profile.CloneFrames);
                SetNumber(speedValue, profile.SpeedSlider);
                SetNumber(framePercent, profile.FrameScale);
                glowStyle.SelectedItem = glowStyle.Items.Contains(profile.GlowStyle ?? "") ? profile.GlowStyle : "Soft blur";
                if (profile.Production != null)
                {
                    production = profile.Production.Copy();
                    production.Template = activeTemplate;
                    UpdateProductionCaption();
                }
                SetFilters(profile.Filters == null ? ReelFilterSpec.FromLegacy(profile.VideoFilter,
                    profile.VideoFilterStrength, profile.CrtTransparentBorder) : profile.Filters);
                frame.Checked = profile.ShowFrame;
                glow.Checked = profile.Glow;
                clone.Checked = profile.CloneLastFrame;
                var bands = profile.Dividers;
                if (bands != null && bands.Length == 5 && bands[0] >= .02f && bands[4] <= .98f &&
                    Enumerable.Range(1, 4).All(i => bands[i] - bands[i - 1] >= .01f))
                    dividers = (float[])bands.Clone();
            }
            finally { switchingFormat = false; }
            UpdateControls();
        }

        private int PickOption(string title, string guidance, object[] choices)
        {
            using (var dialog = new Form { Text = title, ShowIcon = false, Font = Font, StartPosition = FormStartPosition.CenterParent,
                ClientSize = new Size(730, 275), MinimumSize = new Size(510, 240), Padding = new Padding(12) })
            {
                var list = new ListBox { Dock = DockStyle.Fill, IntegralHeight = false, HorizontalScrollbar = true };
                list.Items.AddRange(choices);
                list.SelectedIndex = 0;
                var note = new Label { Dock = DockStyle.Top, Height = 52, Text = guidance };
                var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 36, FlowDirection = FlowDirection.RightToLeft };
                var apply = new Button { Text = "Apply", DialogResult = DialogResult.OK };
                var back = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel };
                list.DoubleClick += (sender, e) => { if (list.SelectedIndex >= 0) dialog.DialogResult = DialogResult.OK; };
                footer.Controls.AddRange(new Control[] { apply, back });
                dialog.Controls.Add(list);
                dialog.Controls.Add(note);
                dialog.Controls.Add(footer);
                dialog.AcceptButton = apply;
                dialog.CancelButton = back;
                return dialog.ShowDialog(this) == DialogResult.OK ? list.SelectedIndex : -1;
            }
        }

        private static ReelSuggestion MakeSuggestion(long frames, int rate, string heading, BigInteger total,
            float[] layout, string duration)
        {
            return new ReelSuggestion
            {
                Frames = frames, Fps = rate, Dividers = layout, Duration = duration,
                Description = heading + "  |  Revolution: " + ReelMedia.TimeText(frames, rate) +
                    "  |  Export: " + ReelMedia.TimeText(total, rate) + "  |  " + rate + " FPS"
            };
        }

        private void ShowSuggestions(bool recommend)
        {
            if (plan == null) return;
            try
            {
                var choices = new List<ReelSuggestion>();
                int rate = settings.Fps, clones = settings.CloneFrames;
                long limit = (long)rate * warnSeconds - clones;
                if (recommend)
                {
                    AddPerfectRecommendation(choices, plan, rate, clones, null, "Perfect in one revolution");
                    // FPS changes can alter the sampling period of GIFs. Motion video must first be decoded at its new FPS.
                    if (settings.BackgroundMode != "Video / Animation" ||
                        String.Equals(Path.GetExtension(settings.BackgroundPath), ".gif", StringComparison.OrdinalIgnoreCase))
                    {
                        foreach (int candidate in new[] { 25, 30, 50, 60 }.Where(value => value != rate)
                            .OrderBy(value => Math.Abs(value - rate)))
                        {
                            var variant = ReadSettings();
                            variant.Fps = candidate;
                            variant.SpeedMode = "Seconds per revolution";
                            variant.SpeedValue = (double)plan.StripFrames / rate;
                            using (var alternative = new ReelPlan(variant, inputs, null, false))
                                AddPerfectRecommendation(choices, alternative, candidate, clones, null, "Perfect in one revolution");
                        }
                    }
                    var layout = ReadSettings();
                    layout.Dividers = new[] { .10f, .32f, .54f, .70f, .91f };
                    using (var alternative = new ReelPlan(layout, inputs, ActiveDecodedFrames(layout), false))
                        AddPerfectRecommendation(choices, alternative, rate, clones, layout.Dividers, "Taller main area and strip");
                    if (choices.Count == 0)
                    {
                        long closest = ReelSuggestions.ClosestPass(plan, limit);
                        if (closest > 0) choices.Add(MakeSuggestion(closest, rate, "Closest single revolution (animation may jump)",
                            (BigInteger)closest + clones, null, "Full revolutions"));
                    }
                }
                foreach (long frames in ReelSuggestions.Nearby(plan, rate, warnSeconds, clones))
                {
                    string direction = frames < plan.StripFrames ? "Faster" : "Slower";
                    choices.Add(MakeSuggestion(frames, rate, direction, ReelPlan.Lcm(frames, plan.AnimationPeriod) + clones, null, "Perfect loop"));
                }
                if (choices.Count == 0)
                {
                    MessageBox.Show(this, "No nearby speed keeps the export within " + ReelMedia.TimeText(warnSeconds, 1) +
                        ". The input animations alone need " + ReelMedia.TimeText(plan.AnimationPeriod, rate) +
                        " to return to their starting frames.", "Loop suggestions");
                    return;
                }
                string title = recommend ? "Recommended settings" : "Nearby strip speeds";
                string guidance = recommend ? "Single-revolution loops come first when the media timing allows them." :
                    "Up to two faster and two slower speeds that fit within the perfect-loop warning limit.";
                if (clones > 0) guidance += " Cloned frames add an end hold.";
                int selection = PickOption(title, guidance, choices.ToArray());
                if (selection < 0) return;
                var chosen = choices[selection];
                SetFps(chosen.Fps);
                if (chosen.Dividers != null) dividers = chosen.Dividers;
                speedMode.SelectedItem = "Seconds per revolution";
                SetNumber(revolutionSeconds, Math.Round((decimal)chosen.Frames / chosen.Fps, 3));
                duration.SelectedItem = chosen.Duration;
                if (chosen.Duration == "Full revolutions") loops.Value = 1;
                UpdateControls();
            }
            catch (Exception ex) { MessageBox.Show(this, ex.Message, "Could not calculate loop suggestions", MessageBoxButtons.OK, MessageBoxIcon.Error); }
        }

        private void AddPerfectRecommendation(List<ReelSuggestion> suggestions, ReelPlan candidate, int rate, int clones,
            float[] layout, string title)
        {
            long length = ReelSuggestions.SinglePass(candidate, (long)warnSeconds * rate - clones);
            if (length > 0) suggestions.Add(MakeSuggestion(length, rate, title, (BigInteger)length + clones, layout, "Perfect loop"));
        }

        private string[] ActiveDecodedFrames(ReelSettings options)
        {
            return options.BackgroundMode == "Video / Animation" && !String.IsNullOrEmpty(options.BackgroundPath)
                && !String.Equals(Path.GetExtension(options.BackgroundPath), ".gif", StringComparison.OrdinalIgnoreCase) ? decodedFrames : null;
        }

        private void UpdateFilterCaption()
        {
            filtersButton.Text = filterSelection.Length == 0 ? "Edit filters..." :
                "Edit filters (" + filterSelection.Length + ")...";
            tooltips.SetToolTip(filtersButton, filterSelection.Length == 0 ? "Apply filters to the whole reel." :
                String.Join(" > ", filterSelection.Select(filter => filter.Style)));
        }

        private void SetFilters(ReelFilterSpec[] filters)
        {
            filterSelection = ReelFilterSpec.CopyList(filters);
            UpdateFilterCaption();
            stillPreviewKey = null;
            if (!exporting)
            {
                if (settings != null) settings.Filters = filterSelection;
                viewer.Invalidate();
            }
        }

        private void EditFilters()
        {
            var previous = ReelFilterSpec.CopyList(filterSelection);
            using (var dialog = new ReelFilterDialog(previous, format.Text == "WebM", SetFilters))
            {
                dialog.Font = Font;
                if (dialog.ShowDialog(this) == DialogResult.OK) SetFilters(dialog.Result);
                else SetFilters(previous);
            }
        }

        private ReelSettings ReadSettings()
        {
            var result = new ReelSettings
            {
                Production = production.Copy(),
                Fps = fps.Text == "Custom" ? (int)customFps.Value : Int32.Parse(fps.Text, CultureInfo.InvariantCulture),
                Height = resolution.Text == "720p" ? 720 : 1080,
                Format = format.Text, Gap = (int)stripGap.Value, SpeedMode = speedMode.Text,
                SpeedValue = (double)(speedMode.Text == "First GIF loops" ? firstLoops.Value : revolutionSeconds.Value),
                SpeedSlider = (int)speedValue.Value, FrameScale = (int)framePercent.Value,
                Glow = glow.Checked, GlowColor = glowColor, GlowIntensity = (int)glowIntensity.Value, GlowRadius = (int)glowRadius.Value,
                GlowStyle = glowStyle.Text, Filters = ReelFilterSpec.CopyList(filterSelection),
                CloneFrames = clone.Checked ? (int)cloneFrames.Value : 0,
                Loops = (int)loops.Value, Seconds = (int)seconds.Value, Duration = duration.Text,
                BackgroundMode = background.Text, BackgroundColor = backColor, FrameColor = frameColor,
                BackgroundPath = background.Text == "Image" ? imagePath : videoPath,
                ShowFrame = frame.Checked, OverlayPath = overlayPath, Dividers = (float[])dividers.Clone()
            };
            if (production.Social)
            {
                var preset = ReelSocialPreset.All.FirstOrDefault(item => item.Name == production.Platform) ?? ReelSocialPreset.All[0];
                result.SocialPreset = preset;
                result.Height = preset.Height; result.OutputWidth = preset.Width; result.Fps = preset.Fps;
                result.Format = "MP4"; result.Production.Codec = "Default";
                if (result.Production.Compression == "Lossless") { result.Production.Compression = "Constant quality"; result.Production.Crf = 17; }
                if (result.BackgroundMode == "Transparent") result.BackgroundMode = "Color";
            }
            else if (activeTemplate == "Custom Video Input" && !production.SourceSize)
            {
                result.OutputWidth = production.CustomWidth; result.Height = production.CustomHeight;
            }
            return result;
        }

        private void Schedule()
        {
            if (!ready || closing) return;
            export.Enabled = recommended.Enabled = speedIdeas.Enabled = false;
            stillPreviewKey = null;
            if (!livePreview) viewer.Invalidate();
            refresh.Stop();
            refresh.Start();
        }


        private static ReelProduction NewTemplateProduction(string template)
        {
            var options = new ReelProduction { Template = template, Angle = template == "Diagonal wall" ? -30 : 0 };
            if (template == "Double filmstrip") { options.MainY = 33; options.MainScale = 34; }
            return options;
        }

        private void MarkTemplate()
        {
            foreach (var item in templateButtons)
                item.Value.BackColor = item.Key == activeTemplate ? Color.FromArgb(43, 101, 173) : Color.FromArgb(62, 65, 73);
        }

        private void SelectTemplate(string template)
        {
            if (ReelProfiles.SameTemplate(template, activeTemplate) || !ConfirmProfileChange()) return;
            SwitchTemplate(template);
            MarkProfileClean();
        }

        private void SwitchTemplate(string template)
        {
            if (ReelProfiles.SameTemplate(template, activeTemplate)) return;
            templateSettings[activeTemplate] = production.Copy();
            templateFilters[activeTemplate] = ReelFilterSpec.CopyList(filterSelection);
            var prior = production;
            activeTemplate = template;
            if (!templateSettings.TryGetValue(template, out production))
                production = savedTemplates.ContainsKey(template) ? savedTemplates[template].Copy() : NewTemplateProduction(template);
            production.Social = prior.Social;
            production.Platform = prior.Platform;
            production.Premium = prior.Premium;
            ReelFilterSpec[] filters;
            SetFilters(templateFilters.TryGetValue(template, out filters) ? filters : new ReelFilterSpec[0]);
            MarkTemplate();

            UpdateProductionCaption();
            UpdateControls();
        }

        private void UpdateProductionCaption()
        {
            productionButton.Text = production.Social ? "Social video settings..." : "Production settings...";
            if (socialMode.Checked != production.Social)
            {
                bool was = switchingFormat;
                switchingFormat = true;
                try { socialMode.Checked = production.Social; }
                finally { switchingFormat = was; }
            }
        }

        private void EditProduction()
        {
            using (var dialog = new ReelProductionDialog(production, ffmpeg))
            {
                var previous = production.Copy();
                dialog.Font = Font;
                dialog.Changed += value => { production = value; UpdateProductionCaption(); UpdateControls(); };
                production = dialog.ShowDialog(this) == DialogResult.OK ? dialog.Options.Copy() : previous;
                UpdateProductionCaption();
                UpdateControls();
            }
        }

        private static bool IsStillOrGif(string path)
        {
            return new[] { ".gif", ".png", ".jpg", ".jpeg" }.Contains(Path.GetExtension(path), StringComparer.OrdinalIgnoreCase);
        }

        private static string MediaKey(string path)
        {
            var file = new FileInfo(path);
            if (!file.Exists) throw new FileNotFoundException("Media file was not found.", path);
            return file.FullName + "|" + file.LastWriteTimeUtc.Ticks + "|" + file.Length;
        }

        private async Task<bool> PrepareSelectedGrid(int request)
        {
            if (gridSnapshot != null && File.Exists(gridSnapshot)) return true;
            if (gridArguments == null || gridArguments.Length == 0)
                throw new InvalidOperationException(String.IsNullOrEmpty(gridSnapshotError) ?
                    "Select a grid with input images before opening Demo Reels." : gridSnapshotError);
            Directory.CreateDirectory(mediaRoot);
            string file = Path.Combine(mediaRoot, "selected-grid" + gridExtension);
            var token = new CancellationTokenSource();
            preparation = token;
            timing.Text = "Rendering the selected grid...";
            try
            {
                await Task.Run(() => ReelMedia.RenderGrid(ffmpeg, gridArguments, file, token.Token));
                if (request != generation || closing) return false;
                gridSnapshot = file;
                return true;
            }
            finally
            {
                preparation = null;
                token.Dispose();
                if (gridSnapshot == null) File.Delete(file);
                if (closing) BeginInvoke(new Action(Close));
            }
        }

        private static string FrameGuide(ReelSettings settings, ReelPlan plan)
        {
            if (!settings.ShowFrame || !ReelPlan.HasSelectionFrames(settings.Production)) return "";
            if (ReelPlan.IsCustomTemplate(settings.Production.Template))
                return "Use square overlay artwork.\r\nFrame dimensions follow each layer's tile size.";
            int open = plan.FrameOpening;
            int edge = ReelPlan.FrameEdge(open);
            if (settings.Production.Template == "Double filmstrip")
            {
                var layout = ReelLayout.For(settings);
                float upperScale = Math.Max(1, settings.Height * layout.Upper.Height / 100f) / plan.Opening;
                return String.Format("Lower: {0} px opening, {1} px artwork\r\nUpper: {2} px opening, {3} px artwork",
                    open, open + 2 * edge, Math.Round(open * upperScale), Math.Round((open + 2 * edge) * upperScale));
            }
            return String.Format("Transparent opening: {0} x {0} px\r\nArtwork: {1} x {1} px", open, open + 2 * edge) +
                (open < plan.Opening ? String.Format("\r\nTo show the whole GIF: {0} x {0} px", plan.Opening) : "");
        }

        private async Task<bool> PrepareClips(ReelSettings next, int request)
        {
            string[] paths = next.Production.Media;
            if (paths == null || paths.Length == 0) throw new InvalidOperationException("Choose one or more clips in Production settings.");
            string first = MediaKey(paths[0]);
            if ((next.Production.SourceSize || next.Production.Template == "Grid") && next.SocialPreset == null)
            {
                if (first != sourceKey)
                {
                    cachedSource = ReelMedia.Probe(ffmpeg, paths[0], CancellationToken.None);
                    sourceKey = first;
                }
                if (cachedSource.Width < 2 || cachedSource.Height < 2) throw new InvalidOperationException("The first clip has no video stream.");
                next.OutputWidth = cachedSource.Width;
                next.Height = cachedSource.Height;
            }
            string key = next.Fps + "|" + String.Join("|", paths.Select(MediaKey));
            if (key == clipKey)
            {
                next.ClipFrames = cachedClips;
                return true;
            }
            string directory = Path.Combine(mediaRoot, "clips-" + request);
            var token = new CancellationTokenSource();
            preparation = token;
            timing.Text = "Decoding source clips...";
            bool keep = false;
            try
            {
                var files = await Task.Run(() => paths.Select((path, i) => IsStillOrGif(path) ? null :
                    ReelMedia.PrepareClip(ffmpeg, path, next.Fps, Path.Combine(directory, i.ToString()), token.Token)).ToArray());
                if (request != generation || closing) return false;
                next.ClipFrames = cachedClips = files;
                clipKey = key;
                clipDirectory = directory;
                keep = true;
                return true;
            }
            finally
            {
                if (!keep) RemoveCache(directory);
                preparation = null;
                token.Dispose();
                if (closing) BeginInvoke(new Action(Close));
            }
        }

        private void PrepareAudio(ReelSettings next)
        {
            string path = next.Production.AudioPath;
            if (String.IsNullOrEmpty(path)) return;
            string key = MediaKey(path);
            if (key != audioKey)
            {
                cachedAudio = ReelMedia.Probe(ffmpeg, path, CancellationToken.None);
                audioKey = key;
            }
            if (!cachedAudio.HasAudio || cachedAudio.Seconds <= 0) throw new InvalidOperationException("Could not read the selected audio track duration.");
            double frames = cachedAudio.Seconds * next.Fps;
            next.AudioFrames = Math.Max(1, (long)(next.Production.AudioTiming == "Use full audio" ?
                Math.Ceiling(frames - .000001) : Math.Round(frames, MidpointRounding.AwayFromZero)));
        }

        private async void Rebuild()
        {
            if (exporting || closing) return;
            if (preparation != null)
            {
                ++generation;
                preparation.Cancel();
                refresh.Start();
                return;
            }
            int request = ++generation;
            try
            {
                var next = ReadSettings();
                PrepareAudio(next);
                if (activeTemplate == "Grid")
                {
                    if (!await PrepareSelectedGrid(request)) return;
                    next.Production.Media = new[] { gridSnapshot };
                    next.Production.Transition = "Cut";
                    next.Production.Resize = "Fit";
                    next.BackgroundMode = "Transparent";
                }
                if (ReelPlan.IsClipTemplate(activeTemplate) && !await PrepareClips(next, request)) return;
                string[] files = null;
                bool video = next.BackgroundMode == "Video / Animation" &&
                    !String.IsNullOrEmpty(next.BackgroundPath) &&
                    !String.Equals(Path.GetExtension(next.BackgroundPath), ".gif", StringComparison.OrdinalIgnoreCase);
                if (video)
                {
                    string key = MediaKey(next.BackgroundPath) + "|" + next.Fps + "|" + next.Width + "|" + next.Height;
                    if (key != decodedKey)
                    {
                        string directory = Path.Combine(mediaRoot, "background-" + request);
                        var token = new CancellationTokenSource();
                        preparation = token;
                        timing.Text = "Preparing the background video...";
                        try
                        {
                            files = await Task.Run(() => ReelMedia.PrepareVideo(ffmpeg, next, directory, token.Token));
                            if (request != generation || closing) { RemoveCache(directory); return; }
                            decodedFrames = files;
                            decodedKey = key;
                        }
                        catch
                        {
                            RemoveCache(directory);
                            throw;
                        }
                        finally
                        {
                            preparation = null;
                            token.Dispose();
                            if (closing) BeginInvoke(new Action(Close));
                        }
                    }
                    else files = decodedFrames;
                }
                var replacement = new ReelPlan(next, inputs, files, false);
                if (plan != null) plan.Dispose();
                plan = replacement;
                settings = next;
                stillPreviewKey = null;
                viewer.Aspect = (double)next.Width / next.Height;
                if (Directory.Exists(mediaRoot))
                    foreach (string directory in Directory.GetDirectories(mediaRoot))
                    {
                        if (directory == clipDirectory || (decodedFrames != null && decodedFrames.Length > 0 &&
                            directory == Path.GetDirectoryName(decodedFrames[0]))) continue;
                        RemoveCache(directory);
                    }
                opening.Text = FrameGuide(next, plan);
                var openingRows = (TableLayoutPanel)opening.Parent;
                openingRows.RowStyles[openingRows.GetRow(opening)].Height = opening.Text.Length == 0 ? 0 :
                    opening.Font.Height * opening.Text.Split('\n').Length + opening.Margin.Vertical;
                FitOptionsBox(openingRows);
                timing.Text = "Export duration: " + ReelMedia.TimeText(plan.FrameCount, next.Fps) +
                    (ReelPlan.IsClipTemplate(activeTemplate) ? "   |   " + next.Production.Media.Length + " clips" :
                    ReelPlan.IsCustomTemplate(activeTemplate) ?
                        "   |   Revolution: " + ReelMedia.TimeText(plan.RevolutionFrames,next.Fps) :
                        "   |   Strip pass: " + ReelMedia.TimeText(plan.StripFrames, next.Fps)) +
                    "   |   " + next.Width + " x " + next.Height + "   |   " + next.Fps + " FPS";
                if (next.SocialPreset != null) timing.Text += "\r\n" + next.SocialPreset.Name;
                if (next.Duration == "Perfect loop" && !String.IsNullOrEmpty(next.Production.PerfectLoopLayer))
                    timing.Text += "\r\nLoop follows one layer. Other layers may cut at the loop point.";
                if (next.Duration != "Seconds" && next.CloneFrames > 0) timing.Text += "\r\nLast frame held for " + next.CloneFrames + " extra frames.";
                clock.Restart();
                viewer.Invalidate();
                export.Enabled = true;
                recommended.Enabled = speedIdeas.Enabled = !ReelPlan.IsClipTemplate(activeTemplate);
            }
            catch (OperationCanceledException) { }
            catch (Exception ex)
            {
                if (closing) return;
                if (plan != null) { plan.Dispose(); plan = null; }
                timing.Text = ex.Message;
                viewer.Invalidate();
            }
        }

        private long CurrentFrame()
        {
            long elapsed = settings == null ? 0 : (long)(clock.Elapsed.TotalSeconds * settings.Fps);
            if (plan != null && plan.FrameCount > 0 && plan.FrameCount <= Int64.MaxValue) return elapsed % (long)plan.FrameCount;
            return elapsed;
        }


        private async void StartExport()
        {
            if (plan == null || exporting || !export.Enabled) return;
            var snapshot = settings.Copy();
            if (snapshot.SocialPreset != null && snapshot.SocialPreset.Name == "Instagram Reels (publishing API)" && plan.FrameCount < snapshot.Fps * 3)
            {
                MessageBox.Show(this, "Instagram's Reel publishing API requires at least three seconds. Increase Seconds or the number of revolutions.");
                return;
            }
            int cap = snapshot.SocialPreset == null ? 0 : snapshot.SocialPreset.Seconds(snapshot.Production.Premium);
            if (cap > 0 && plan.FrameCount > (BigInteger)cap * snapshot.Fps)
            {
                int clones = snapshot.CloneFrames;
                long shorter = ReelPlan.IsClipTemplate(activeTemplate) || snapshot.Production.AudioTiming == "Use full audio" ?
                    0 : ReelSuggestions.SinglePass(plan, (long)cap * snapshot.Fps - clones);
                if (shorter > 0 && MessageBox.Show(this, "This reel exceeds the platform limit. Apply a shorter single-revolution loop of " +
                    ReelMedia.TimeText(shorter + clones, snapshot.Fps) + "?", "Platform length",
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes)
                {
                    speedMode.SelectedItem = "Seconds per revolution";
                    SetNumber(revolutionSeconds, Math.Round((decimal)shorter / snapshot.Fps, 3));
                    duration.SelectedItem = "Perfect loop";
                    Schedule();
                    return;
                }
                if (MessageBox.Show(this, "Cut the exported video to " + cap + " seconds? The cut may break the loop.",
                    "Platform length", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                snapshot.ExportLimit = (long)cap * snapshot.Fps;
            }
            if (plan.FrameCount > Int64.MaxValue)
            {
                MessageBox.Show(this, "This loop exceeds the maximum export frame count. Choose Full revolutions or Seconds.",
                    "Demo Reels", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            if (snapshot.ExportLimit == 0 && (settings.Duration == "Perfect loop" ||
                settings.Production.AudioTiming == "Perfect audio and video loop") && plan.FrameCount > (BigInteger)warnSeconds * settings.Fps)
            {
                string note = ReelMedia.Recommend(plan, settings.Fps, warnSeconds);
                string message = "This perfect loop will run for " + ReelMedia.TimeText(plan.FrameCount, settings.Fps) + ".";
                if (note.Length > 0) message += Environment.NewLine + Environment.NewLine + note;
                message += Environment.NewLine + Environment.NewLine + "Continue exporting?";
                if (MessageBox.Show(this, message, "Long perfect loop", MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            }
            string filename;
            using (var dialog = new SaveFileDialog { InitialDirectory = outputDirectory, FileName = "demo-reel",
                DefaultExt = settings.Format == "WebM" ? "webm" : "mp4", OverwritePrompt = false,
                Filter = settings.Format == "WebM" ? "WebM video (*.webm)|*.webm" : "MP4 video (*.mp4)|*.mp4" })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                filename = Path.ChangeExtension(dialog.FileName, dialog.DefaultExt);
            }
            bool overwrite = File.Exists(filename);
            if (overwrite && MessageBox.Show(this, "Replace this file?\r\n\r\n" + filename, "Confirm overwrite",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            if (inputs.Any(item => String.Equals(item.Path, filename, StringComparison.OrdinalIgnoreCase)) ||
                (settings.BackgroundMode != "Color" && settings.BackgroundMode != "Transparent" &&
                    String.Equals(settings.BackgroundPath, filename, StringComparison.OrdinalIgnoreCase)) ||
                (snapshot.Production.Media ?? new string[0]).Contains(filename, StringComparer.OrdinalIgnoreCase) ||
                String.Equals(snapshot.Production.AudioPath, filename, StringComparison.OrdinalIgnoreCase))
            {
                MessageBox.Show(this, "Choose an output path different from the source files.", "Demo Reels",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            var files = ActiveDecodedFrames(snapshot);
            exporting = true;
            export.Enabled = false;
            cancel.Visible = true;
            progress.Visible = true;
            progress.Value = 0;
            status.Text = "Starting export...";
            var timer = Stopwatch.StartNew();
            var token = new CancellationTokenSource();
            exportCancellation = token;
            try
            {
                var report = new Progress<Tuple<long, long>>(p =>
                {
                    if (!exporting || IsDisposed) return;
                    progress.Value = Math.Min(1000, (int)(1000.0 * p.Item1 / p.Item2));
                    double eta = timer.Elapsed.TotalSeconds * (p.Item2 - p.Item1) / p.Item1;
                    status.Text = p.Item1 == p.Item2 ? "Finalizing video..." :
                        String.Format("{0:0}% | About {1} remaining", p.Item1 * 100.0 / p.Item2,
                            ReelMedia.TimeText((long)Math.Ceiling(eta), 1));
                });
                await Task.Run(() => ReelMedia.Export(ffmpeg, snapshot, inputs, files, filename, overwrite, token.Token,
                    (done, total) => ((IProgress<Tuple<long, long>>)report).Report(Tuple.Create(done, total))));
                status.Text = "Export complete.";
                tooltips.SetToolTip(status, filename);

            }
            catch (OperationCanceledException) { status.Text = "Export canceled."; }
            catch (Exception ex)
            {
                status.Text = "Export failed.";
                if (!closing) MessageBox.Show(this, ex.Message, "Demo Reel export failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                exporting = false;
                exportCancellation = null;
                token.Dispose();
                progress.Visible = false;
                cancel.Visible = false;
                if (closing) Close();
                else Schedule();
            }
        }
    }
}
'@
        Add-Type -TypeDefinition $reelSource -ReferencedAssemblies 'System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll','System.Numerics.dll','System.Web.Extensions.dll'
    }
    $reelNames = @($names | ForEach-Object {
        $split = Get-GridInputParts $_
        if ($split) { $split.Source } else { $_ }
    } | Select-Object -Unique)
    $reelInputs = [AnimationTools.ReelInput[]]@(foreach ($name in $reelNames) {
        $path = Join-Path $folder $name
        $file = [IO.FileInfo]$path
        $info = Get-GridPaletteInfo $file
        $custom = Get-GifBackground $folder $name
        $fill = if ($custom.Enabled) { [string]$custom.Hex } else { '' }
        [AnimationTools.ReelInput]::new($path,[int[]]$info.Timing.Delays,$forceNumerator,$forceDenominator,$fill)
    })
    $directory = [IO.Path]::GetDirectoryName($target)
    if (![IO.Directory]::Exists($directory)) { $directory = $scriptDir }
    [string[]]$reelGridArguments = @()
    $reelGridError = ''
    try {
        Refresh-GridImages
        if ($previewCache.Batches.Count) {
            $selectedBatch = $previewCache.Batches[$previewCache.Selected]
            $options = if ($individualGif.Checked) { $selectedBatch.Options } else { $batchSession.Shared }
            $match = if (!$individualGif.Checked -and $grid.Extension -eq '.gif') { $batchSession.SharedMatch }
            $placeholder = '__GRID_REEL_TARGET__'
            $reelGridArguments = @(Get-Arguments $grid $previewCache.Folder $placeholder $placeholder $selectedBatch.Names $options $match -gridSlots $selectedBatch.Slots)
        }
    } catch { $reelGridError = $_.Exception.GetBaseException().Message }
    $script:demoReelWindow = [AnimationTools.ReelWindow]::new($appVersion,$ffmpeg,$directory,$reelInputs,(2*$padding),
        $startupSettings.reel_loop_warning_seconds,$startupSettings.reel_fps,$startupSettings.reel_height,
        $startupSettings.reel_format,$startupSettings.reel_speed_mode,$startupSettings.reel_speed_value,
        $startupSettings.reel_speed_slider,$startupSettings.reel_duration,$startupSettings.reel_strip_passes,
        $startupSettings.reel_seconds,$startupSettings.reel_background_color,$startupSettings.reel_frame_color,
        $startupSettings.reel_show_frame,$startupSettings.reel_frame_scale,$startupSettings.reel_glow_enabled,
        $startupSettings.reel_glow_style,$startupSettings.reel_glow_color,$startupSettings.reel_glow_intensity,$startupSettings.reel_glow_radius_px,
        $startupSettings.reel_clone_last_frame,$startupSettings.reel_clone_frames,
        $startupSettings.reel_video_filter,$startupSettings.reel_video_filter_strength,$startupSettings.reel_crt_transparent_border,
        $startupSettings.reel_filter_chain,$startupSettings.reel_production,(Join-Path $scriptDir 'env.yaml'),
        $reelGridArguments,$grid.Extension,$reelGridError)
    Update-ReelGridThumbnail
    $script:demoReelWindow.Show($form)
}

function Update-ReelGridThumbnail {
    if (!$script:demoReelWindow -or $script:demoReelWindow.IsDisposed) { return }
    $settings = $grid.Settings
    try {
        $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
        $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
        $size = Get-Integer $settings.Size 'Image size (px)' 1 32767
        $pad = Get-Integer $settings.Padding 'Padding (px)' 0 16383
        $layout = Get-GridTileLayout $settings $columns $rows
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        $script:demoReelWindow.SetGridThumbnail($columns, $rows, $size, $pad, (Get-GridOuterExtra $settings $pad),
            [long[]]@($layout.Blocked | Where-Object { $null -ne $_ }),
            [long[]]@($batch.Slots | Where-Object { $null -ne $_ }))
    } catch { }
}


function Save-AnimationSettings([string]$path,[string]$contents,[bool]$backup) {
    $stage = $path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($stage,$contents)
        if ([IO.File]::Exists($path)) {
            if ($backup) { [IO.File]::Replace($stage,$path,($path + '.' + [DateTime]::Now.ToString('yyyyMMdd-HHmmssfff') + '.bak')) }
            else { [IO.File]::Replace($stage,$path,[NullString]::Value) }
        } else { [IO.File]::Move($stage,$path) }
    } finally { [IO.File]::Delete($stage) }
}

function Merge-AnimationSettings([string]$contents,[string]$filename) {
    $defaults = Get-EmbeddedSettings
    $old = Read-StartupYaml $contents $filename $null
    if ($old.meta.version.Value -eq $appVersion) { return $contents }
    if ($old.meta.version -and [version]$old.meta.version.Value -gt [version]$appVersion) {
        throw 'env.yaml belongs to a newer version of Animation Tools.'
    }
    $defaultRows = [ordered]@{}
    $section = ''
    foreach ($line in ($defaults -split '\r?\n')) {
        if ($line -match '^([a-z_]\w*):') { $section = $Matches[1]; $defaultRows[$section] = [ordered]@{} }
        if ($line -match '^  ([a-z_]\w*):') { $defaultRows[$section][$Matches[1]] = $line }
    }
    $result = [Collections.Generic.List[string]]::new()
    $seen = @{}
    $section = ''
    $date = [DateTime]::Now.ToString('yyyy-MM-dd')
    # A sentinel flushes the last section before we add any missing sections.
    foreach ($line in @(($contents.TrimEnd() -split '\r?\n') + '#-end-of-settings-#')) {
        if ($line -match '^([a-z_]\w*):' -or $line -eq '#-end-of-settings-#') {
            if ($defaultRows.Contains($section)) {
                foreach ($entry in $defaultRows[$section].GetEnumerator()) {
                    if (!$seen[$section].ContainsKey($entry.Key)) { $result.Add($entry.Value) }
                }
            }
            if ($line -eq '#-end-of-settings-#') { break }
            $section = $Matches[1]
            $seen[$section] = @{}
            if (!$defaultRows.Contains($section)) {
                $result.Add("# Retired $date - section is no longer used.")
                $result.Add("# $line")
            } else { $result.Add($line) }
            continue
        }
        if ($line -match '^  ([a-z_]\w*):') {
            $key = $Matches[1]
            $seen[$section][$key] = $true
            if ($section -eq 'meta' -and $key -eq 'version') { $result.Add($defaultRows.meta.version); continue }
            if ($section -ne 'demo_reel_profiles' -and (!$defaultRows.Contains($section) -or !$defaultRows[$section].Contains($key))) {
                $result.Add("# Retired $date - setting is no longer used.")
                $result.Add("# $line")
                continue
            }
        }
        $result.Add($line)
    }
    foreach ($name in $defaultRows.Keys) {
        if ($seen.ContainsKey($name)) { continue }
        $result.Add('')
        $result.Add(($name + ':'))
        foreach ($row in $defaultRows[$name].Values) { $result.Add($row) }
    }
    return ($result -join [Environment]::NewLine) + [Environment]::NewLine
}

function Initialize-AnimationSettings {
    $filename = Join-Path $scriptDir 'env.yaml'
    $defaults = Get-EmbeddedSettings
    if ($env:ANIM_GUI_DEFAULTS -eq '1') { $script:startupConfig = $defaults; return $true }
    try {
        $contents = if ([IO.File]::Exists($filename)) { [IO.File]::ReadAllText($filename) } else { '' }
        if ([IO.File]::Exists($filename) -and !$contents.Trim()) { throw 'env.yaml is empty.' }
        $updated = if ($contents) { Merge-AnimationSettings $contents $filename } else { $defaults + [Environment]::NewLine }
        foreach ($tool in 'frames','telegram','gif','grid') { $null = Get-StartupSettings $tool $updated }
        if ($updated -cne $contents) { Save-AnimationSettings $filename $updated $false }
        $script:startupConfig = $updated
        return $true
    } catch {
        $dialog = New-Object Windows.Forms.Form
        $dialog.Text = 'Animation Tools settings'
        $dialog.ClientSize = [Drawing.Size]::new(560,174)
        $dialog.StartPosition = 'CenterScreen'
        $dialog.ShowIcon = $false
        $dialog.FormBorderStyle = 'FixedDialog'
        $dialog.MaximizeBox = $false
        $dialog.Padding = '12,12,12,8'
        $notice = New-Object Windows.Forms.Label
        $notice.Text = $_.Exception.Message + [Environment]::NewLine +
            'A fresh file replaces env.yaml and backs up the old one. Defaults for this session leave the file intact.'
        $notice.Dock = 'Fill'
        $actions = New-Object Windows.Forms.FlowLayoutPanel
        $actions.Dock = 'Bottom'; $actions.Height = 36
        foreach ($item in @(@('Create fresh file','Yes'),@('Use defaults this session','Ignore'),@('Abort','Cancel'))) {
            $button = New-Object Windows.Forms.Button
            $button.Text = $item[0]; $button.DialogResult = $item[1]; $button.AutoSize = $true
            $actions.Controls.Add($button)
        }
        $dialog.Controls.Add($notice); $dialog.Controls.Add($actions)
        try { $choice = $dialog.ShowDialog() } finally { $dialog.Dispose() }
        if ($choice -notin 'Yes','Ignore') { return $false }
        if ($choice -eq 'Yes') { Save-AnimationSettings $filename ($defaults + [Environment]::NewLine) $true }
        else { $env:ANIM_GUI_DEFAULTS = '1' }
        $script:startupConfig = $defaults
        return $true
    }
}

function Copy-FFmpegDownloadStream($source,$output,[long]$total,[Diagnostics.Stopwatch]$clock) {
    $buffer = [byte[]]::new(131072)
    $received = 0L
    $updated = -200
    while (($length = $source.Read($buffer,0,$buffer.Length)) -gt 0) {
        $output.Write($buffer,0,$length)
        $received += $length
        if ($clock.ElapsedMilliseconds - $updated -lt 200 -and $received -lt $total) { continue }
        $updated = $clock.ElapsedMilliseconds
        $speed = $received / [Math]::Max(.01,$clock.Elapsed.TotalSeconds)
        $remaining = [Math]::Max(0,$total-$received)
        $percent = [int][Math]::Min(100,[Math]::Floor(100.0*$received/$total))
        $detail = '{0:N1} / {1:N1} MB ({2}%) | {3:N1} MB left | {4:N2} MB/s' -f ($received/1e6),($total/1e6),$percent,($remaining/1e6),($speed/1e6)
        Write-Progress -Activity 'FFmpeg setup' -Status $detail -CurrentOperation 'Downloading FFmpeg Essentials (average speed)' -PercentComplete $percent -SecondsRemaining ([int][Math]::Min([int]::MaxValue,[Math]::Ceiling($remaining/$speed)))
    }
    if ($received -ne $total) { throw "The download stopped after $received of $total bytes." }
}

function Save-FFmpegDownload([string]$url,[string]$path,[long]$expectedSize) {
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create($url)
    $request.Timeout = 20000
    $request.ReadWriteTimeout = 20000
    $request.UserAgent = 'Animation Tools'
    Write-Progress -Activity 'FFmpeg setup' -Status 'Connecting to the download server'
    $response = $request.GetResponse()
    try {
        $total = if ($response.ContentLength -gt 0) { $response.ContentLength } else { $expectedSize }
        $source = $response.GetResponseStream()
        try {
            $output = [IO.File]::Create($path)
            try { Copy-FFmpegDownloadStream $source $output $total ([Diagnostics.Stopwatch]::StartNew()) }
            finally { $output.Dispose() }
        } finally { $source.Dispose() }
    } finally { $response.Dispose() }
}

function Initialize-AnimationFFmpeg {
    if ([IO.File]::Exists($ffmpeg)) { return }
    $sourcePage = 'https://www.gyan.dev/ffmpeg/builds/'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $tar = Get-Command tar.exe -CommandType Application -ErrorAction SilentlyContinue
    $archive = if ($tar) { 'ffmpeg-release-essentials.7z' } else { 'ffmpeg-release-essentials.zip' }
    $url = $sourcePage + $archive
    $stage = Join-Path $scriptDir ('.ffmpeg-' + [Guid]::NewGuid().ToString('N'))
    try {
        $head = Invoke-WebRequest -Uri $url -UseBasicParsing -Method Head -TimeoutSec 12
        $bytes = 0L
        if (![long]::TryParse([string]$head.Headers['Content-Length'],[ref]$bytes) -or $bytes -le 0) {
            throw 'The provider did not report the archive size.'
        }
        $size = '{0:N1} MB ({1:N0} bytes)' -f ($bytes/1000000),$bytes
        $message = "Download current FFmpeg Essentials ($size)?$([Environment]::NewLine)$url$([Environment]::NewLine)Only ffmpeg.exe is kept beside the batch file."
        if ([Windows.Forms.MessageBox]::Show($message,'FFmpeg download','YesNo','Question','Button2') -ne 'Yes') { return }
        [void][IO.Directory]::CreateDirectory($stage)
        $local = Join-Path $stage $archive
        try {
            Save-FFmpegDownload $url $local $bytes
            Write-Progress -Activity 'FFmpeg setup' -Status 'Verifying the SHA-256 checksum'
            $sum = (Invoke-WebRequest -Uri ($url + '.sha256') -UseBasicParsing -TimeoutSec 20).Content
            if ($sum -is [byte[]]) { $sum = [Text.Encoding]::ASCII.GetString($sum) }
            if ($sum -notmatch '\b[a-fA-F0-9]{64}\b' -or (Get-FileHash -LiteralPath $local).Hash -ne $Matches[0]) {
                throw 'The FFmpeg archive did not match the provider checksum.'
            }
            Write-Progress -Activity 'FFmpeg setup' -Status 'Extracting ffmpeg.exe'
            $exe = Join-Path $stage 'ffmpeg.exe'
            if ($tar) {
                $entry = @(& $tar.Source -tf $local | Where-Object { $_ -match '^[a-zA-Z0-9_.-]+/bin/ffmpeg\.exe$' }) | Select-Object -First 1
                if (!$entry -or $LASTEXITCODE) { throw 'Windows could not read the FFmpeg archive.' }
                & $tar.Source -xf $local -C $stage --strip-components 2 $entry
                if ($LASTEXITCODE) { throw 'Windows could not extract ffmpeg.exe.' }
            } else {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $zip = [IO.Compression.ZipFile]::OpenRead($local)
                try {
                    $entry = $zip.Entries | Where-Object FullName -Match '^[a-zA-Z0-9_.-]+/bin/ffmpeg\.exe$' | Select-Object -First 1
                    if (!$entry) { throw 'ffmpeg.exe was not present in the archive.' }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$exe)
                } finally { $zip.Dispose() }
            }
            if (![IO.File]::Exists($ffmpeg)) { [IO.File]::Move($exe,$ffmpeg) }
            Write-Host 'FFmpeg is ready.'
        } finally {
            Write-Progress -Activity 'FFmpeg setup' -Completed
            if ([IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage,$true) }
        }
    } catch {
        $message = $_.Exception.Message + [Environment]::NewLine +
            "Download FFmpeg from $sourcePage and place ffmpeg.exe beside animation_tools.bat. Open the download page?"
        if ([Windows.Forms.MessageBox]::Show($message,'FFmpeg unavailable','YesNo','Information') -eq 'Yes') {
            Start-Process $sourcePage
        }
    }
}

function Show-AnimationHome {
    $launcherForm = New-Object Windows.Forms.Form
    $launcherForm.Text = $appTitle
    $launcherForm.Font = New-Object Drawing.Font('Segoe UI', 10)
    $launcherForm.AutoScaleMode = 'Font'
    $launcherForm.StartPosition = 'CenterScreen'
    $launcherForm.ShowIcon = $false
    $launcherForm.ClientSize = New-Object Drawing.Size(690, 375)
    $launcherForm.MinimumSize = New-Object Drawing.Size(580, 380)
    $launcherForm.BackColor = [Drawing.Color]::FromArgb(242, 246, 251)

    $header = New-Object Windows.Forms.Label
    $header.Text = 'Animation Tools'
    $header.Font = New-Object Drawing.Font('Segoe UI', 24, [Drawing.FontStyle]::Bold)
    $header.ForeColor = [Drawing.Color]::FromArgb(24, 43, 66)
    $header.Dock = 'Top'
    $header.Height = 71
    $header.Padding = '23,14,0,0'
    $header.TextAlign = 'MiddleLeft'

    $footer = New-Object Windows.Forms.Label
    $footer.Dock = 'Bottom'
    $footer.Height = 40
    $footer.Padding = '24,4,24,0'
    $footer.AutoEllipsis = $true
    $footer.Text = if ($env:ANIM_GUI_DROP) {
        'Selected input: ' + [IO.Path]::GetFileName($env:ANIM_GUI_DROP.TrimEnd('\'))
    } else { 'Choose a tool, or drop a file or folder onto its button.' }

    $cards = New-Object Windows.Forms.TableLayoutPanel
    $cards.Dock = 'Fill'
    $cards.Padding = '17,3,17,5'
    $cards.ColumnCount = 2
    $cards.RowCount = 2
    foreach ($index in 0,1) {
        [void]$cards.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 50)))
        [void]$cards.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 50)))
    }

    $items = @(
        @{ Mode = 'frames'; Title = 'Animation to PNG frames'; Detail = 'Export individual images'; Color = [Drawing.Color]::FromArgb(30, 78, 126) }
        @{ Mode = 'telegram'; Title = 'PNG sequence to MP4'; Detail = 'Turn numbered images into a video'; Color = [Drawing.Color]::FromArgb(52, 75, 120) }
        @{ Mode = 'gif'; Title = 'GIF to MP4'; Detail = 'Convert a single animated GIF'; Color = [Drawing.Color]::FromArgb(28, 99, 102) }
        @{ Mode = 'grid'; Title = 'GIF Grid'; Detail = 'Combine GIFs, PNGs and JPEGs in an animated grid'; Color = [Drawing.Color]::FromArgb(57, 78, 108) }
    )
    $launch = (Get-Command Open-ToolWindow).ScriptBlock
    $initialSource = [string]$env:ANIM_GUI_DROP
    for ($index = 0; $index -lt $items.Count; $index++) {
        $item = $items[$index]
        $mode = $item.Mode
        $card = New-Object Windows.Forms.Button
        $card.Text = $item.Title + [Environment]::NewLine + $item.Detail
        $card.AccessibleName = $item.Title
        $card.AccessibleDescription = $item.Detail
        $card.Font = New-Object Drawing.Font('Segoe UI', 11, [Drawing.FontStyle]::Bold)
        $card.Dock = 'Fill'
        $card.Margin = '7,7,7,7'
        $card.Padding = '15,0,10,0'
        $card.TextAlign = 'MiddleLeft'
        $card.FlatStyle = 'Flat'
        $card.FlatAppearance.BorderSize = 1
        $card.FlatAppearance.BorderColor = $item.Color
        $card.FlatAppearance.MouseOverBackColor = [Windows.Forms.ControlPaint]::Light($item.Color, 0.12)
        $card.BackColor = $item.Color
        $card.ForeColor = [Drawing.Color]::White
        $card.Cursor = [Windows.Forms.Cursors]::Hand
        $card.UseVisualStyleBackColor = $false
        $card.Add_Click({ & $launch $mode $initialSource $launcherForm }.GetNewClosure())
        Set-Drop $card { param($source) & $launch $mode $source $launcherForm }.GetNewClosure()
        $cards.Controls.Add($card, ($index % 2), [int][Math]::Floor($index / 2))
    }

    $launcherForm.Controls.Add($cards)
    $launcherForm.Controls.Add($footer)
    $launcherForm.Controls.Add($header)
    try { [void]$launcherForm.ShowDialog() }
    finally { $launcherForm.Dispose() }
}

$mode = $env:ANIM_GUI_MODE
if (!(Initialize-AnimationSettings)) { return }
if ($mode -notin 'frames','telegram','gif','grid') {
    Initialize-AnimationFFmpeg
    Show-AnimationHome
    return
}

$startupSettings = Get-StartupSettings $mode

$form = New-Object Windows.Forms.Form
$form.Text = 'FFmpeg Animation Tools'
$form.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.AutoScaleMode = 'Font'
$form.StartPosition = 'CenterScreen'
$form.ShowIcon = $false
$validationTip = New-Object Windows.Forms.ToolTip
$form.ClientSize = if ($mode -eq 'grid') {
    $desktop = [Windows.Forms.Screen]::FromControl($form).WorkingArea
    [Drawing.Size]::new([Math]::Min(1400,$desktop.Width - 24),[Math]::Min(820,$desktop.Height - 64))
}
    elseif ($mode -eq 'telegram') { New-Object Drawing.Size(750, 245) }
    else { New-Object Drawing.Size(690, 205) }
$form.BackColor = [Drawing.SystemColors]::Control
$form.MinimumSize = if ($mode -eq 'grid') { New-Object Drawing.Size(760, 400) }
    else { New-Object Drawing.Size(500, 210) }

$container = New-Object Windows.Forms.TableLayoutPanel
$container.Dock = 'Fill'
$container.AutoScroll = $mode -ne 'telegram'
$container.ColumnCount = 1
$container.RowCount = 1
$container.Padding = '8,6,8,2'
[void]$container.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
$status = New-Object Windows.Forms.Label
$status.Dock = 'Bottom'
$status.Height = 29
$status.Padding = '12,2,12,0'
$status.AutoEllipsis = $true
$status.Text = 'Drop a file or folder into the input field, or enter its path.'
if ($mode -eq 'grid') {
    $gridViewport = New-Object Windows.Forms.Panel
    $gridViewport.Dock = 'Fill'
    $gridViewport.AutoScroll = $true
    $container.Dock = 'None'
    $container.AutoScroll = $false
    $gridViewport.Controls.Add($container)
    $workspaceSplit = New-Object Windows.Forms.SplitContainer
    $workspaceSplit.Size = $form.ClientSize
    $workspaceSplit.Dock = 'Fill'
    $workspaceSplit.SplitterWidth = 1
    $workspaceSplit.FixedPanel = 'Panel1'
    $workspaceSplit.IsSplitterFixed = $true
    $workspaceSplit.TabStop = $false
    $workspaceSplit.SplitterDistance = [int]($form.ClientSize.Width * 0.56)
    $workspaceSplit.Panel1MinSize = 0
    $workspaceSplit.Panel2MinSize = 350
    $workspaceSplit.Panel1.Controls.Add($gridViewport)
    $workspaceSplit.Panel2.Padding = '0,6,8,2'
    $form.Controls.Add($workspaceSplit)
} else {
    $form.Controls.Add($container)
}
$form.Controls.Add($status)

if ($mode -eq 'telegram') {
    $telegram = New-Panel 'PNG sequence to MP4' 'telegram' 'First PNG' '.mp4'
    Add-Color $telegram
    Add-Setting $telegram 'Size' 'Output size (px)' $startupSettings.output_size_px 48
    Add-Setting $telegram 'Padding' 'Padding (%)' $startupSettings.padding_percent 38
    Add-Setting $telegram 'Fps' 'FPS' $startupSettings.fps 38
    Add-Clone $telegram
    Add-VideoCodec $telegram
    $activePanel = $telegram
}

if ($mode -eq 'gif') {
    $gif = New-Panel 'GIF to MP4' 'gif' 'GIF file' '.mp4'
    Add-Color $gif
    Add-Clone $gif
    Add-VideoCodec $gif
    $activePanel = $gif
}

if ($mode -eq 'frames') {
    $frames = New-Panel 'Animation to PNG frames' 'frames' 'Input file' '.png'
    $hint = New-Object Windows.Forms.Label
    $hint.AutoSize = $true
    $hint.Margin = '3,7,0,0'
    $hint.Text = 'Output filenames end in _0001.png, _0002.png, and so on.'
    $frames.Options.Controls.Add($hint)
    $activePanel = $frames
}

if ($mode -eq 'grid') {
    $gridExtension = '.' + $startupSettings.output_format.ToLowerInvariant()
    $grid = New-Panel 'GIF Grid' 'grid' 'Input folder' $gridExtension
    Add-Color $grid
    $paletteButton = New-Object Windows.Forms.Button
    $paletteButton.Text = 'Palette...'; $paletteButton.Size = [Drawing.Size]::new(68,25); $paletteButton.Margin = '3,0,0,0'
    $grid.Settings.Color.Parent.Controls.Add($paletteButton)
    $paletteButton.Add_Click({
        try {
            $groups = if ($individualGif.Checked) { $previewCache.Batches[$previewCache.Selected] } else { $previewCache.Batches }
            $shared = if (@($groups).Count -gt 1) { ,@(Get-PaletteEntries $previewCache.Folder $groups) }
            $value = Select-PaletteColor $form @(Get-PaletteEntries $previewCache.Folder $groups $true) $shared $(if ($grid.Extension -eq '.gif') {
                if ($grid.Settings.GifColorLimit.SelectedIndex -eq 0) { $paletteMatch.Colors }
                else { [int]$grid.Settings.GifColorLimit.SelectedItem }
            } else { 0 })
            if ($value) { $grid.Settings.Color.Text = $value }
        } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Background color') }
    })

    Add-Setting $grid 'Fps' 'Source FPS' $startupSettings.fps 100
    $detect = New-Object Windows.Forms.CheckBox
    $detect.Text = 'From GIFs'; $detect.AutoSize = $true; $detect.Checked = $startupSettings.detect_source_fps
    $validationTip.SetToolTip($detect,'Combine the detected frame rates while preserving each GIF playback speed.')
    $grid.Settings.Detect = $detect
    $grid.Settings.Fps.Parent.Controls.Add($detect)
    $grid.Settings.Fps.Enabled = !$detect.Checked
    $detect.Add_CheckedChanged({
        $field = $grid.Settings.Fps
        if (!$detect.Checked) {
            $field.Text = ($field.Text -split ';',2)[0].Trim()
            $validationTip.SetToolTip($field,'Enter a rate such as 12 or 10/3.')
        }
        $field.Enabled = !$detect.Checked
        Refresh-GridImages
    })
    Add-Clone $grid

    $formatLabel = New-Object Windows.Forms.Label
    $formatLabel.Text = 'Output format'
    $formatRow = New-OptionCell $grid.Options $formatLabel
    foreach ($extension in '.mp4', '.gif', '.webm') {
        $formatButton = New-Object Windows.Forms.RadioButton
        $formatButton.Text = $extension.TrimStart('.').ToUpperInvariant()
        $formatButton.Tag = $extension
        if ($extension -eq '.mp4') { $mp4Format = $formatButton }
        if ($extension -eq '.webm') { $webmFormat = $formatButton }
        $formatButton.AutoSize = $true
        $formatButton.Margin = '0,3,8,0'
        $formatRow.Controls.Add($formatButton)
        $formatButton.Checked = $extension -eq $grid.Extension
        $formatButton.Add_CheckedChanged({
            param($sender, $eventArgs)
            if (-not $sender.Checked) { return }
            $grid.Extension = [string]$sender.Tag
            $repeatVideo.Enabled = $grid.Extension -ne '.gif'
            $loopCount.Enabled = $repeatVideo.Enabled -and $repeatVideo.Checked
            $grid.Settings.GifPalette.Enabled = $grid.Extension -eq '.gif' -and !$batchSession.Active.ColorRange
            $grid.Settings.GifDither.Enabled = $grid.Extension -eq '.gif'
            if ($colorNotice) {
                $customRangeButton.Enabled = $grid.Extension -eq '.gif' -and $previewCache.Batches.Count -gt 0
                Update-GridColorNotice; Update-VideoCompressionControls; Update-OptionLayout; Request-EncodedPreview
            }
            $individualGif.Enabled = $true
            $resetGif.Enabled = $individualGif.Enabled -and $null -ne $batchSession.Active
            $grid.Settings.GifColorLimit.Enabled = $grid.Extension -eq '.gif'
            foreach ($choice in $grid.Settings.GifPalette,$grid.Settings.GifColorLimit) {
                $choice.Tag.Enabled = $choice.Enabled
            }
            $previewTimer.Stop()
            if ($form.Visible) { $previewTimer.Start() }
            $targetText = $grid.Target.Text.Trim()
            if ($targetText) {
                $grid.SettingTarget = $true
                try { $grid.Target.Text = [IO.Path]::ChangeExtension($targetText, $grid.Extension) }
                catch { }
                finally { $grid.SettingTarget = $false }
            }
        })
    }

    $paletteCache = @{}
    $gifBackgrounds = @{}
    $batchDefaults = @{ ColorRange = $null; Background = $startupSettings.background_color; Export = $true; GifPalette = $startupSettings.gif_palette; GifColorLimit = [string]$startupSettings.gif_color_limit; GifDither = $startupSettings.gif_dither }
    $batchSession = @{ Folder = $null; Options = @{}; Active = $null; Shared = $batchDefaults.Clone(); SharedMatch = $null }
    $paletteMatch = @{ Count = 0; Colors = 256; Mode = 'Per frame'; Hint = 'Waiting for input images' }
    foreach ($option in 'GifPalette','GifColorLimit','GifDither') {
        $label = New-Object Windows.Forms.Label
        if ($option -eq 'GifPalette') {
            $label.Text = 'GIF palette'
            $choices = $gifPalettes
            $initial = $startupSettings.gif_palette
        } elseif ($option -eq 'GifColorLimit') {
            $label.Text = 'GIF color limit'
            $choices = $gifColorLimits
            $initial = $startupSettings.gif_color_limit
        } else {
            $label.Text = 'GIF dithering'
            $choices = $gifDithers
            $initial = $startupSettings.gif_dither
        }
        $row = New-OptionCell $grid.Options $label
        $box = Add-Choice $row $label.Text $choices $initial
        $grid.Settings[$option] = $box
        if ($option -ne 'GifDither') {
            $box.Width = 176
            $entry = New-Object Windows.Forms.FlowLayoutPanel
            $entry.AutoSize = $true
            $entry.AutoSizeMode = 'GrowAndShrink'
            $entry.FlowDirection = 'TopDown'
            $entry.WrapContents = $false
            $entry.Margin = '0,0,0,0'
            $row.Controls.Add($entry)
            $entry.Controls.Add($box)
            $note = New-Object Windows.Forms.Label
            $note.AutoSize = $true
            $note.Text = if ($box.SelectedIndex -eq 0) { $paletteMatch.Hint } else { '' }
            $note.Enabled = $grid.Extension -eq '.gif'
            $entry.Controls.Add($note)
            $box.Tag = $note
            $box.Add_SelectedIndexChanged({
                param($sender,$eventArgs)
                $sender.Tag.Text = if ($sender.SelectedIndex -eq 0) { $paletteMatch.Hint } else { '' }
            })
        }
        $box.Name = $option
        $box.Add_SelectedIndexChanged({
            param($sender,$eventArgs)
            if (!$batchSession.SyncDither -and $batchSession.Active -and $sender.SelectedIndex -ge 0) {
                $value = if ($sender.Name -ne 'GifDither' -and $sender.SelectedIndex -eq 0) { 'Auto' } else { [string]$sender.SelectedItem }
                $batchSession.Active[$sender.Name] = $value
            }
        })
        if ($option -eq 'GifDither') { Set-DitherExamples $box }
        $box.Enabled = $grid.Extension -eq '.gif'
    }
    $cells = @($grid.Options.Controls)
    $grid.Options.WrapContents = $false
    $general = New-OptionGroup $grid.Options
    $general.FlowDirection = 'TopDown'
    New-ExportTopic $general 'Output' @($cells[0],$cells[3])
    New-ExportTopic $general 'Animation timing' @($cells[1],$cells[2])
    $timingTopic = $general.Controls[1]
    $repeatVideo = New-Object Windows.Forms.CheckBox
    $repeatVideo.Text = 'Loop count'
    $repeatVideo.AutoSize = $true
    $repeatVideo.Location = [Drawing.Point]::new(6,($timingTopic.Height+2))
    $repeatVideo.Enabled = $grid.Extension -ne '.gif'
    $repeatVideo.Checked = $startupSettings.repeat_video
    $timingTopic.Controls.Add($repeatVideo)
    $loopCount = New-Object Windows.Forms.NumericUpDown
    $loopCount.AccessibleName = 'Loop count'
    $loopCount.Minimum = 1
    $loopCount.Maximum = [int]::MaxValue
    $loopCount.Value = $startupSettings.loop_count
    $loopCount.SetBounds(($repeatVideo.Right+8),($repeatVideo.Top-2),64,24)
    $loopCount.Enabled = $repeatVideo.Enabled -and $repeatVideo.Checked
    $timingTopic.Controls.Add($loopCount)
    $grid.Settings.RepeatVideo = $repeatVideo
    $grid.Settings.LoopCount = $loopCount
    $timingTopic.Width = [Math]::Max($general.Controls[0].Width,[Math]::Max($timingTopic.Width,$loopCount.Right+8))
    $timingTopic.Height = $loopCount.Bottom+5
    $rateList = New-Object Windows.Forms.FlowLayoutPanel
    $mixedRates = New-Object Windows.Forms.Label
    $mixedRates.Text = 'Detected FPS (mixed input rates)'
    $mixedRates.SetBounds(4,$timingTopic.Height,($timingTopic.Width-8),19)
    $mixedRates.Visible = $false
    $timingTopic.Controls.Add($mixedRates)
    $rateList.Location = [Drawing.Point]::new(4,$mixedRates.Bottom)
    $rateList.Width = $timingTopic.Width - 8; $rateList.Height = 46
    $rateList.Visible = $false
    $rateList.WrapContents = $true
    $rateList.AutoScroll = $true
    $timingTopic.Controls.Add($rateList)
    New-ExportTopic $grid.Options 'GIF encoding' @($cells[4],$cells[5],$cells[6])
    $encodingTopic = $cells[6].Parent
    $individualGif = New-Object Windows.Forms.CheckBox
    $individualGif.Text = 'Edit each grid separately'
    $individualGif.AutoSize = $true
    $scopeRow = New-Object Windows.Forms.Panel
    $customRangeButton = New-Object Windows.Forms.Button
    $customRangeButton.Text = 'Set custom color range...'
    $customRangeButton.Enabled = $false
    $customRangeButton.AutoSize = $true
    $customRangeButton.Location = [Drawing.Point]::new(4,$encodingTopic.Height)
    $encodingTopic.Controls.Add($customRangeButton)
    $scopeRow.Location = [Drawing.Point]::new(4,($customRangeButton.Top + $customRangeButton.PreferredSize.Height + 4))
    $scopeRow.AutoSize = $false
    $encodingTopic.Controls.Add($scopeRow)
    $individualGif.Checked = $startupSettings.individual_gif_settings
    $individualGif.Enabled = $true
    $scopeRow.Controls.Add($individualGif)
    $resetGif = New-Object Windows.Forms.Button
    $resetGif.Text = 'Reset to defaults'
    $resetGif.AutoSize = $false
    $individualGif.Location = [Drawing.Point]::new(0,7)
    $resetGif.SetBounds(($individualGif.PreferredSize.Width + 10),1,($resetGif.PreferredSize.Width + 12),27)
    $scopeRow.Controls.Add($resetGif)
    $scopeRow.Size = [Drawing.Size]::new(
        ($resetGif.Right + 2),([Math]::Max($individualGif.Bottom,$resetGif.Bottom) + 2))
    $encodingTopic.Width = [Math]::Max($encodingTopic.Width,$scopeRow.Width + 10)
    $encodingTopic.Height = $scopeRow.Bottom + 5
    $encodingTopic.MinimumSize = [Drawing.Size]::new($encodingTopic.Width,($encodingTopic.Height + 65))
    $resetGif.Enabled = $false
    $individualGif.Add_CheckedChanged({
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        Show-BatchGifOptions $batch
    })
    $resetGif.Add_Click({
        if (!$batchSession.Active) { return }
        foreach ($key in 'GifPalette','GifColorLimit','GifDither','ColorRange') { $batchSession.Active[$key] = $batchDefaults[$key] }
        $batchSession.Active.Background = $batchDefaults.Background
        $batchSession.SharedMatch = $null
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        Show-BatchGifOptions $batch
        $preview.Invalidate(); $smallPreviews.Invalidate()
    })
    $colorNotice = New-Object Windows.Forms.Label
    $colorNotice.Location = [Drawing.Point]::new(6,($encodingTopic.Height - 2))
    $colorNotice.AutoSize = $false
    $colorNotice.UseMnemonic = $false
    $colorNotice.Visible = $false
    $encodingTopic.Controls.Add($colorNotice)
    $customRangeButton.Add_Click({
        try {
            $result = Show-GridColorRangeDialog $form
            if ($result) {
                $batchSession.Active.ColorRange = $result.Range
                Show-BatchGifOptions $previewCache.Batches[$previewCache.Selected]
                Request-EncodedPreview
            }
        } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Custom color range') }
    })
    $grid.Settings.GifColorLimit.Add_SelectedIndexChanged({
        if ($grid.Settings.GifColorLimit.SelectedIndex -ge 0) { Update-GridColorNotice }
    })
    $grid.Settings.GifDither.Add_SelectedIndexChanged({
        if ($batchSession.Active -and !$batchSession.SyncDither) { Update-GridGifPaletteChoice }
    })
    $layoutOptions = New-Object Windows.Forms.FlowLayoutPanel
    $layoutOptions.Dock = 'Fill'
    $layoutOptions.FlowDirection = 'TopDown'
    $layoutOptions.WrapContents = $false
    $layoutBox = New-Object Windows.Forms.GroupBox
    $layoutBox.Text = 'Grid layout'
    $layoutBox.Dock = 'Fill'
    $layoutBox.Controls.Add($layoutOptions)
    $gridTable = $grid.Group.Controls[0]
    $demoReelButton = New-Object Windows.Forms.Button
    $demoReelButton.Text = 'Create Demo Reel Video'
    $demoReelIcon = [Drawing.Bitmap]::new(18,16)
    $iconGraphics = [Drawing.Graphics]::FromImage($demoReelIcon)
    try {
        $iconInk = [Drawing.SystemPens]::ControlText
        $iconGraphics.DrawRectangle($iconInk,1,6,14,8)
        $iconGraphics.DrawLine($iconInk,1,6,14,1)
        $iconGraphics.DrawLine($iconInk,2,8,7,8)
        $iconGraphics.DrawPolygon($iconInk,[Drawing.Point[]]@([Drawing.Point]::new(7,8),[Drawing.Point]::new(10,10),
            [Drawing.Point]::new(7,12)))
    } finally { $iconGraphics.Dispose() }
    $demoReelButton.Image = $demoReelIcon
    $demoReelButton.TextImageRelation = 'ImageBeforeText'
    $demoReelButton.Add_Disposed({ param($sender,$eventArgs) if ($sender.Image) { $sender.Image.Dispose() } })
    $demoReelButton.Dock = 'Fill'
    $gridTable.Controls.Add($demoReelButton,2,3)
    $gridTable.SetColumnSpan($demoReelButton,2)
    $demoReelButton.Add_Click({
        try { Show-DemoReel }
        catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.GetBaseException().Message,'Demo Reels') }
    })
    $gridTable.Controls.Add($layoutBox, 0, 5)
    $gridTable.SetColumnSpan($layoutBox, 4)
    $outputSettings = New-Object Windows.Forms.TableLayoutPanel
    $outputSettings.Dock = 'Fill'
    $outputSettings.Margin = '0,0,0,0'
    $outputSettings.ColumnCount = 2
    $outputSettings.RowCount = 1
    [void]$outputSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',46))
    [void]$outputSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',54))
    $gridTable.Controls.Add($outputSettings,0,6)
    $gridTable.SetColumnSpan($outputSettings,4)
    $videoBox = New-Object Windows.Forms.GroupBox
    $videoBox.Text = 'Video compression'
    $videoBox.Dock = 'Fill'
    $outputSettings.Controls.Add($videoBox,1,0)
    $antialiasBox = New-Object Windows.Forms.GroupBox
    $antialiasBox.Text = 'Anti-aliasing'
    $antialiasBox.Dock = 'Fill'
    $antialiasBox.Margin = $videoBox.Margin
    $outputSettings.Controls.Add($antialiasBox,0,0)
    $antialiasChoice = New-Object Windows.Forms.ComboBox
    $antialiasChoice.DropDownStyle = 'DropDownList'
    $antialiasChoice.AccessibleName = 'Downscaling method'
    $antialiasChoice.Location = [Drawing.Point]::new(9,20)
    [void]$antialiasChoice.Items.AddRange(@($gridScaleModes.Keys))
    $antialiasChoice.SelectedItem = $startupSettings.antialias
    $antialiasBox.Controls.Add($antialiasChoice)
    Set-AntialiasExamples $antialiasChoice
    $antialiasGifs = New-Object Windows.Forms.CheckBox
    $antialiasGifs.Text = 'Also apply to GIFs'; $antialiasGifs.AutoSize = $true
    $antialiasGifs.Location = [Drawing.Point]::new(9,($antialiasChoice.Top + $antialiasChoice.ItemHeight + 10))
    $antialiasGifs.Checked = $startupSettings.antialias_gifs
    $antialiasBox.Controls.Add($antialiasGifs)
    $antialiasHint = New-Object Windows.Forms.Label
    $antialiasHint.Text = 'Applies only when scaling images down.'
    $antialiasHint.AutoSize = $true
    $antialiasHint.Location = [Drawing.Point]::new(9,($antialiasGifs.Top + 22))
    $antialiasBox.Controls.Add($antialiasHint)
    $grid.Settings.Antialias = $antialiasChoice
    $grid.Settings.AntialiasGifs = $antialiasGifs
    $antialiasChoice.Add_SelectedIndexChanged({ Request-EncodedPreview })
    $antialiasGifs.Add_CheckedChanged({ Request-EncodedPreview })
    $showCompression = New-Object Windows.Forms.CheckBox
    $showCompression.Appearance = 'Button'
    $showCompression.Text = 'Show settings'
    $showCompression.AutoSize = $true
    $showCompression.Location = [Drawing.Point]::new(8,19)
    $videoBox.Controls.Add($showCompression)
    $compressionRow = New-Object Windows.Forms.FlowLayoutPanel
    $compressionRow.AutoSize = $true
    $compressionRow.AutoSizeMode = 'GrowAndShrink'
    $compressionRow.WrapContents = $false
    $compressionRow.Location = [Drawing.Point]::new(8,($showCompression.Bottom+5))
    $videoBox.Controls.Add($compressionRow)
    $compressionChoice = New-Object Windows.Forms.ComboBox
    $compressionChoice.DropDownStyle = 'DropDownList'
    $compressionChoice.AccessibleName = 'Video compression method'
    $compressionChoice.Width = 138
    [void]$compressionChoice.Items.AddRange(@('Lossless','Constant quality','Target bitrate'))
    $compressionChoice.SelectedItem = $startupSettings.video_compression
    $compressionRow.Controls.Add($compressionChoice)
    $codecRow = New-OptionGroup $videoBox
    $codecRow.Location = [Drawing.Point]::new(8,($showCompression.Bottom+5))
    $codecLabel = New-Object Windows.Forms.Label
    $codecLabel.Text = 'Codec'; $codecLabel.AutoSize = $true; $codecLabel.Margin = '3,5,8,0'
    $codecRow.Controls.Add($codecLabel)
    $grid.Settings.VideoCodec = Add-Choice $codecRow 'Video codec' ([ordered]@{'Default'='';'AV1'='libaom-av1'}) $startupSettings.video_codec
    $grid.Settings.VideoCodec.Width = 100
    $codecRow.PerformLayout()
    $compressionRow.Top = $codecRow.Bottom + 3
    $validationTip.SetToolTip($grid.Settings.VideoCodec,'AV1 requires an opaque background. Transparent WebM is encoded as VP9.')
    $grid.Settings.VideoCodec.Add_SelectedIndexChanged({ Request-EncodedPreview })
    $grid.Settings.VideoCompression = $compressionChoice
    foreach ($entry in @(@('VideoCrf','CRF',$startupSettings.video_crf),@('VideoBitrate','Bitrate (kb/s)',$startupSettings.video_bitrate_kbps))) {
        $label = New-Object Windows.Forms.Label
        $label.Text = $entry[1]; $label.AutoSize = $true; $label.Margin = '9,6,2,0'
        $settingField = if ($entry[0] -eq 'VideoCrf') {
            $number = New-Object Windows.Forms.NumericUpDown
            $number.Minimum = 1; $number.Maximum = 51; $number.Value = $entry[2]
            $number
        } else { New-DigitTextBox }
        $settingField.Text = [string]$entry[2]; $settingField.Width = 62; $settingField.AccessibleName = $label.Text
        $settingField.Tag = $label
        $compressionRow.Controls.AddRange(@($label,$settingField))
        $grid.Settings[$entry[0]] = $settingField
    }
    $compressionHelp = New-Object Windows.Forms.Label
    $compressionHelp.AutoSize = $true
    $compressionHelp.Location = [Drawing.Point]::new(12,($compressionRow.Top+30))
    $compressionHelp.ForeColor = [Drawing.SystemColors]::WindowText
    $videoBox.Controls.Add($compressionHelp)
    $validationTip.SetToolTip($grid.Settings.VideoCrf,'Higher CRF values allow more compression and lower quality.')
    function Update-VideoCompressionControls {
        $isVideo = $grid.Extension -ne '.gif'
        $videoBox.Visible = $isVideo
        $codecRow.Visible = $showCompression.Checked
        $compressionRow.Visible = $showCompression.Checked
        $compressionHelp.Visible = $showCompression.Checked
        $showCompression.Text = if ($showCompression.Checked) { 'Hide settings' } else { 'Show settings' }
        $grid.Settings.VideoCrf.Visible = $compressionChoice.Text -eq 'Constant quality'
        $grid.Settings.VideoCrf.Tag.Visible = $compressionChoice.Text -eq 'Constant quality'
        $grid.Settings.VideoBitrate.Visible = $compressionChoice.Text -eq 'Target bitrate'
        $grid.Settings.VideoBitrate.Tag.Visible = $compressionChoice.Text -eq 'Target bitrate'
        $compressionHelp.Text = switch ($compressionChoice.Text) {
            'Constant quality' { 'Higher CRF usually means a smaller file and lower image quality.' }
            'Target bitrate' { 'Higher kb/s usually means better quality and a larger file.' }
            default { 'Preserves detail without lossy compression and usually produces the largest file.' }
        }
    }
    Update-VideoCompressionControls
    $showCompression.Add_CheckedChanged({ Update-VideoCompressionControls; Update-OptionLayout })
    $compressionChoice.Add_SelectedIndexChanged({ Update-VideoCompressionControls; Update-OptionLayout; Request-EncodedPreview })
    foreach ($field in $grid.Settings.VideoCrf,$grid.Settings.VideoBitrate) {
        $field.Add_TextChanged({
            param($sender,$eventArgs)
            if (($sender -eq $grid.Settings.VideoCrf -and $compressionChoice.Text -eq 'Constant quality') -or
                ($sender -eq $grid.Settings.VideoBitrate -and $compressionChoice.Text -eq 'Target bitrate')) { Request-EncodedPreview }
        })
    }

    $layoutInputs = New-Object Windows.Forms.FlowLayoutPanel
    $layoutInputs.Margin = '0,0,0,0'
    $layoutInputs.WrapContents = $true
    $layoutOptions.Controls.Add($layoutInputs)
    $axisInputs = New-OptionGroup $layoutInputs
    $axisInputs.FlowDirection = 'TopDown'
    $sizeInputs = New-OptionGroup $layoutInputs
    $sizeInputs.FlowDirection = 'TopDown'

    function Add-GridLayoutInput($parent, $key, $title, [int]$initial, [int]$minimum, [int]$sliderMax, [string]$unit = '', $tileSizeField) {
        $line = New-OptionGroup $parent
        $label = New-Object Windows.Forms.Label
        $label.Text = $title
        $label.TextAlign = 'MiddleLeft'
        $label.Size = New-Object Drawing.Size(74, 29)
        $line.Controls.Add($label)

        $slider = $null
        if ($sliderMax -gt 0) {
            $slider = New-Object Windows.Forms.TrackBar
            $slider.Minimum = $minimum
            $slider.Maximum = $sliderMax
            $slider.TickFrequency = 1
            $slider.SmallChange = 1
            $slider.LargeChange = 1
            $slider.AutoSize = $false
            $slider.Size = New-Object Drawing.Size(152, 30)
            $slider.Value = [Math]::Min($initial, $sliderMax)
            $slider.AccessibleName = $title
            $line.Controls.Add($slider)

        }

        $field = New-DigitTextBox
        $field.Text = "$initial"
        $field.Width = 55
        $field.AccessibleName = if ($unit) { "$title in pixels" } else { "$title count" }
        $line.Controls.Add($field)
        if ($unit) { Add-UnitLabel $line $unit }
        $grid.Settings[$key] = $field
        Watch-IntegerField $field $minimum $validationTip
        if (-not $slider) { return }

        $sync = @{ Updating = $false }
        $updateSlider = {
            $sync.Updating = $true
            try {
                if ($key -eq 'Padding') {
                    $tileSize = 0
                    $slider.Enabled = [int]::TryParse($tileSizeField.Text.Trim(), [ref]$tileSize) -and $tileSize -ge 1 -and $tileSize -le 32767
                    if (-not $slider.Enabled) { return }
                    $maximum = [int][Math]::Floor($tileSize / 4)
                    $slider.Maximum = $maximum
                    $slider.TickFrequency = [int][Math]::Max(1, [Math]::Ceiling($maximum / 5))
                    $slider.LargeChange = $slider.TickFrequency
                    $slider.Enabled = $maximum -gt 0

                }
                $value = 0
                if ([int]::TryParse($field.Text.Trim(), [ref]$value) -and $value -ge $minimum) {
                    $slider.Value = [Math]::Min($value, $slider.Maximum)
                }
            } finally { $sync.Updating = $false }
        }.GetNewClosure()
        $field.Add_TextChanged($updateSlider)
        $slider.Add_ValueChanged({
            if (-not $sync.Updating) { $field.Text = [string]$slider.Value }
        }.GetNewClosure())
        $slider.Add_MouseUp({
            param($sender, $eventArgs)
            if ($eventArgs.Button -eq [Windows.Forms.MouseButtons]::Left) { $field.Text = [string]$slider.Value }
        }.GetNewClosure())
        if ($key -eq 'Padding') { $tileSizeField.Add_TextChanged($updateSlider) }
        & $updateSlider
    }

    Add-GridLayoutInput $axisInputs 'Columns' 'Columns' $startupSettings.columns 1 5
    Add-GridLayoutInput $axisInputs 'Rows' 'Rows' $startupSettings.rows 1 5
    Add-GridLayoutInput $sizeInputs 'Size' 'Image size' $startupSettings.gif_size_px 1 0 'px'
    $tileSizeField = $grid.Settings.Size
    Add-GridLayoutInput $sizeInputs 'Padding' 'Padding' $startupSettings.padding_px 0 50 'px' $tileSizeField
    $grid.Settings.Size.Parent.MinimumSize = New-Object Drawing.Size(0, $grid.Settings.Padding.Parent.PreferredSize.Height)
    function Add-GridAlignment($parent, $key, [string[]]$choices, [int]$defaultIndex) {
        $line = New-OptionGroup $parent
        $label = New-Object Windows.Forms.Label
        $label.Text = "$key alignment"
        $label.TextAlign = 'MiddleLeft'
        $label.Size = New-Object Drawing.Size(130, 29)
        $line.Controls.Add($label)
        $buttons = New-OptionGroup $line
        $buttons.AccessibleName = $label.Text
        $buttons.Tag = $defaultIndex

        for ($position = 0; $position -lt $choices.Count; $position++) {
            $button = New-Object Windows.Forms.RadioButton
            $button.Appearance = 'Button'
            $button.FlatStyle = 'Flat'
            $button.Size = New-Object Drawing.Size(34, 28)
            $button.Margin = '1,0,1,0'
            $button.FlatAppearance.BorderColor = [Drawing.SystemColors]::ControlDark
            $button.FlatAppearance.CheckedBackColor = [Drawing.SystemColors]::Highlight
            $button.AccessibleName = "$key alignment: $($choices[$position])"
            $button.Tag = @{ Position = $position; Vertical = ($key -eq 'Vertical') }
            $validationTip.SetToolTip($button, $button.AccessibleName)
            $buttons.Controls.Add($button)
            $button.Checked = $position -eq $defaultIndex
            $button.Add_CheckedChanged({
                param($sender, $eventArgs)
                if ($sender.Checked) { $sender.Parent.Tag = $sender.Tag.Position }
            })
            $button.Add_Paint({
                param($sender, $eventArgs)
                $pen = if ($sender.Checked) { [Drawing.SystemPens]::HighlightText } else { [Drawing.SystemPens]::ControlText }
                $brush = if ($sender.Checked) { [Drawing.SystemBrushes]::HighlightText } else { [Drawing.SystemBrushes]::ControlText }
                $left = [int][Math]::Floor(($sender.ClientSize.Width - 16) / 2)
                $top = [int][Math]::Floor(($sender.ClientSize.Height - 16) / 2)
                $offset = 2 + 3 * $sender.Tag.Position
                $eventArgs.Graphics.DrawRectangle($pen, $left, $top, 16, 16)
                if ($sender.Tag.Vertical) {
                    $eventArgs.Graphics.FillRectangle($brush, ($left + 3), ($top + $offset), 11, 6)
                } else {
                    $eventArgs.Graphics.FillRectangle($brush, ($left + $offset), ($top + 3), 6, 11)
                }
            })
        }
        $grid.Settings[$key] = $buttons
    }

    Add-GridAlignment $axisInputs 'Horizontal' @('Left', 'Center', 'Right') ([array]::IndexOf(@('left','center','right'), $startupSettings.horizontal_alignment.ToLowerInvariant()))
    Add-GridAlignment $sizeInputs 'Vertical' @('Top', 'Center', 'Bottom') ([array]::IndexOf(@('top','center','bottom'), $startupSettings.vertical_alignment.ToLowerInvariant()))
    $matchOuterPadding = New-Object Windows.Forms.CheckBox
    $matchOuterPadding.Text = 'Match outer padding to gap'
    $matchOuterPadding.AutoSize = $true
    $matchOuterPadding.Margin = '4,6,4,0'
    $matchOuterPadding.Checked = $startupSettings.match_outer_padding_to_gap
    $layoutOptions.Controls.Add($matchOuterPadding)
    $grid.Settings.MatchOuterPadding = $matchOuterPadding
    $fillStillTiles = New-Object Windows.Forms.CheckBox
    $fillStillTiles.Text = 'Fill tile with PNG and JPEG images'
    $fillStillTiles.AutoSize = $true
    $fillStillTiles.Margin = '4,6,4,0'
    $fillStillTiles.Checked = $startupSettings.fill_still_tiles
    $layoutOptions.Controls.Add($fillStillTiles)
    $grid.Settings.FillStillTiles = $fillStillTiles
    $validationTip.SetToolTip($fillStillTiles,'Crop still images to the square image area using the selected alignment.')
    $interpolationRow = New-OptionGroup $layoutOptions
    $interpolate = New-Object Windows.Forms.CheckBox
    $interpolate.Text = 'Interpolate frames'
    $interpolate.AutoSize = $true
    $interpolate.Margin = '4,6,9,0'
    $interpolate.Checked = $startupSettings.interpolate_frames
    $interpolationRow.Controls.Add($interpolate)
    $targetRateLabel = New-Object Windows.Forms.Label
    $targetRateLabel.Text = 'Target FPS'
    $targetRateLabel.AutoSize = $true
    $targetRateLabel.Margin = '0,7,3,0'
    $interpolationRow.Controls.Add($targetRateLabel)
    $targetRate = New-DigitTextBox
    $targetRate.Text = [string]$startupSettings.interpolation_fps
    $targetRate.AccessibleName = 'Interpolation target FPS'
    $targetRate.Width = 46
    $targetRate.Enabled = $interpolate.Checked
    $interpolationRow.Controls.Add($targetRate)
    Add-UnitLabel $interpolationRow 'Method'
    $methodBox = Add-Choice $interpolationRow 'Interpolation method' $motionModes $startupSettings.interpolation_method
    $methodBox.Enabled = $interpolate.Checked
    $grid.Settings.InterpolationMethod = $methodBox
    $grid.Settings.Interpolate = $interpolate
    $grid.Settings.InterpolationFps = $targetRate
    Watch-IntegerField $targetRate 1 $validationTip
    $splitIntoGrids = New-Object Windows.Forms.CheckBox
    $splitIntoGrids.Text = 'Create multiple grids from selected images'
    $splitIntoGrids.AutoSize = $true
    $splitIntoGrids.Margin = '4,4,4,0'
    $splitIntoGrids.Checked = $startupSettings.split_into_numbered_grids
    $layoutOptions.Controls.Add($splitIntoGrids)
    $keepGridNumbers = New-Object Windows.Forms.CheckBox
    $keepGridNumbers.Text = 'Leave gaps in file numbering for skipped grids'
    $keepGridNumbers.Margin = '22,2,4,0'
    $validationTip.SetToolTip($keepGridNumbers,'Skip Grid 3: checked saves 1, 2, 4. Unchecked saves 1, 2, 3.')
    $keepGridNumbers.AutoSize = $true
    $keepGridNumbers.Checked = $startupSettings.keep_original_grid_numbers
    $keepGridNumbers.Enabled = $splitIntoGrids.Checked
    $layoutOptions.Controls.Add($keepGridNumbers)
    $grid.Settings.SplitIntoGrids = $splitIntoGrids
    $grid.Settings.TileMasks = @{}
    $selectionRow = New-OptionGroup $layoutOptions
    $customLayoutButton = New-Object Windows.Forms.Button
    $customLayoutButton.Text = 'Custom Layout'
    $customLayoutButton.AutoSize = $true
    $customLayoutButton.Margin = '4,6,4,0'
    $selectionRow.Controls.Add($customLayoutButton)
    $customLayoutButton.Add_Click({
        try {
            if (Show-CustomGridLayout $form $grid.Settings) { Refresh-GridImages }
        } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Custom Layout') }
    })
    $grid.Settings.GifSelection = @{
        Folder = ''
        Splits = @{}
        Order = @()
        Excluded = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    $selectGifs = New-Object Windows.Forms.Button
    $selectGifs.Text = 'Manage input images...'
    $selectGifs.AutoSize = $true
    $selectGifs.Margin = '4,6,4,0'
    $selectionRow.Controls.Add($selectGifs)
    $selectionCount = New-Object Windows.Forms.Label
    $selectionCount.AutoSize = $true
    $selectionCount.Margin = '7,9,0,0'
    $selectionCount.Visible = $false
    $selectionRow.Controls.Add($selectionCount)
    $gridHint = New-Object Windows.Forms.Label
    $gridHint.AutoSize = $true
    $gridHint.Margin = '4,4,4,4'
    $gridHint.Text = 'Sorted by filename (A to Z). Empty slots stay blank. Extra images are skipped.'
    $layoutOptions.Controls.Add($gridHint)
    $preview = New-Object Windows.Forms.Panel
    $preview.Size = New-Object Drawing.Size(740, 420)
    $preview.BackColor = [Drawing.SystemColors]::Window
    # Present each completed paint at once instead of showing the background erase.
    $bufferProperty = [Windows.Forms.Control].GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance,NonPublic')
    $bufferProperty.SetValue($preview, $true, $null)
    $preview.BorderStyle = 'FixedSingle'
    $preview.AccessibleName = 'Live grid layout preview'
    $preview.AutoScroll = $true
    $preview.Add_Scroll({ $preview.Invalidate() })
    $previewHost = New-Object Windows.Forms.Panel
    $previewHost.Size = $preview.Size
    $previewHost.Margin = '3,3,3,3'
    $previewHost.Controls.Add($preview)
    $smallPreviews = New-Object Windows.Forms.UserControl
    $smallPreviews.TabStop = $false
    $bufferProperty.SetValue($smallPreviews, $true, $null)
    $smallPreviews.BackColor = [Drawing.SystemColors]::Window
    $smallPreviews.BorderStyle = 'FixedSingle'
    $smallPreviews.AccessibleName = 'All grids'
    $smallPreviews.Visible = $false
    $smallScroll = New-Object Windows.Forms.VScrollBar
    $smallScroll.Dock = 'Right'
    $smallScroll.Visible = $false
    $smallPreviews.Controls.Add($smallScroll)
    $previewHost.Controls.Add($smallPreviews)
    $previewGroup = New-Object Windows.Forms.GroupBox
    $previewGroup.Text = 'Grid preview'
    $previewGroup.Dock = 'Fill'
    $previewGroup.Padding = '7,4,7,7'
    $previewHost.Dock = 'Fill'
    $previewGroup.Controls.Add($previewHost)
    $previewBar = New-Object Windows.Forms.Panel
    $previewBar.Dock = 'Top'
    $previewBar.Height = 34
    $measureOptions = New-Object Windows.Forms.FlowLayoutPanel
    $measureOptions.Dock = 'Fill'; $measureOptions.Padding = '2,5,0,0'
    $measureOptions.WrapContents = $false
    $previewBar.Controls.Add($measureOptions)
    $previewToggles = [ordered]@{
        show_overall_dimensions = 'Overall dimensions'
        show_tile_dimensions = 'Tile and padding dimensions'
        show_background_swatch = 'Background swatch'
    }
    foreach ($setting in $previewToggles.Keys) {
        $caption = $previewToggles[$setting]
        $toggle = New-Object Windows.Forms.CheckBox
        $toggle.Text = $caption; $toggle.AutoSize = $true
        $toggle.Checked = $startupSettings[$setting]
        $toggle.Add_CheckedChanged({ $preview.Invalidate() })
        $toggle.AccessibleName = $caption
        $validationTip.SetToolTip($toggle,$caption)
        $measureOptions.Controls.Add($toggle)
    }
    $dockButton = New-Object Windows.Forms.Button
    $dockButton.Text = 'Undock preview'
    $dockButton.AccessibleName = 'Undock preview'
    $validationTip.SetToolTip($dockButton,'Move the grid preview into its own window.')
    $dockButton.Dock = 'Left'
    $dockButton.Width = 120
    $previewBar.Controls.Add($dockButton)
    $gridListActions = New-Object Windows.Forms.FlowLayoutPanel
    $gridListActions.Dock = 'Right'
    $gridListActions.Width = 174
    $gridListActions.WrapContents = $false
    $gridListActions.Visible = $false
    $previewBar.Controls.Add($gridListActions)
    foreach ($caption in 'Select all','Clear selection') {
        $bulk = New-Object Windows.Forms.Button
        $bulk.Text = $caption
        $bulk.Tag = $caption -eq 'Select all'
        $bulk.AccessibleName = $caption
        $bulk.AutoSize = $false
        $bulk.Margin = '1,0,1,0'
        $bulk.Height = 27
        $bulk.Add_Click({ param($sender,$e)
            foreach ($batch in $previewCache.Batches) { $batch.Options.Export = [bool]$sender.Tag }
            $commandView.Dirty = $true
            Update-GridOutputFormat
            $smallPreviews.Invalidate()
        })
        $gridListActions.Controls.Add($bulk)
    }
    $previewBusy = New-Object Windows.Forms.ProgressBar
    $previewBusy.Style = 'Marquee'; $previewBusy.MarqueeAnimationSpeed = 30
    $previewBusy.SetBounds(4,9,65,13); $previewBusy.Visible = $false
    $previewBusy.AccessibleName = 'Preparing export preview and file size'
    $progressSlot = New-Object Windows.Forms.Panel
    $progressSlot.Dock = 'Bottom'; $progressSlot.Height = 5
    $previewBusy.Dock = 'Fill'
    $progressSlot.Controls.Add($previewBusy)
    $previewBar.Controls.Add($progressSlot)
    $progressSlot.BringToFront()
    $previewBar.Controls.SetChildIndex($measureOptions,0)
    $previewPane = New-Object Windows.Forms.Panel
    $previewPane.Dock = 'Fill'
    $previewPane.Controls.Add($previewGroup)
    $commandBar = New-Object Windows.Forms.Panel
    $commandBar.Dock = 'Bottom'; $commandBar.Height = 40
    $commandBar.Padding = '0,5,0,2'
    $commandButton = New-Object Windows.Forms.Button
    $commandButton.Text = 'FFmpeg command...'
    $commandButton.Dock = 'Left'
    $commandButton.Width = [Windows.Forms.TextRenderer]::MeasureText($commandButton.Text,$commandButton.Font).Width + 20
    $commandButton.Add_Click({ Show-GridCommandDialog })
    $commandBar.Controls.Add($commandButton)
    $exportViewButton = New-Object Windows.Forms.Button
    $exportViewButton.Text = 'Hold for export view'
    $exportViewButton.Dock = 'Right'
    $exportViewButton.Width = [Windows.Forms.TextRenderer]::MeasureText($exportViewButton.Text,$exportViewButton.Font).Width + 24
    $validationTip.SetToolTip($exportViewButton,'Hold to hide preview guides, dimensions and the background swatch.')
    $exportView = @{ Mouse = $false; Keyboard = $false }
    $exportViewButton.Add_MouseDown({
        param($sender,$eventArgs)
        if ($eventArgs.Button -eq 'Left') { $exportView.Mouse = $true; $preview.Invalidate() }
    })
    $exportViewButton.Add_MouseUp({
        param($sender,$eventArgs)
        if ($eventArgs.Button -eq 'Left') { $exportView.Mouse = $false; $preview.Invalidate() }
    })
    $exportViewButton.Add_MouseCaptureChanged({
        if (!$exportViewButton.Capture) { $exportView.Mouse = $false; $preview.Invalidate() }
    })
    $exportViewButton.Add_KeyDown({
        param($sender,$eventArgs)
        if ($eventArgs.KeyCode -eq 'Space') { $exportView.Keyboard = $true; $preview.Invalidate() }
    })
    $exportViewButton.Add_KeyUp({
        param($sender,$eventArgs)
        if ($eventArgs.KeyCode -eq 'Space') { $exportView.Keyboard = $false; $preview.Invalidate() }
    })
    $exportViewButton.Add_LostFocus({
        $exportView.Keyboard = $false
        $exportView.Mouse = $false
        $preview.Invalidate()
    })
    $commandBar.Controls.Add($exportViewButton)
    $previewMode = New-Object Windows.Forms.CheckBox
    $previewMode.Appearance = 'Button'
    $previewMode.Dock = 'Fill'
    $previewMode.TextAlign = 'MiddleCenter'
    $previewMode.AccessibleName = 'Rendered preview'
    $previewMode.Checked = $startupSettings.rendered_preview
    $previewMode.Text = if ($previewMode.Checked) { 'Rendered' } else { 'Source' }
    $validationTip.SetToolTip($previewMode,'Switch between the rendered export and the source images.')
    $previewMode.Add_CheckedChanged({
        $previewMode.Text = if ($previewMode.Checked) { 'Rendered' } else { 'Source' }
        $preview.Invalidate()
    })
    $commandBar.Controls.Add($previewMode)
    $commandBar.Controls.SetChildIndex($previewMode,0)
    $previewPane.Controls.Add($commandBar)
    $previewGroup.Controls.Add($previewBar)
    $updatePreviewToolbar = {
        $compact = $previewBar.ClientSize.Width -lt 735
        $measureOptions.Controls[0].Text = if ($compact) { 'Size' } else { 'Overall dimensions' }
        $measureOptions.Controls[1].Text = if ($compact) { 'Details' } else { 'Tile and padding dimensions' }
        $measureOptions.Controls[2].Text = if ($compact) { 'Color' } else { 'Background swatch' }
        foreach ($toggle in $measureOptions.Controls) {
            $toggle.Margin = if ($compact) { '1,3,1,3' } else { '3,3,3,3' }
        }
        $dockButton.Text = if ($compact) { $dockButton.AccessibleName.Split(' ')[0] } else { $dockButton.AccessibleName }
        $dockButton.Width = [Windows.Forms.TextRenderer]::MeasureText($dockButton.Text,$dockButton.Font).Width + 18
        $gridListActions.Controls[0].Text = if ($compact) { 'All' } else { 'Select all' }
        $gridListActions.Controls[1].Text = if ($compact) { 'Clear' } else { 'Clear selection' }
        $actionWidth = 2
        foreach ($bulk in $gridListActions.Controls) {
            $bulk.Width = [Windows.Forms.TextRenderer]::MeasureText($bulk.Text,$bulk.Font).Width + 16
            $actionWidth += $bulk.Width + $bulk.Margin.Horizontal
        }
        $gridListActions.Width = $actionWidth
    }
    $previewBar.Add_SizeChanged($updatePreviewToolbar)
    & $updatePreviewToolbar
    $workspaceSplit.Panel2.Controls.Add($previewPane)

    $previewWindow = New-Object Windows.Forms.Form
    $previewWindow.Text = "Grid preview - $appTitle"
    $previewWindow.Font = $form.Font
    $previewWindow.ShowIcon = $false
    $previewWindow.StartPosition = 'CenterParent'
    $previewWindow.MinimumSize = [Drawing.Size]::new(365,260)
    $previewWindow.ClientSize = [Drawing.Size]::new([Math]::Min(850,$desktop.Width - 24),[Math]::Min(620,$desktop.Height - 64))
    function Get-GridOptionsWidth {
        return $general.PreferredSize.Width + $encodingTopic.Width + 62
    }
    function Set-GridOptionsMinimum([bool]$docked) {
        $width = Get-GridOptionsWidth
        if ($docked) { $width += $workspaceSplit.Panel2MinSize + $workspaceSplit.SplitterWidth }
        $area = [Windows.Forms.Screen]::FromControl($form).WorkingArea
        $frameWidth = $form.Width - $form.ClientSize.Width
        $form.MinimumSize = [Drawing.Size]::new([Math]::Min($area.Width,[Math]::Max(760,$width + $frameWidth)),400)
        $available = $workspaceSplit.ClientSize.Width - $workspaceSplit.Panel2MinSize - $workspaceSplit.SplitterWidth
        $workspaceSplit.Panel1MinSize = if ($docked) { [Math]::Max(0,[Math]::Min($available,(Get-GridOptionsWidth))) } else { 0 }
    }
    function Restore-DockedPreview {
        $form.FormBorderStyle = 'Sizable'
        $form.MaximizeBox = $true
        $workspaceSplit.Panel2Collapsed = $false
        Set-GridOptionsMinimum $true
        $workspaceSplit.Panel2.Controls.Add($previewPane)
        $dockButton.AccessibleName = 'Undock preview'
        $validationTip.SetToolTip($dockButton,'Move the grid preview into its own window.')
        & $updatePreviewToolbar
        $previewGroup.Text = 'Grid preview'
        $previewWindow.Hide()
        if ($previewWindow.Tag) {
            $form.Bounds = $previewWindow.Tag.Bounds
            $form.WindowState = $previewWindow.Tag.State
            $requested = Get-GridOptionsWidth
            $maximum = $workspaceSplit.ClientSize.Width - $workspaceSplit.Panel2MinSize - $workspaceSplit.SplitterWidth
            $workspaceSplit.SplitterDistance = [Math]::Min($maximum,$requested)
        }
        $form.Activate()
        Update-OptionLayout
    }
    function Show-UndockedPreview {
        $previewWindow.Tag = @{ Bounds = $form.Bounds; State = $form.WindowState }
        $previewWindow.Controls.Add($previewPane)
        $workspaceSplit.Panel2Collapsed = $true
        Set-GridOptionsMinimum $false
        $dockButton.AccessibleName = 'Dock preview'
        $validationTip.SetToolTip($dockButton,'Dock the grid preview beside the options.')
        & $updatePreviewToolbar
        $previewGroup.Text = ''
        if ($form.WindowState -ne 'Normal') { $previewWindow.Tag.Bounds = $form.RestoreBounds; $form.WindowState = 'Normal' }
        $form.FormBorderStyle = 'FixedSingle'
        $form.MaximizeBox = $false
        $area = [Windows.Forms.Screen]::FromControl($form).WorkingArea
        $form.Width = [Math]::Min($area.Width,[Math]::Max($form.MinimumSize.Width,$general.PreferredSize.Width + $encodingTopic.Width + 85))
        Update-OptionLayout
        $form.Top = [Math]::Max($area.Top,[Math]::Min($form.Top,$area.Bottom - $form.Height))
        $form.Left = [Math]::Max($area.Left,[Math]::Min($form.Left,$area.Right - $form.Width))
        $previewWindow.StartPosition = 'Manual'
        $previewWindow.Location = [Drawing.Point]::new(
            [Math]::Max($area.Left,[Math]::Min($form.Right + 8,$area.Right-$previewWindow.Width)),
            [Math]::Max($area.Top,[Math]::Min($form.Top + 34,$area.Bottom-$previewWindow.Height)))
        $previewWindow.Show($form)
        Update-OptionLayout
    }
    $dockButton.Add_Click({
        if ($previewWindow.Visible) { Restore-DockedPreview } else { Show-UndockedPreview }
    })
    $previewWindow.Add_FormClosing({
        param($sender,$eventArgs)
        if ($eventArgs.CloseReason -eq 'UserClosing') {
            $eventArgs.Cancel = $true
            Restore-DockedPreview
        }
    })
    $miniCardHeight = 99
    $miniCardStart = 25
    $sidebarScroll = @{ Target = 0.0; Maximum = 0; Updating = $false }
    $sidebarTimer = New-Object Windows.Forms.Timer
    $sidebarTimer.Interval = 15
    $previewCache = @{ Folder = ''; Names = @(); Items = @(); Batches = @(); Selected = 0; Miniatures = @{}; Cycle = 0; Error = ''; SourceError = '' }
    $previewClock = New-Object Diagnostics.Stopwatch
    $previewPlayback = @{ Fps = 0; Total = [long]0; Index = [long]0; Due = $null
        PaintedFrame = [long]-1; SidebarFrame = [long]-1 }

    $animationTimer = New-Object Windows.Forms.Timer
    $animationTimer.Interval = 15
    $previewTimer = New-Object Windows.Forms.Timer
    $previewTimer.Interval = 250

    $commandView = @{ Dialog=$null; Field=$null; Copy=$null; Status=$null; Dirty=$false
        Text=''; Highlights=@(); Flash=@(); FlashUntil=[DateTime]::MinValue }
    $commandTimer = New-Object Windows.Forms.Timer
    $commandTimer.Interval = 100
    $commandTimer.Add_Tick({ Update-GridCommandWindow })
    $paletteTrial = @{ Scope=$null; Selection=$null }
    $encoded = @{ BasePath = Join-Path ([IO.Path]::GetTempPath()) ('animation-preview-' + [Guid]::NewGuid())
        Path = $null; Key = ''; Process = $null; Image = $null; Updated = $false; Message = ''; Frames = 0
        SizeText = ''; EncodingInfo = $null; Decoding = $false
        RawPath = $null; RawStream = $null; FrameBuffer = $null; LoadedFrame = -1 }
    $encodeTimer = New-Object Windows.Forms.Timer
    $encodeTimer.Interval = 75
    $frameFont = [Drawing.Font]::new('Consolas',$preview.Font.SizeInPoints)

    function Clear-EncodedPreview {
        if ($encoded.Process) {
            try {
                if (!$encoded.Process.HasExited) { $encoded.Process.Kill(); $encoded.Process.WaitForExit() }
            } finally { $encoded.Process.Dispose(); $encoded.Process = $null }
        }
        if ($encoded.Image) { $encoded.Image.Dispose(); $encoded.Image = $null }
        if ($encoded.RawStream) { $encoded.RawStream.Dispose(); $encoded.RawStream = $null }
        if ([IO.File]::Exists($encoded.RawPath)) { [IO.File]::Delete($encoded.RawPath) }
        $encoded.RawPath = $null; $encoded.FrameBuffer = $null; $encoded.LoadedFrame = -1; $encoded.Decoding = $false
        if ([IO.File]::Exists($encoded.Path)) { [IO.File]::Delete($encoded.Path) }
        $encoded.Path = $null; $encoded.Message = ''; $encoded.Key = ''; $encoded.Frames = 0
        $encoded.SizeText = ''; $encoded.EncodingInfo = $null
    }

    function Request-EncodedPreview {
        $commandView.Dirty = $true
        $encoded.Updated = $true
        $previewBusy.Visible = $previewCache.Names.Count -gt 0
        $encoded.Due = [DateTime]::UtcNow.AddMilliseconds(140)
        $preview.Invalidate()
        $encodeTimer.Start()
    }

    function Receive-VideoPreview {
        $encoded.Message = if ([IO.Path]::GetExtension($encoded.Path) -eq '.webm') { 'Encoded WebM preview' } else { 'Encoded MP4 preview' }
        [IO.File]::Delete($encoded.Path)
        $encoded.Path = $null
        $encoded.RawStream = [IO.File]::OpenRead($encoded.RawPath)
        $bytesPerFrame = $encoded.RawWidth * $encoded.RawHeight * 4
        if (!$encoded.RawStream.Length -or $encoded.RawStream.Length % $bytesPerFrame) {
            throw 'The decoded preview is missing complete video frames.'
        }
        $encoded.Frames = [long]($encoded.RawStream.Length / $bytesPerFrame)
        $encoded.Image = [Drawing.Bitmap]::new($encoded.RawWidth,$encoded.RawHeight,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $encoded.FrameBuffer = [byte[]]::new($bytesPerFrame)
        $encoded.Decoding = $false
        Reset-GridPreviewPlayback
    }

    function Read-VideoPreviewFrame([int]$index) {
        if ($encoded.LoadedFrame -eq $index) { return }
        $buffer = $encoded.FrameBuffer
        $encoded.RawStream.Position = [long]$index * $buffer.Length
        $read = 0
        while ($read -lt $buffer.Length) {
            $count = $encoded.RawStream.Read($buffer,$read,$buffer.Length-$read)
            if (!$count) { throw 'Could not read the decoded preview frame.' }
            $read += $count
        }
        $bounds = [Drawing.Rectangle]::new(0,0,$encoded.RawWidth,$encoded.RawHeight)
        $pixels = $encoded.Image.LockBits($bounds,'WriteOnly',[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try { [Runtime.InteropServices.Marshal]::Copy($buffer,0,$pixels.Scan0,$buffer.Length) }
        finally { $encoded.Image.UnlockBits($pixels) }
        $encoded.LoadedFrame = $index
    }

    function Start-VideoPreviewDecode {
        $sample = $encoded.EncodingInfo
        $scale = [Math]::Min(1.0,720.0 / [Math]::Max($sample.Width,$sample.Height))
        $encoded.RawWidth = [Math]::Max(1,[int]($sample.Width*$scale))
        $encoded.RawHeight = [Math]::Max(1,[int]($sample.Height*$scale))
        $encoded.RawPath = $encoded.BasePath + '.bgra'
        $decoder = if ([IO.Path]::GetExtension($encoded.Path) -eq '.webm' -and $encoded.EncodingInfo.Decoder -eq 'libvpx-vp9') { @('-c:v','libvpx-vp9') } else { @() }
        $conversion = @($decoder) + @('-i',$encoded.Path,'-vf',"scale=$($encoded.RawWidth):$($encoded.RawHeight):flags=neighbor",
            '-fps_mode','passthrough','-pix_fmt','bgra','-f','rawvideo',$encoded.RawPath)
        $info = New-ConversionProcessInfo $conversion
        $encoded.Process = [Diagnostics.Process]::Start($info)
        $encoded.Errors = $encoded.Process.StandardError.ReadToEndAsync()
        $encoded.Decoding = $true
    }

    function Update-EncodedPreview {
        if ($encoded.Updated) {
            if ([DateTime]::UtcNow -lt $encoded.Due) { return }
            $encoded.Updated = $false
            if (!$previewCache.Names.Count -or $previewCache.Error) {
                Clear-EncodedPreview
                $previewBusy.Visible = $false; $encodeTimer.Stop(); $preview.Invalidate()
                return
            }
            $batch = $previewCache.Batches[$previewCache.Selected]
            $options = if ($individualGif.Checked) { $batch.Options } else { $batchSession.Shared }
            $match = if (!$individualGif.Checked) { $batchSession.SharedMatch }
            $selection = $paletteTrial.Selection
            if ($selection -and $grid.Extension -eq '.gif' -and [object]::ReferenceEquals($options,$paletteTrial.Scope)) {
                if (!$selection.Range) {
                    $selection.Range = @{ Low=$selection.Low; High=$selection.High; Filters=@{}
                        Colors=[GridColorSamples]::Select($selection.Counts,$selection.Low,$selection.High) }
                }
                $options = $options.Clone()
                $options.ColorRange = $selection.Range
            }
            $tempOutput = $encoded.BasePath + $grid.Extension
            $encodingInfo = @{}
            $arguments = @(Get-Arguments $grid $previewCache.Folder $tempOutput $grid.Target.Text $batch.Names $options $match $true $encodingInfo -gridSlots $batch.Slots)
            $key = @($previewCache.Folder; $previewCache.ImageKeys; $arguments) -join '|'
            if ($key -ne $encoded.Key) {
                Clear-EncodedPreview
                $encoded.Key = $key
                $encoded.Path = $tempOutput
                $encoded.EncodingInfo = $encodingInfo
                $previewBusy.Visible = $true
                $info = New-ConversionProcessInfo $arguments
                $encoded.Process = [Diagnostics.Process]::Start($info)
                $encoded.Errors = $encoded.Process.StandardError.ReadToEndAsync()
                $encoded.Message = ''
                $preview.Invalidate()
            }
        }
        if ($encoded.Process) {
            if (!$encoded.Process.HasExited -or !$encoded.Errors.IsCompleted) { return }
            $code = $encoded.Process.ExitCode
            $encoded.Process.Dispose(); $encoded.Process = $null
            if ($code) { throw (Format-FFmpegError $encoded.Errors.Result $code) }
            if ($encoded.Decoding) {
                Receive-VideoPreview
                $previewBusy.Visible = $false
                $encodeTimer.Stop()
                $preview.Invalidate()
                return
            }
            $sample = $encoded.EncodingInfo
            $measuredBytes = ([IO.FileInfo]$encoded.Path).Length
            $isEstimate = $sample.SampleFrames -lt $sample.TotalFrames
            $sizeBytes = [double]$measuredBytes
            if ($isEstimate) { $sizeBytes *= [double]$sample.TotalFrames / $sample.SampleFrames }
            $size = if ($sizeBytes -ge 1000000) { '{0:0.#} MB' -f ($sizeBytes / 1000000) }
                else { '{0:0.0} KB' -f ($sizeBytes / 1000) }
            $encoded.SizeText = if ($isEstimate) { "Est. export: $size" } else { "Export: $size" }
            if ([IO.Path]::GetExtension($encoded.Path) -eq '.gif') {
                $encoded.Image = [Drawing.Image]::FromFile($encoded.Path)
                $encoded.Frames = $encoded.Image.GetFrameCount([Drawing.Imaging.FrameDimension]::Time)
                $encoded.Message = 'Encoded GIF preview'
                Reset-GridPreviewPlayback
            } else {
                Start-VideoPreviewDecode
                return
            }
        }
        $previewBusy.Visible = $false
        $encodeTimer.Stop()
        $preview.Invalidate()
    }
    $encodeTimer.Add_Tick({
        try { Update-EncodedPreview } catch {
            $failure = $_.Exception.Message
            Clear-EncodedPreview
            $encoded.Message = 'Export size unavailable: ' + $failure
            $previewBusy.Visible = $false; $encodeTimer.Stop(); $preview.Invalidate()
        }
    })

    function Clear-GridMiniatures {
        foreach ($miniature in $previewCache.Miniatures.Values) {
            Close-GifSelectionImage $miniature
        }
        $previewCache.Miniatures.Clear()
    }

    function Update-GridPreviewSidebar {
        Update-ReelGridThumbnail
        $count = $previewCache.Batches.Count
        $showSidebar = $splitIntoGrids.Checked -and $count -gt 0
        $sidebarWidth = if ($showSidebar) { [Math]::Min(174, [int]($previewHost.Width * 0.46)) } else { 0 }
        $gutter = if ($showSidebar) { 8 } else { 0 }
        $preview.SetBounds(0, 0, [Math]::Max(1, $previewHost.Width - $sidebarWidth - $gutter), $previewHost.Height)
        $gridListActions.Visible = $showSidebar
        $smallPreviews.Visible = $showSidebar
        if (-not $showSidebar) { $sidebarTimer.Stop(); return }
        $smallPreviews.SetBounds(($preview.Right + $gutter), 0, $sidebarWidth, $previewHost.Height)
        $page = [Math]::Max(1, $smallPreviews.ClientSize.Height - $miniCardStart)
        $content = $count * $miniCardHeight
        $sidebarScroll.Maximum = [Math]::Max(0, $content - $page)
        $smallScroll.Maximum = $content - 1
        $smallScroll.SmallChange = 12
        $smallScroll.LargeChange = [Math]::Min($page, $content)
        $smallScroll.Value = [Math]::Min($smallScroll.Value, $sidebarScroll.Maximum)
        $sidebarScroll.Target = [Math]::Min($sidebarScroll.Target, $sidebarScroll.Maximum)
        $smallScroll.Visible = $sidebarScroll.Maximum -gt 0
        $smallPreviews.AccessibleDescription = "Grid $($previewCache.Selected + 1) of $count selected. Check grids to export. Click a preview to edit its GIF options."
        $smallPreviews.Invalidate()
    }

    function Get-GridMiniature([string]$name) {
        if (-not $previewCache.Miniatures.ContainsKey($name)) {
            try { $previewCache.Miniatures[$name] = Get-GridImageInfo (Get-GridInputPath $previewCache.Folder $name) $true }
            catch { $previewCache.Miniatures[$name] = $null }
        }
        return $previewCache.Miniatures[$name]
    }

    function Paint-GridMiniatures($canvas, $graphics) {
        if (-not $previewCache.Batches.Count) { return }
        $font = $canvas.Font
        $ink = [Drawing.SystemBrushes]::WindowText
        $graphics.DrawString('All grids', $font, $ink, 7, 6)
        $settings = $grid.Settings
        try {
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $size = Get-Integer $settings.Size 'Image size (px)' 1 32767
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 16383
            $hex = Get-Color $settings.Color
            $color = ConvertFrom-GridHex $hex.Substring(2)
        } catch { return }
        $extra = Get-GridOuterExtra $settings $pad
        $tile = $size + 2 * $pad
        $width = [long]$columns * $tile + 2 * $extra
        $height = [long]$rows * $tile + 2 * $extra
        $cardWidth = $canvas.ClientSize.Width - 14
        if ($smallScroll.Visible) { $cardWidth -= $smallScroll.Width }
        if ($cardWidth -lt 1) { return }
        $scale = [Math]::Min($cardWidth / $width, 66.0 / $height)
        $cardTop = $miniCardStart - ($smallScroll.Value % $miniCardHeight)
        $rates = @{ Source = 0; Target = 0 }
        $copies = 0
        try {
            $rates = Get-GridFrameRates $settings $grid.Extension
            if ($grid.Check.Checked) { $copies = Get-Integer $settings.Clone 'Frame copies' 0 2147483647 }
        } catch { }
        $elapsedFrame = [long][Math]::Floor($previewClock.Elapsed.TotalSeconds * $rates.Target)
        $previewPlayback.SidebarFrame = $elapsedFrame
        $visibleImages = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $brush = New-Object Drawing.SolidBrush($color)
        $graphicsState = $graphics.Save()
        try {
            $graphics.SetClip([Drawing.Rectangle]::new(0, $miniCardStart, ($cardWidth + 14),
                [Math]::Max(1, $canvas.ClientSize.Height - $miniCardStart)))
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
            $firstBatch = [int][Math]::Floor($smallScroll.Value / $miniCardHeight)
            for ($batchIndex = $firstBatch; $batchIndex -lt $previewCache.Batches.Count -and $cardTop -lt $canvas.ClientSize.Height; $batchIndex++) {
                $batch = $previewCache.Batches[$batchIndex]
                $names = $batch.Names
                Set-NativePreviewRates $rates $batch
                $elapsedFrame = [long][Math]::Floor($previewClock.Elapsed.TotalSeconds * $rates.Target)
                $brush.Color = if ($individualGif.Checked) { ConvertFrom-GridHex $batch.Options.Background } else { $color }
                $label = 'Grid ' + (Format-GridNumber ($batchIndex + 1) $previewCache.Batches.Count)
                $cardInk = $ink
                if ($batchIndex -eq $previewCache.Selected) {
                    $graphics.FillRectangle([Drawing.SystemBrushes]::Highlight, [single]3, [single]$cardTop,
                        [single]($cardWidth + 8), [single]($miniCardHeight - 4))
                    $cardInk = [Drawing.SystemBrushes]::HighlightText
                }
                $checkState = if ($batch.Options.Export) { [Windows.Forms.VisualStyles.CheckBoxState]::CheckedNormal } else { [Windows.Forms.VisualStyles.CheckBoxState]::UncheckedNormal }
                [Windows.Forms.CheckBoxRenderer]::DrawCheckBox($graphics,[Drawing.Point]::new(7,($cardTop + 2)),$checkState)
                $graphics.DrawString($label, $font, $cardInk, 27, [single]($cardTop + 1))
                $left = 7 + ($cardWidth - $width * $scale) / 2
                $top = $cardTop + 21
                $graphics.FillRectangle($brush, [single]$left, [single]$top, [single]($width * $scale), [single]($height * $scale))
                if ($size * $scale -ge 3) {
                    foreach ($name in $names) { [void]$visibleImages.Add($name) }
                    if (-not $batch.ContainsKey('Cycle')) {
                        $frameCounts = @(foreach ($name in $names) {
                            $sourceImage = Get-GridMiniature $name
                            if ($sourceImage) { if ($detect.Checked -and !$sourceImage.Timing.Still) { Get-TimingTicks $sourceImage.Timing $batch.Clock } else { $sourceImage.Frames } }
                        })
                        try { $batch.Cycle = Get-GridCycle $frameCounts }
                        catch { $batch.Cycle = 1 }
                    }
                    try {
                        $plan = Get-GridFramePlan $rates $batch.Cycle
                        $loops = Get-GridVideoLoops $settings $grid.Extension
                        $total = (Get-GridVideoFrames $plan $loops $copies) + $copies
                        $frameInBatch = Get-GridSourceFrame $rates $plan ($elapsedFrame % $total) $loops
                    } catch { $frameInBatch = 0 }
                    for ($i = 0; $i -lt $names.Count; $i++) {
                        $item = Get-GridMiniature $names[$i]
                        if (-not $item) { continue }
                        try {
                            $frame = if ($detect.Checked) { Get-NativeFrame $item $frameInBatch $batch.Clock } else { [int]($frameInBatch % $item.Frames) }
                            if ($item.Frame -ne $frame) {
                                [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                                $item.Frame = $frame
                            }
                        } catch {
                            Close-GifSelectionImage $item
                            $previewCache.Miniatures[$names[$i]] = $null
                            continue
                        }
                        $sourceRect = Get-GridImageSourceRectangle $settings $item.Width $item.Height ([bool]$item.Timing.Still) $names[$i]
                        $longest = [Math]::Max($sourceRect.Width,$sourceRect.Height)
                        $w = [Math]::Max(1, [Math]::Round($size * $sourceRect.Width / $longest, [MidpointRounding]::AwayFromZero))
                        $h = [Math]::Max(1, [Math]::Round($size * $sourceRect.Height / $longest, [MidpointRounding]::AwayFromZero))
                        $dx = [Math]::Floor(($size - $w) * $settings.Horizontal.Tag / 2)
                        $dy = [Math]::Floor(($size - $h) * $settings.Vertical.Tag / 2)
                        $slot = $batch.Slots[$i]
                        $gifLeft = $extra + ($slot % $columns) * $tile + $pad + $dx
                        $gifTop = $extra + [Math]::Floor($slot / $columns) * $tile + $pad + $dy
                        $custom = $gifBackgrounds[(Get-GridInputKey $previewCache.Folder $names[$i])]
                        if ($custom.Enabled) {
                            $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $custom.Hex))
                            try { $graphics.FillRectangle($fill,[single]($left+($gifLeft-$dx)*$scale),[single]($top+($gifTop-$dy)*$scale),[single]($size*$scale),[single]($size*$scale)) } finally { $fill.Dispose() }
                        }
                        $destination = [Drawing.RectangleF]::new(($left + $gifLeft*$scale),($top + $gifTop*$scale),($w*$scale),($h*$scale))
                        $sourceBounds = [Drawing.RectangleF]::new($sourceRect.X,$sourceRect.Y,$sourceRect.Width,$sourceRect.Height)
                        $graphics.DrawImage($item.Image,$destination,$sourceBounds,[Drawing.GraphicsUnit]::Pixel)
                    }
                }
                $graphics.DrawRectangle([Drawing.SystemPens]::ControlDarkDark, [single]$left, [single]$top,
                    [single]($width * $scale), [single]($height * $scale))
                $cardTop += $miniCardHeight
            }
        } finally { $brush.Dispose(); $graphics.Restore($graphicsState) }
        foreach ($name in @($previewCache.Miniatures.Keys)) {
            if (-not $visibleImages.Contains($name)) {
                Close-GifSelectionImage $previewCache.Miniatures[$name]
                $previewCache.Miniatures.Remove($name)
            }
        }
    }

    $smallPreviews.Add_Paint({ param($sender, $eventArgs) Paint-GridMiniatures $sender $eventArgs.Graphics })
    $smallScroll.Add_ValueChanged({
        if (-not $sidebarScroll.Updating) { $sidebarScroll.Target = $smallScroll.Value }
        $smallPreviews.Invalidate()
    })
    $smallPreviews.Add_MouseEnter({ [void]$smallPreviews.Focus() })
    $smallPreviews.Add_MouseWheel({
        param($sender, $eventArgs)
        if (-not $smallScroll.Visible) { return }
        $sidebarScroll.Target = [Math]::Max(0, [Math]::Min($sidebarScroll.Maximum,
            $sidebarScroll.Target - $eventArgs.Delta * 0.45))
        $sidebarTimer.Start()
        if ($eventArgs -is [Windows.Forms.HandledMouseEventArgs]) { $eventArgs.Handled = $true }
    })
    $sidebarTimer.Add_Tick({
        $destination = [int][Math]::Round($sidebarScroll.Target)
        $distance = $destination - $smallScroll.Value
        if ($distance -eq 0) { $sidebarTimer.Stop(); return }
        $step = [Math]::Sign($distance) * [Math]::Max(1, [int][Math]::Ceiling([Math]::Abs($distance) * 0.28))
        $sidebarScroll.Updating = $true
        try { $smallScroll.Value += $step }
        finally { $sidebarScroll.Updating = $false }
    })
    $smallPreviews.Add_MouseClick({
        param($sender, $eventArgs)
        if ($eventArgs.Button -eq 'Left' -and $eventArgs.Y -ge $miniCardStart) {
            $index = [int][Math]::Floor(($eventArgs.Y - $miniCardStart + $smallScroll.Value) / $miniCardHeight)
            if ($index -lt $previewCache.Batches.Count) {
                $cardY = ($eventArgs.Y - $miniCardStart + $smallScroll.Value) % $miniCardHeight
                if ($eventArgs.X -ge 4 -and $eventArgs.X -lt 26 -and $cardY -lt 21) {
                    $options = $previewCache.Batches[$index].Options
                    $options.Export = !$options.Export
                    $commandView.Dirty = $true
                    Update-GridOutputFormat
                    $smallPreviews.Invalidate()
                    return
                }
                Set-MainGridPreview $index
                Update-GridPreviewSidebar
            }
        }
    })

    function Clear-GridImages {
        foreach ($item in $previewCache.Items) {
            if ($item) {
                $item.Image.Dispose()
                $item.Stream.Dispose()
            }
        }
        $previewCache.Items = @()
    }

    function Set-MainGridPreview([int]$index) {
        $previewCache.Selected = $index
        Update-ReelGridThumbnail
        $batch = if ($index -ge 0 -and $index -lt $previewCache.Batches.Count) { $previewCache.Batches[$index] }
        Show-BatchGifOptions $batch
        Request-EncodedPreview
        $names = if ($index -ge 0 -and $index -lt $previewCache.Batches.Count) {
            $previewCache.Batches[$index].Names
        }
        $names = @($names | Where-Object { $_ })
        $signatures = @(foreach ($name in $names) {
            $file = [IO.FileInfo](Get-GridInputPath $previewCache.Folder $name)
            "$name/$($file.Length)/$($file.LastWriteTimeUtc.Ticks)"
        })
        if (($signatures -join '|') -cne ($previewCache.ImageKeys -join '|')) {
            $previous = @{}
            for ($i=0; $i -lt $previewCache.Items.Count; $i++) { $previous[$previewCache.ImageKeys[$i]] = $previewCache.Items[$i] }
            $previewCache.Items = @(for ($i=0; $i -lt $names.Count; $i++) {
                $key = $signatures[$i]
                if ($previous[$key]) { $previous[$key]; $previous.Remove($key) }
                else { try { Get-GridImageInfo (Get-GridInputPath $previewCache.Folder $names[$i]) $true } catch { $null } }
            })
            foreach ($item in $previous.Values) { Close-GifSelectionImage $item }
            $previewCache.ImageKeys = $signatures
            $previewCache.Names = $names
        }
        $previewCache.Error = $previewCache.SourceError
        $previewCache.Cycle = 0
        if ($names.Count) {
            $counts = @($previewCache.Items | Where-Object { $_ } | ForEach-Object Frames)
            if ($counts.Count -ne $names.Count) {
                $previewCache.Error = 'At least one selected GIF could not be decoded.'
            } else {
                try { $previewCache.Cycle = if ($detect.Checked) { Get-TimingCycle @($previewCache.Items | ForEach-Object { $_.Timing }) $batch.Clock } else { Get-GridCycle $counts } }
                catch { $previewCache.Error = $_.Exception.Message }
            }
        }
        $preview.Invalidate()
        $smallPreviews.Invalidate()
    }

    function Refresh-GridImages {
        $previewTimer.Stop()
        $folder = $grid.Source.Text.Trim()
        try { if ($folder) { $folder = Get-FullPath $folder } } catch { $folder = '' }
        $batches = @()
        $previewCache.SourceError = ''
        $selectionCount.Visible = $false
        $selection = $grid.Settings.GifSelection
        if ($selection.Excluded.Count -and $selection.Folder -eq $folder.TrimEnd('\') -and [IO.Directory]::Exists($folder)) {
            try {
                $output = Get-FullPath $grid.Target.Text
                if (-not [IO.Path]::HasExtension($output)) { $output += $grid.Extension }
                $availableNames = @(Get-GridInputNames $folder $output ([int]::MaxValue) $splitIntoGrids.Checked)
                $availableNames = @(Expand-GridInputNames $availableNames $selection.Splits)
                $selectedCount = @($availableNames | Where-Object { -not $selection.Excluded.Contains($_) }).Count
                if ($selectedCount -lt $availableNames.Count) {
                    $selectionCount.Text = "$selectedCount of $($availableNames.Count) images currently selected"
                    $selectionCount.Visible = $true
                }
            } catch { }
        }
        try {
            $columns = Get-Integer $grid.Settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $grid.Settings.Rows 'Rows' 1 2147483647
            if ([IO.Directory]::Exists($folder)) {
                $size = Get-Integer $grid.Settings.Size 'Image size (px)' 1 32767
                $padding = Get-Integer $grid.Settings.Padding 'Padding (px)' 0 16383
                $tile = $size + 2 * $padding
                $outerExtra = Get-GridOuterExtra $grid.Settings $padding
                if ([long]$rows * $tile + 2 * $outerExtra -le 32767 -and [long]$columns * $tile + 2 * $outerExtra -le 32767) {
                    $outputPath = try { Get-FullPath $grid.Target.Text } catch { $null }
                    if ($outputPath -and -not [IO.Path]::HasExtension($outputPath)) { $outputPath += $grid.Extension }
                    $batches = @(Get-GridBatches $grid $folder $outputPath)
                    if (-not $batches.Count -and ($grid.Settings.GifSelection.Folder -eq $folder.TrimEnd('\') -and $grid.Settings.GifSelection.Excluded.Count)) {
                        $previewCache.SourceError = 'No images selected. Use Manage input images to include files.'
                    }
                }
            }
        } catch { $previewCache.SourceError = $_.Exception.Message }
        $folderChanged = $previewCache.Folder -ne $folder
        if ($folderChanged) {
            $previewCache.ImageKeys = @()
            $paletteCache.Clear()
            if (!$batches.Count) {
                $batchSession.Options.Clear()
                $batchSession.Folder = $folder
            }
        }

        if ($folderChanged) {
            Clear-GridImages
            $previewCache.Names = @()
            $previewCache.Folder = $folder
        }
        foreach ($key in @($previewCache.Miniatures.Keys)) {
            $item = $previewCache.Miniatures[$key]
            $file = [IO.FileInfo](Get-GridInputPath $folder $key)
            if (!$item -or !$file.Exists -or $item.Stamp -ne $file.LastWriteTimeUtc.Ticks -or $item.Length -ne $file.Length) {
                Close-GifSelectionImage $item
                $previewCache.Miniatures.Remove($key)
            }
        }
        $newSignature = ($batches | ForEach-Object { $_.Names -join '|' }) -join '||'
        if ($folderChanged -or $previewCache.BatchSignature -cne $newSignature) {
            if ($folderChanged) { Clear-GridMiniatures }
            $previewCache.BatchSignature = $newSignature
            $previewCache.Selected = 0
            $smallScroll.Value = 0
            $sidebarScroll.Target = 0
        }
        $previewCache.Batches = $batches
        try {
            $timings = @(foreach ($group in $batches) {
                $groupTiming = @(foreach ($name in $group.Names) {
                    [void](Get-GifBackground $folder $name)
                    (Get-GridPaletteInfo ([IO.FileInfo](Get-GridInputPath $folder $name))).Timing
                })
                $group.Clock = Get-NativeClock $groupTiming
                $groupTiming
            })
            $timings = @($timings | Where-Object { !$_.Still })
            $ratesFound = @($timings | Sort-Object { $_.Rate } | ForEach-Object { Format-GifRate $_ } | Select-Object -Unique)
            $grid.Settings.NativeClock = if ($timings.Count) { Get-NativeClock $timings }
            if ($detect.Checked) {
                $field = $grid.Settings.Fps
                $field.Text = if ($ratesFound.Count) { $ratesFound -join '; ' } else { [string]$startupSettings.fps }
                $field.Select(0,0)
                $validationTip.SetToolTip($field,$field.Text + ' FPS')
            }
            if ($rateList.Tag -ne ($ratesFound -join '|')) {
                foreach ($button in @($rateList.Controls)) { $button.Dispose() }
                $rateList.Tag = $ratesFound -join '|'
                if ($ratesFound.Count -gt 1) {
                    foreach ($rate in $ratesFound) {
                        $button = New-DetectedRateButton $rate
                        $button.Add_Click({ param($sender,$e)
                            $detect.Checked = $false
                            $grid.Settings.Fps.Text = $sender.Tag
                        })
                        $rateList.Controls.Add($button)
                    }
                }
                $mixedRates.Visible = $ratesFound.Count -gt 1
                $rateList.Visible = $ratesFound.Count -gt 1
                Update-OptionLayout
            }
        } catch { $previewCache.SourceError = $_.Exception.Message }
        $batchSession.SharedMatch = $null
        Set-MainGridPreview ([Math]::Min($previewCache.Selected, [Math]::Max(0, $batches.Count - 1)))
        Update-GridPreviewSidebar
        Reset-GridPreviewPlayback
        if ($previewCache.Cycle -or $batches.Count -gt 1) { $animationTimer.Start() } else { $animationTimer.Stop() }
    }

    function Reset-GridPreviewPlayback {
        $previewClock.Restart()
        $previewPlayback.Index = [long]0
        $previewPlayback.PaintedFrame = [long]-1
        $previewPlayback.Due = $null
    }

    function Step-GridPreview([double]$now) {
        # Advance only after the current frame has been painted, including the frame before the wrap.
        if ($previewPlayback.Total -le 1 -or $previewPlayback.PaintedFrame -ne $previewPlayback.Index -or
            $null -eq $previewPlayback.Due -or $now -lt $previewPlayback.Due) { return $false }
        $period = 1.0 / $previewPlayback.Fps
        $previewPlayback.Index = ($previewPlayback.Index + 1) % $previewPlayback.Total
        $previewPlayback.Due = [Math]::Max($previewPlayback.Due + $period,$now + $period/2)
        return $true
    }

    function Get-SelectedGridCommand($highlights = $null) {
        $source = $previewCache.Folder
        $index = $previewCache.Selected
        $batches = $previewCache.Batches
        if (!$batches.Count -or $index -lt 0 -or $index -ge $batches.Count) { throw 'Select a grid with input images first.' }
        $target = Get-FullPath $grid.Target.Text
        if (![IO.Path]::GetExtension($target)) { $target += $grid.Extension }
        if ([IO.Path]::GetExtension($target) -ne $grid.Extension) { throw "The output file must have the extension $($grid.Extension)." }
        Assert-OutputFilename $target
        $output = $target
        $batch = $batches[$index]
        if ($splitIntoGrids.Checked) {
            $filename = if ($keepGridNumbers.Checked) { Get-NumberedGridFilename $target ($index + 1) $batches.Count }
            else {
                $included = @($batches | Where-Object { $_.Options.Export }).Count + [int](!$batch.Options.Export)
                $position = 1
                for ($i=0; $i -lt $index; $i++) { if ($batches[$i].Options.Export) { $position++ } }
                Get-NumberedGridFilename $target $position $included
            }
            $output = Join-Path ([IO.Path]::GetDirectoryName($target)) $filename
        }
        $options = if ($individualGif.Checked) { $batch.Options } else { $batchSession.Shared }
        $match = if (!$individualGif.Checked -and $grid.Extension -eq '.gif') { $batchSession.SharedMatch }
        $arguments = @(Get-Arguments $grid $source $output $target $batch.Names $options $match -gridSlots $batch.Slots)
        $rawTokens = @($ffmpeg; Get-FFmpegProcessArguments $arguments)
        $tokens = @($rawTokens | ForEach-Object {
            if ($_ -match '^[a-z0-9_.:/\\@=+\-]+$') { $_ } else { Quote-Argument $_ }
        })
        $command = $tokens -join ' '
        if ($null -ne $highlights) {
            $offsets = [int[]]::new($tokens.Count)
            for ($i=1; $i -lt $tokens.Count; $i++) { $offsets[$i] = $offsets[$i-1] + $tokens[$i-1].Length + 1 }
            $begin = $tokens.Count - $arguments.Count
            $imageIndex = 0
            for ($i=$begin; $i -lt $tokens.Count -and $rawTokens[$i] -ne '-filter_complex'; $i++) {
                if ($rawTokens[$i] -ne '-i') { continue }
                $i++
                $highlights.Add(@{ Start=$offsets[$begin]; Length=$offsets[$i]+$tokens[$i].Length-$offsets[$begin]; Image=$imageIndex })
                $begin = $i + 1
                $imageIndex++
            }
            $filterStart = $offsets[$begin+1]
            for ($i=0; $i -lt $imageIndex; $i++) {
                $start = $command.IndexOf("[${i}:v]",$filterStart,[StringComparison]::Ordinal)
                if ($start -lt 0) { continue }
                $tile = "[tile$i]"
                $end = $command.IndexOf($tile,$start,[StringComparison]::Ordinal)
                if ($end -lt 0) { continue }
                $filterStart = $end + $tile.Length
                $highlights.Add(@{ Start=$start; Length=$filterStart-$start; Image=$i })
            }
        }
        return $command
    }

    function Initialize-CommandDiff {
        if ('GridCommandDiff' -as [type]) { return }
        $source = @"
using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

public static class GridCommandDiff {
    public sealed class Change {
        public int Start;
        public int Length;
        public bool Removed;
    }
    private static readonly Regex Token = new Regex(@"[A-Za-z_]+|[0-9]+|\s+|.", RegexOptions.Singleline);
    private static bool Same(MatchCollection a,int i,MatchCollection b,int j) {
        return a[i].Value == b[j].Value;
    }
    public static Change[] Compare(string previous,string current) {
        var before=Token.Matches(previous);
        var after=Token.Matches(current);
        var changes=new List<Change>();
        int old=0,newer=0,endOld=before.Count,endNew=after.Count;
        while(old<endOld && newer<endNew && Same(before,old,after,newer)) {old++;newer++;}
        while(endOld>old && endNew>newer && Same(before,endOld-1,after,endNew-1)) {endOld--;endNew--;}
        while(old<endOld || newer<endNew) {
            if(old<endOld && newer<endNew && Same(before,old,after,newer)) {old++;newer++;continue;}
            int nextOld=endOld,nextNew=endNew,best=49;
            for(int i=old;i<endOld && i-old<24;i++) {
                for(int j=newer;j<endNew && j-newer<24;j++) {
                    int cost=i-old+j-newer;
                    if(cost==0 || cost>=best || !Same(before,i,after,j)) continue;
                    if(i+1<endOld && j+1<endNew && !Same(before,i+1,after,j+1)) continue;
                    if(i+2<endOld && j+2<endNew && !Same(before,i+2,after,j+2)) continue;
                    nextOld=i;nextNew=j;best=cost;
                }
            }
            int start=newer<after.Count ? after[newer].Index : current.Length;
            int finish=nextNew<after.Count ? after[nextNew].Index : current.Length;
            bool removed=nextOld>old && nextNew==newer;
            if(removed && finish==start && current.Length>0) {
                if(start==current.Length) start--;
                finish=start+1;
            }
            changes.Add(new Change { Start=start,Length=finish-start,Removed=removed });
            old=nextOld;newer=nextNew;
        }
        return changes.ToArray();
    }
}
"@
        Add-Type -TypeDefinition $source
    }

    function Paint-GridCommandText {
        $field = $commandView.Field
        $start = [Math]::Min($field.SelectionStart,$commandView.Text.Length)
        $length = [Math]::Min($field.SelectionLength,$commandView.Text.Length-$start)
        if ($field.Text -cne $commandView.Text) { $field.Text = $commandView.Text }
        $foreground = @('#003B75','#704100','#4C286F','#005557','#653446')
        $background = @('#DFEDFF','#FFF0D0','#EFE5FC','#DDF5F2','#F9E5EB')
        $field.SelectAll()
        $field.SelectionColor = $field.ForeColor
        $field.SelectionBackColor = $field.BackColor
        foreach ($span in $commandView.Highlights) {
            $index = $span.Image % $foreground.Count
            $field.Select($span.Start,$span.Length)
            $field.SelectionColor = [Drawing.ColorTranslator]::FromHtml($foreground[$index])
            $field.SelectionBackColor = [Drawing.ColorTranslator]::FromHtml($background[$index])
        }
        foreach ($span in $commandView.Flash) {
            if (!$span.Length) { continue }
            $field.Select($span.Start,$span.Length)
            $color = if ($span.Removed) { '#FFDCBD' } else { '#FFF08A' }
            $field.SelectionBackColor = [Drawing.ColorTranslator]::FromHtml($color)
        }
        $field.Select($start,$length)
        $field.ScrollToCaret()
    }

    function Update-GridCommandWindow {
        if (!$commandView.Dialog -or $commandView.Dialog.IsDisposed) { return }
        $now = [DateTime]::UtcNow
        if ($commandView.Flash.Count -and $now -ge $commandView.FlashUntil) {
            $commandView.Flash = @()
            if ($commandView.Copy.Enabled) { $commandView.Status.Text = '' }
            Paint-GridCommandText
        }
        if (!$commandView.Dirty -or $previewTimer.Enabled) { return }
        $commandView.Dirty = $false
        try {
            $highlights = [Collections.Generic.List[object]]::new()
            $next = Get-SelectedGridCommand $highlights
            if ($commandView.Text -cne $next) {
                if ($commandView.Text) {
                    Initialize-CommandDiff
                    $commandView.Flash = @([GridCommandDiff]::Compare($commandView.Text,$next))
                    $commandView.FlashUntil = $now.AddMilliseconds(1200)
                }
                $commandView.Text = $next
                $commandView.Highlights = $highlights
                Paint-GridCommandText
            }
            $commandView.Copy.Enabled = $true
            $commandView.Copy.Text = 'Copy'
            $commandView.Status.Text = if ($commandView.Flash | Where-Object Removed) { 'Command updated. Orange marks a removal.' }
                elseif ($commandView.Flash.Count) { 'Command updated.' } else { '' }
        } catch {
            $commandView.Copy.Enabled = $false
            $commandView.Status.Text = $_.Exception.Message
        }
    }

    function Show-GridCommandDialog {
        if ($commandView.Dialog -and !$commandView.Dialog.IsDisposed) {
            $commandView.Dialog.Activate()
            return
        }
        $dialog = New-Object Windows.Forms.Form
        $dialog.Text = "FFmpeg command - $appTitle"
        $dialog.StartPosition = 'CenterParent'; $dialog.ShowIcon = $false
        $dialog.TopMost = $true; $dialog.ShowInTaskbar = $false
        $dialog.ClientSize = [Drawing.Size]::new(760,300)
        $dialog.MinimumSize = [Drawing.Size]::new(380,200)
        $dialog.Padding = '14,14,14,12'
        $field = New-Object Windows.Forms.RichTextBox
        $field.Multiline = $true; $field.ReadOnly = $true; $field.DetectUrls = $false
        $field.WordWrap = $true; $field.ScrollBars = 'Vertical'; $field.HideSelection = $false
        $field.Dock = 'Fill'; $field.Font = $frameFont
        $field.BackColor = [Drawing.ColorTranslator]::FromHtml('#F8FAFC')
        $field.ForeColor = [Drawing.ColorTranslator]::FromHtml('#17212F')
        $dialog.Controls.Add($field)
        $footer = New-Object Windows.Forms.Panel
        $footer.Dock = 'Bottom'; $footer.Height = 40; $footer.Padding = '0,8,0,0'
        $commandStatus = New-Object Windows.Forms.Label
        $commandStatus.Dock = 'Fill'; $commandStatus.TextAlign = 'MiddleLeft'; $commandStatus.AutoEllipsis = $true
        $footer.Controls.Add($commandStatus)
        $copy = New-Object Windows.Forms.Button
        $copy.Text = 'Copy'; $copy.Width = 100; $copy.Dock = 'Right'
        $copy.Add_Click({
            try {
                $value = if ($field.SelectionLength) { $field.SelectedText } else { $field.Text }
                [Windows.Forms.Clipboard]::SetText($value)
                $copy.Text = 'Copied'
            } catch { [void][Windows.Forms.MessageBox]::Show($dialog,$_.Exception.Message,'Clipboard') }
        }.GetNewClosure())
        $field.Add_KeyDown({
            param($sender,$eventArgs)
            if ($eventArgs.Control -and $eventArgs.KeyCode -eq 'A') {
                $sender.SelectAll(); $eventArgs.SuppressKeyPress = $true
            }
        })
        $footer.Controls.Add($copy)
        $dialog.Controls.Add($footer)
        $commandView.Dialog = $dialog
        $commandView.Field = $field
        $commandView.Copy = $copy
        $commandView.Status = $commandStatus
        $commandView.Text = ''
        $commandView.Flash = @()
        $commandView.Dirty = $true
        $dialog.Add_FormClosed({
            $commandTimer.Stop()
            $commandView.Dialog = $null
            $commandView.Field = $null
        })
        $dialog.Show($form)
        Update-GridCommandWindow
        $commandTimer.Start()
    }

    function Test-DarkPreviewColor([Drawing.Color]$color,[Drawing.Color]$underlay) {
        $alpha = $color.A / 255.0
        $red, $green, $blue = foreach ($channel in 'R','G','B') {
            $value = ($color.$channel * $alpha + $underlay.$channel * (1-$alpha)) / 255.0
            if ($value -le 0.04045) { $value / 12.92 }
            else { [Math]::Pow(($value + 0.055) / 1.055, 2.4) }
        }
        return ((0.2126 * $red + 0.7152 * $green + 0.0722 * $blue) -lt 0.179)
    }

    function Get-GridMeasureLayout($measures, [double]$startX, [double]$scale, [double]$canvasWidth) {
        $placed = New-Object 'Collections.Generic.List[object]'
        foreach ($measure in $measures) {
            $left = $startX + $measure.Start * $scale
            $right = $startX + $measure.End * $scale
            $textWidth = $measure.TextWidth
            $candidates = @(($right + 6), ($left - $textWidth - 6)) | Where-Object { $_ -ge 5 -and $_ + $textWidth -le $canvasWidth - 5 }
            if (-not $candidates) {
                $candidates = @([Math]::Max(5, [Math]::Min(($left + $right - $textWidth) / 2, $canvasWidth - $textWidth - 5)))
            }
            $position = $null
            for ($lane = 0; $null -eq $position; $lane++) {
                foreach ($labelX in $candidates) {
                    $first = [Math]::Min($left, $labelX)
                    $last = [Math]::Max($right, $labelX + $textWidth)
                    $overlap = $placed | Where-Object { $_.Lane -eq $lane -and $first -lt $_.Last + 10 -and $last -gt $_.First - 10 } | Select-Object -First 1
                    if (-not $overlap) {
                        $position = @{ Text = $measure.Text; Left = $left; Right = $right
                            LabelX = $labelX; LabelAbove = $labelX -lt $right -and $labelX + $textWidth -gt $left
                            First = $first; Last = $last; Lane = $lane }
                        $placed.Add($position)
                        break
                    }
                }
            }
        }
        $placed
    }

    function Draw-GridPreviewMeasure($graphics, $font, $measure, [single]$y) {
        $pen = [Drawing.SystemPens]::ControlDarkDark
        $left = [single]$measure.Left
        $right = [single]$measure.Right
        $graphics.DrawLine($pen, $left, $y, $right, $y)
        $graphics.DrawLine($pen, $left, ($y - 3), $left, ($y + 3))
        $graphics.DrawLine($pen, $right, ($y - 3), $right, ($y + 3))
        $labelY = if ($measure.LabelAbove) { $y - $font.Height - 3 } else { $y - $font.Height / 2 }
        $labelWidth = $graphics.MeasureString($measure.Text, $font).Width
        $graphics.FillRectangle([Drawing.SystemBrushes]::Window, [single]($measure.LabelX - 1), [single]$labelY,
            [single]($labelWidth + 2), [single]$font.Height)
        $graphics.DrawString($measure.Text, $font, [Drawing.SystemBrushes]::WindowText, [single]$measure.LabelX, [single]$labelY)
    }

    function Draw-GridPreviewGuides($graphics, $measures, [double]$measureY, [int]$lineHeight, [double]$gridTop) {
        $starts = @{}
        foreach ($measure in $measures) {
            $top = $measureY + $measure.Lane * $lineHeight + 4
            foreach ($edge in $measure.Left, $measure.Right) {
                $x = [int][Math]::Round($edge)
                if (-not $starts.ContainsKey($x) -or $starts[$x] -gt $top) { $starts[$x] = $top }
            }
        }

        foreach ($x in $starts.Keys) {
            for ($dotY = [int][Math]::Ceiling($starts[$x]); $dotY -lt $gridTop; $dotY += 4) {
                $graphics.FillRectangle([Drawing.SystemBrushes]::GrayText, [int]$x, $dotY, 1, 1)
            }
        }
    }

    function Paint-GridPreview($canvas, $graphics) {
        $previousTotal = $previewPlayback.Total
        $previewPlayback.Total = [long]0
        $hideGuides = $exportView.Mouse -or $exportView.Keyboard
        $showEncoded = $false
        $font = $canvas.Font
        $ink = [Drawing.SystemBrushes]::WindowText
        try {
            $settings = $grid.Settings
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $size = Get-Integer $settings.Size 'Image size (px)' 1 32767
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 16383
        } catch {
            $canvas.AccessibleDescription = $_.Exception.Message
            $graphics.DrawString($_.Exception.Message, $font, $ink, 10, 10)
            return
        }
        $cell = $size + 2 * $pad
        $outerExtra = Get-GridOuterExtra $settings $pad
        $outerPadding = $pad + $outerExtra
        $width = [long]$columns * $cell + 2 * $outerExtra
        $height = [long]$rows * $cell + 2 * $outerExtra
        $gap = 2 * $pad
        $dimensions = "Video: $width x $height px"
        $tileInfo = "Tile: $cell x $cell px  |  GIF area: $size x $size px"
        $padInfo = "Padding: $pad px  |  Gap: $gap px  |  Outer padding: $outerPadding px"
        $frameInfo = if ($previewCache.Error) { $previewCache.Error } else { 'Select an input folder to play the preview.' }
        $frameIndex = [long]0
        $videoFrame = [long]0
        if ($previewCache.Cycle) {
            try {
                $rates = Get-GridFrameRates $settings $grid.Extension
                Set-NativePreviewRates $rates $previewCache.Batches[$previewCache.Selected]
                $plan = Get-GridFramePlan $rates $previewCache.Cycle
                $copies = if ($grid.Check.Checked) { Get-Integer $settings.Clone 'Frame copies' 0 2147483647 } else { 0 }
                $loops = Get-GridVideoLoops $settings $grid.Extension
                $videoTotal = (Get-GridVideoFrames $plan $loops $copies) + $copies
                $showEncoded = $previewMode.Checked -and $encoded.Image -and !$encoded.Updated -and $encoded.Frames -gt 0
                $total = if ($showEncoded) { $encoded.Frames } else { $videoTotal }
                if (!$previousTotal -or $previewPlayback.Fps -ne $rates.Target) { Reset-GridPreviewPlayback }
                if ($previewPlayback.Index -ge $total) { $previewPlayback.Index %= $total }
                $previewPlayback.Fps = $rates.Target
                $previewPlayback.Total = $total
                $frameIndex = $previewPlayback.Index
                $videoFrame = Get-GridSourceFrame $rates $plan $frameIndex $loops
                $previewPlayback.PaintedFrame = $frameIndex
                if ($null -eq $previewPlayback.Due) { $previewPlayback.Due = $previewClock.Elapsed.TotalSeconds + 1.0 / $rates.Target }
                $displayRate = if ($rates.Numerator -and $rates.Denominator -gt 1 -and !$settings.Interpolate.Checked) { "$($rates.Numerator)/$($rates.Denominator)" } else { $rates.Target }
                $digits = ([string]$total).Length
                $current = ($frameIndex + 1).ToString("D$digits")
                $frameInfo = "Frame $current / $total  |  $displayRate FPS output  |  $($previewCache.Names.Count) images"
                if ($settings.Interpolate.Checked) { $frameInfo += '  |  Interpolated on export' }
                if ($copies) { $frameInfo += "  |  $copies cloned" }
                $loopTime = Format-GridDuration ($plan.OutputFrames / $rates.Target)
                $videoTime = Format-GridDuration ($videoTotal / $rates.Target)
                $medium = if ($grid.Extension -eq '.gif') { 'GIF' } else { 'Video' }
                $durationInfo = "Loop: $loopTime  |  ${medium}: $videoTime"
                if ($loops -gt 1) { $durationInfo += " ($loops loops)" }
            } catch { $frameInfo = $_.Exception.Message }
        }
        $encodedInfo = if ($showEncoded) {
            $frameInfo = $frameInfo.Replace('  |  Interpolated on export','')
            if ($encoded.Frames -lt $videoTotal) { "$($encoded.Message) (sample)" } else { $encoded.Message }
        } elseif ($previewCache.Cycle -and !$previewCache.Error) {
            if (!$previewMode.Checked) { 'Source preview' }
            elseif ($encoded.Updated -or $encoded.Process) { 'Rendering preview...' }
            else { 'Source preview (render unavailable)' }
        }
        if ($previewCache.Batches.Count -gt 1) { $frameInfo = "Grid $(Format-GridNumber ($previewCache.Selected + 1) $previewCache.Batches.Count)  |  $frameInfo" }
        $sizeInfo = if ($previewCache.Cycle -and !$previewCache.Error) {
            if ($encoded.SizeText -and !$encoded.Updated) { $encoded.SizeText }
            elseif ($encoded.Updated -or $encoded.Process) { 'Estimating export size...' }
            elseif ($encoded.Message -like 'Export size unavailable:*') { 'Export size unavailable' }
        }
        $canvas.AccessibleDescription = "$dimensions. $tileInfo. $padInfo. $frameInfo $sizeInfo $encodedInfo $durationInfo"
        if ($encoded.Message -like 'Export size unavailable:*') { $canvas.AccessibleDescription += " $($encoded.Message)" }
        if ($width -gt 32767 -or $height -gt 32767) {
            $canvas.AutoScrollMinSize = [Drawing.Size]::Empty
            $graphics.DrawString($frameInfo, $font, $ink, 10, 8)
            $graphics.DrawString($dimensions, $font, $ink, 10, 29)
            $graphics.DrawString('Each output dimension must be 32,767 px or less.', $font, [Drawing.Brushes]::Firebrick, 10, 49)
            return
        }

        $measureLineHeight = $font.Height + 4
        $gifColumn = if ($columns -gt 1) { [Math]::Max(1, [Math]::Floor(($columns - 1) / 2)) } else { 0 }
        $gifStart = $outerExtra + $gifColumn * $cell + $pad
        $measures = @(
            @{ Text = "Tile: $cell px"; Start = $outerExtra; End = $outerExtra + $cell }
            @{ Text = "GIF area: $size px"; Start = $gifStart; End = $gifStart + $size }
        )
        if ($pad -gt 0) {
            $padStart = $outerExtra + [Math]::Floor(($columns - 1) * 0.7) * $cell
            $measures += @{ Text = "Padding: $pad px"; Start = $padStart; End = $padStart + $pad }
            if ($columns -gt 1 -or $rows -gt 1) {
                $gapStart = if ($columns -gt 1) { $outerExtra + ($columns - 1) * $cell - $pad } else { $outerExtra }
                $measures += @{ Text = "Gap: $gap px"; Start = $gapStart; End = $gapStart + $gap }
            }
            $measures += @{ Text = "Outer padding: $outerPadding px"; Start = $width - $outerPadding; End = $width }
        }
        foreach ($measure in $measures) {
            $measure.TextWidth = $graphics.MeasureString($measure.Text, $font).Width
        }
        $color = [Drawing.SystemColors]::ControlDark
        $colorLabel = 'Invalid color'
        try {
            $hex = Get-Color $settings.Color
            $colorLabel = '#' + $hex.Substring(2).ToUpperInvariant()
            $color = ConvertFrom-GridHex $colorLabel
        } catch { }
        $darkBackground = Test-DarkPreviewColor $color $canvas.BackColor

        $gridLine = if ($darkBackground) { [Drawing.Pens]::White } else { [Drawing.Pens]::Black }
        $swatchGap = 9
        # Allocate the image before reserving space for any annotations.
        $minScale = 100.0 / [Math]::Min($width,$height)
        $headerLines = [Collections.Generic.List[string]]::new()
        $headerLine = $frameInfo
        foreach ($part in $sizeInfo,$encodedInfo,$durationInfo) {
            if (!$part) { continue }
            $combined = "$headerLine  |  $part"
            if ($graphics.MeasureString($combined,$frameFont).Width -gt $canvas.ClientSize.Width - 8) {
                $headerLines.Add($headerLine)
                $headerLine = $part
            } else { $headerLine = $combined }
        }
        $headerLines.Add($headerLine)
        $header = $headerLines.Count * ($frameFont.Height + 2) + 8
        $showSwatch = $measureOptions.Controls[2].Checked
        $minSwatchSpace = if ($showSwatch) { 16 + $swatchGap } else { 0 }
        $minWidth = [int][Math]::Ceiling($width * $minScale) + 8 + $minSwatchSpace
        $minHeight = [int][Math]::Ceiling($height * $minScale) + 2*$header
        $minimum = [Drawing.Size]::new($minWidth,$minHeight)
        if ($canvas.AutoScrollMinSize -ne $minimum) { $canvas.AutoScrollMinSize = $minimum }
        $canvasWidth = [Math]::Max($canvas.ClientSize.Width,$minWidth)
        $canvasHeight = [Math]::Max($canvas.ClientSize.Height,$minHeight)
        $offset = $canvas.AutoScrollPosition
        $graphics.TranslateTransform($offset.X,$offset.Y)
        $lineY = 4
        foreach ($lineText in $headerLines) {
            $graphics.DrawString($lineText,$frameFont,$ink,4,$lineY)
            $lineY += $frameFont.Height + 2
        }
        # Center the image in a symmetric plot area. Annotations use the free space around it.
        $showOverall = $measureOptions.Controls[0].Checked
        $showDetails = $measureOptions.Controls[1].Checked
        $sideBudget = if ($showOverall) { 48 } else { 4 }
        $verticalBudget = if ($showDetails) { 82 } elseif ($showOverall) { [Math]::Max(40,$header) } else { $header }
        $sideMargin = [Math]::Min($sideBudget,[Math]::Max(4,($canvasWidth - $minSwatchSpace - $width * $minScale) / 2))
        $verticalMargin = [Math]::Max($header,[Math]::Min($verticalBudget,($canvasHeight - $height * $minScale) / 2))
        $availableWidth = $canvasWidth - 2*$sideMargin
        $heightScale = ($canvasHeight - 2*$verticalMargin) / $height
        $swatchWidth = 0
        $swatchSpace = 0
        if ($showSwatch) {
            $withSwatchScale = [Math]::Min($heightScale,($availableWidth - $swatchGap) / ($width + 100))
            $swatchWidth = [Math]::Min(74,[Math]::Max(16,100*$withSwatchScale))
            $swatchWidth = [Math]::Min($swatchWidth,$availableWidth - $width*$minScale - $swatchGap)
            $swatchSpace = $swatchWidth + $swatchGap
        }
        $scale = [Math]::Max($minScale,[Math]::Min($heightScale,($availableWidth - $swatchSpace) / $width))
        $x = ($canvasWidth - $width * $scale - $swatchSpace) / 2
        $y = ($canvasHeight - $height * $scale) / 2
        $showDimensions = $showOverall -and $x -ge 35 -and ($canvasHeight - $y - $height*$scale) -ge 29
        $maxRows = [Math]::Max(0,[Math]::Floor(($y - $header - 12) / $measureLineHeight))
        $measureLayout = @()
        if (!$hideGuides -and $maxRows -and $showDetails) { $measureLayout = @(Get-GridMeasureLayout $measures $x $scale $canvasWidth | Where-Object { $_.Lane -lt $maxRows }) }
        $usedRows = if ($measureLayout.Count) { 1 + ($measureLayout | ForEach-Object Lane | Measure-Object -Maximum).Maximum } else { 0 }
        $step = $cell * $scale
        $inset = $pad * $scale
        $inner = $size * $scale
        $right = $x + $width * $scale
        $bottom = $y + $height * $scale
        $line = [Drawing.SystemPens]::ControlDarkDark
        $gridX = $x + $outerExtra * $scale
        $gridY = $y + $outerExtra * $scale
        $measureY = $y - 12 - $usedRows * $measureLineHeight
        if (!$hideGuides) {
            Draw-GridPreviewGuides $graphics $measureLayout $measureY $measureLineHeight $y
            foreach ($measure in $measureLayout) {
                Draw-GridPreviewMeasure $graphics $font $measure ($measureY + $measure.Lane * $measureLineHeight)
            }
        }
        if ($showDimensions -and !$hideGuides) {
            $widthLabel = "$width px"
            $widthLabelSize = $graphics.MeasureString($widthLabel, $font)
            $widthLabelX = $x + [Math]::Max(0, ($right - $x - $widthLabelSize.Width) / 2)
            $graphics.DrawString($widthLabel, $font, $ink, [single]$widthLabelX, [single]($bottom + 14))
            $graphics.DrawLine($line, [single]$x, [single]($bottom + 9), [single]$right, [single]($bottom + 9))
            $graphics.DrawLine($line, [single]$x, [single]($bottom + 5), [single]$x, [single]($bottom + 13))
            $graphics.DrawLine($line, [single]$right, [single]($bottom + 5), [single]$right, [single]($bottom + 13))
            $graphics.DrawLine($line, [single]($x - 9), [single]$y, [single]($x - 9), [single]$bottom)
            $graphics.DrawLine($line, [single]($x - 13), [single]$y, [single]($x - 5), [single]$y)
            $graphics.DrawLine($line, [single]($x - 13), [single]$bottom, [single]($x - 5), [single]$bottom)
            $heightLabel = "$height px"
            $heightLabelWidth = $graphics.MeasureString($heightLabel, $font).Width
            $origin = $graphics.Save()
            try {
                $labelBottom = [Math]::Min($canvas.ClientSize.Height - 3, ($y + $bottom + $heightLabelWidth) / 2)
                $graphics.TranslateTransform([single]($x - 31), [single]$labelBottom)
                $graphics.RotateTransform(-90)
                $graphics.DrawString($heightLabel, $font, $ink, [single]0, [single]0)
            } finally { $graphics.Restore($origin) }
        }
        $swatchX = $right + $swatchGap
        $brush = New-Object Drawing.SolidBrush($color)
        try {
            if (!$showEncoded) { $graphics.FillRectangle($brush, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y)) }
            if ($showSwatch -and !$hideGuides) { $graphics.FillRectangle($brush, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y)) }
        } finally { $brush.Dispose() }
        if ($showEncoded) {
            $index = [int]$frameIndex
            if ($encoded.RawStream) { Read-VideoPreviewFrame $index }
            else { [void]$encoded.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time,$index) }
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
            $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
            $graphics.DrawImage($encoded.Image,[Drawing.RectangleF]::new($x,$y,$right-$x,$bottom-$y))
        }
        if (!$hideGuides -and $outerExtra -gt 0) {
            $graphics.DrawRectangle($gridLine, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
        }
        if ($showSwatch -and !$hideGuides) {
            $graphics.DrawRectangle($line, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y))
            if ($showDimensions -and $canvasWidth - ($widthLabelX + $widthLabelSize.Width) -gt 80) {
                $graphics.DrawString($colorLabel, $font, $ink, [single][Math]::Min($swatchX, $canvasWidth - 75), [single]($bottom + 14))
            }
        }
        # Below three display pixels per tile, individual slots cannot be drawn legibly.
        if ($hideGuides -and $showEncoded) { return }
        if ($step -lt 3 -and !$hideGuides) {
            $graphics.DrawRectangle($line, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
            $graphics.DrawString("$columns columns x $rows rows", $font, $ink, 10, [single]($y + 20))
            return
        }
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half

        $clip = $graphics.VisibleClipBounds
        $firstRow = [Math]::Max(0,[Math]::Floor(($clip.Top - $gridY) / $step))
        $firstColumn = [Math]::Max(0,[Math]::Floor(($clip.Left - $gridX) / $step))
        $lastRow = [Math]::Min($rows,[Math]::Ceiling(($clip.Bottom - $gridY) / $step))
        $lastColumn = [Math]::Min($columns,[Math]::Ceiling(($clip.Right - $gridX) / $step))
        $layout = Get-GridTileLayout $settings $columns $rows
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        for ($row = $firstRow; $row -lt $lastRow; $row++) {
            for ($column = $firstColumn; $column -lt $lastColumn; $column++) {
                $left = $gridX + $column * $step
                $top = $gridY + $row * $step
                $slot = [long]$row * $columns + $column
                $index = if ($batch) { $batch.SlotToImage[$slot] }
                $item = if ($null -ne $index -and $index -lt $previewCache.Items.Count) { $previewCache.Items[$index] }
                if (!$showEncoded -and $item -and $inner -ge 5) {
                    $custom = $gifBackgrounds[(Get-GridInputKey $previewCache.Folder $previewCache.Names[$index])]
                    if ($custom.Enabled) {
                        $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $custom.Hex))
                        try { $graphics.FillRectangle($fill,[single]($left+$inset),[single]($top+$inset),[single]$inner,[single]$inner) } finally { $fill.Dispose() }
                    }
                    $frame = if ($detect.Checked) { Get-NativeFrame $item $videoFrame $batch.Clock } else { [int]($videoFrame % $item.Frames) }
                    if ($item.Frame -ne $frame) {
                        [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                        $item.Frame = $frame
                    }
                    $sourceRect = Get-GridImageSourceRectangle $settings $item.Width $item.Height ([bool]$item.Timing.Still) $previewCache.Names[$index]
                    $longest = [Math]::Max($sourceRect.Width,$sourceRect.Height)
                    $w = [Math]::Max(1, [Math]::Round($size * $sourceRect.Width / $longest, [MidpointRounding]::AwayFromZero))
                    $h = [Math]::Max(1, [Math]::Round($size * $sourceRect.Height / $longest, [MidpointRounding]::AwayFromZero))
                    $dx = [Math]::Floor(($size - $w) * $settings.Horizontal.Tag / 2)
                    $dy = [Math]::Floor(($size - $h) * $settings.Vertical.Tag / 2)
                    $rect = [Drawing.Rectangle]::new(
                        [int]($left + ($pad + $dx) * $scale),
                        [int]($top + ($pad + $dy) * $scale),
                        [Math]::Max(1, [int]($w * $scale)), [Math]::Max(1, [int]($h * $scale)))
                    $graphics.DrawImage($item.Image,$rect,$sourceRect,[Drawing.GraphicsUnit]::Pixel)
                } elseif (!$hideGuides -and !$previewCache.Names.Count -and !($layout.Blocked -and $layout.Blocked.Contains($slot))) {
                    $graphics.FillRectangle([Drawing.Brushes]::WhiteSmoke, [single]($left + $inset), [single]($top + $inset), [single]$inner, [single]$inner)
                    if ($inner -ge 30) {
                        $graphics.DrawString('GIF', $font, $ink, [single]($left + $step/2 - 10), [single]($top + $step/2 - 7))
                    }
                }
                if ($hideGuides) { continue }
                $graphics.DrawRectangle($gridLine, [single]$left, [single]$top, [single]$step, [single]$step)
                if ($inset -ge 2 -and $inner -ge 3) {
                    $graphics.DrawRectangle($gridLine, [single]($left + $inset),
                        [single]($top + $inset), [single]$inner, [single]$inner)
                }
            }
        }

    }

    $preview.Add_Paint({ param($sender, $eventArgs) Paint-GridPreview $sender $eventArgs.Graphics })
    $preview.Add_SizeChanged({ $preview.Invalidate() })
    function Update-GridOutputFormat {
        $colors = @($grid.Settings.Color.Text)
        if ($individualGif.Checked) {
            $colors += @($previewCache.Batches | Where-Object { $_.Options.Export } | ForEach-Object { $_.Options.Background })
        }
        $requiresAlpha = $false
        foreach ($value in $colors) {
            if (([string]$value).Trim() -match '^#?[a-f0-9]{6}([a-f0-9]{2})$' -and $Matches[1] -ne 'FF') {
                $requiresAlpha = $true
                break
            }
        }
        if ($requiresAlpha -and $mp4Format.Checked) { $webmFormat.Checked = $true }
        $mp4Format.Enabled = !$requiresAlpha
    }

    $grid.Settings.Color.Add_TextChanged({
        if ($batchSession.Active -and $grid.Settings.Color.Text.Trim() -match '^#?[0-9a-f]{6}([0-9a-f]{2})?$') {
            $batchSession.Active.Background = $grid.Settings.Color.Text.Trim()
            $batchSession.SharedMatch = $null
            Show-BatchGifOptions $previewCache.Batches[$previewCache.Selected]
        }
        Update-GridOutputFormat
        $preview.Invalidate(); $smallPreviews.Invalidate()
    })
    $splitIntoGrids.Add_CheckedChanged({
        $keepGridNumbers.Enabled = $splitIntoGrids.Checked
        $gridHint.Text = if ($splitIntoGrids.Checked) { 'Sorted by filename (A to Z). Outputs are numbered. The last grid can have empty slots.' }
            else { 'Sorted by filename (A to Z). Empty slots stay blank. Extra images are skipped.' }
        $previewTimer.Stop()
        $previewTimer.Start()
        Update-OptionLayout
    })
    if ($splitIntoGrids.Checked) { $gridHint.Text = 'Sorted by filename (A to Z). Outputs are numbered. The last grid can have empty slots.' }
    $matchOuterPadding.Add_CheckedChanged({
        $preview.Invalidate()
        $previewTimer.Stop()
        $previewTimer.Start()
    })
    $selectGifs.Add_Click({
        try {
            if (Show-GridGifSelection $grid $form) { Refresh-GridImages }
        } catch {
            [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not select input images', 'OK', 'Warning')
        }
    })
    $previewTimer.Add_Tick({
        if ($form.Visible -and -not $layoutState.Resizing) { Refresh-GridImages }
    })
    $animationTimer.Add_Tick({
        if ($layoutState.Resizing) { return }
        if ($preview.Visible -and (Step-GridPreview $previewClock.Elapsed.TotalSeconds)) {
            $preview.Invalidate()
        }
        if ($smallPreviews.Visible) {
            $rate = try { (Get-GridFrameRates $grid.Settings $grid.Extension).Target } catch { 0 }
            if ($rate -gt 0 -and
                [long][Math]::Floor($previewClock.Elapsed.TotalSeconds * $rate) -ne $previewPlayback.SidebarFrame) {
                $smallPreviews.Invalidate()
            }
        }
    })
    foreach ($alignment in $grid.Settings.Horizontal, $grid.Settings.Vertical) {
        foreach ($button in $alignment.Controls) {
            $button.Add_CheckedChanged({
                param($sender, $eventArgs)
                if ($sender.Checked) {
                    if ($fillStillTiles.Checked) { Refresh-GridImages }
                    else { $preview.Invalidate(); $smallPreviews.Invalidate() }
                }
            })
        }
    }
    $interpolate.Add_CheckedChanged({
        $methodBox.Enabled = $interpolate.Checked
        $targetRate.Enabled = $interpolate.Checked
        Reset-GridPreviewPlayback
        $preview.Invalidate()
        $smallPreviews.Invalidate()
    })
    $targetRate.Add_TextChanged({ Reset-GridPreviewPlayback; $preview.Invalidate(); $smallPreviews.Invalidate() })
    $grid.Settings.Fps.Add_TextChanged({ Reset-GridPreviewPlayback; $preview.Invalidate() })
    $grid.Settings.Clone.Add_TextChanged({ Reset-GridPreviewPlayback; $preview.Invalidate() })
    $grid.Check.Add_CheckedChanged({ Reset-GridPreviewPlayback; $preview.Invalidate() })
    $repeatVideo.Add_CheckedChanged({
        $loopCount.Enabled = $repeatVideo.Enabled -and $repeatVideo.Checked
        Reset-GridPreviewPlayback
        Request-EncodedPreview
    })
    $loopCount.Add_ValueChanged({ Reset-GridPreviewPlayback; Request-EncodedPreview })
    foreach ($field in $grid.Settings.Columns,$grid.Settings.Rows,$grid.Source,$grid.Target) {
        $field.Add_TextChanged({
            Request-EncodedPreview
            $previewTimer.Stop()
            if ($form.Visible) { $previewTimer.Start() }
        })
    }
    foreach ($field in $grid.Settings.Size,$grid.Settings.Padding) {
        $field.Add_TextChanged({
            Request-EncodedPreview
            $smallPreviews.Invalidate()
            $previewTimer.Stop()
            if ($form.Visible) { $previewTimer.Start() }
        })
    }
    $keepGridNumbers.Add_CheckedChanged({ $commandView.Dirty = $true })
    $matchOuterPadding.Add_CheckedChanged({ Update-ReelGridThumbnail; Request-EncodedPreview })
    $fillStillTiles.Add_CheckedChanged({ Refresh-GridImages })
    foreach ($box in $grid.Settings.GifPalette,$grid.Settings.GifDither,$grid.Settings.GifColorLimit,$grid.Settings.InterpolationMethod) {
        $box.Add_SelectedIndexChanged({ Request-EncodedPreview })
    }
    foreach ($field in $grid.Settings.Color,$grid.Settings.Fps,$targetRate,$grid.Settings.Clone) {
        $field.Add_TextChanged({ Request-EncodedPreview })
    }
    foreach ($toggle in $individualGif,$interpolate,$grid.Check) { $toggle.Add_CheckedChanged({ Request-EncodedPreview }) }
    foreach ($alignment in $grid.Settings.Horizontal,$grid.Settings.Vertical) {
        foreach ($button in $alignment.Controls) { $button.Add_CheckedChanged({ Request-EncodedPreview }) }
    }
    $activePanel = $grid
}

$form.Text = "$($activePanel.Group.Text) - $appTitle"
$panels = @($activePanel)
[void]$container.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $activePanel.Height)))
$container.Controls.Add($activePanel.Group, 0, 0)
$layoutState = @{ Updating = $false; Resizing = $false }
$layoutTimer = New-Object Windows.Forms.Timer
$layoutTimer.Interval = 32
function Set-OptionGrid($options) {
    $count = $options.Controls.Count
    if (-not $count) { return }
    $width = [Math]::Max(1, $options.ClientSize.Width)
    $measurements = $options.Tag
    if ($measurements -and $measurements.Width -eq $width -and $measurements.Count -eq $count -and $measurements.Font -eq $options.Font) { return }
    if (-not $measurements -or $measurements.Count -ne $count -or $measurements.Font -ne $options.Font) {
        $captions = @($options.Controls | ForEach-Object { $_.Controls[0] })
        $captionWidth = ($captions | ForEach-Object { $_.GetPreferredSize([Drawing.Size]::Empty).Width } |
            Measure-Object -Maximum).Maximum + 2
        foreach ($caption in $captions) { $caption.Width = $captionWidth }
        $preferred = @($options.Controls | ForEach-Object { $_.GetPreferredSize([Drawing.Size]::Empty) })
        $measurements = @{ Count = $count; Font = $options.Font; Width = -1
            MinWidth = [Math]::Max(144, ($preferred | Measure-Object Width -Maximum).Maximum + 8)
            Height = ($preferred | Measure-Object Height -Maximum).Maximum + 6 }
        $options.Tag = $measurements
    }
    $measurements.Width = $width
    $minWidth = $measurements.MinWidth
    $targetColumns = [Math]::Ceiling([Math]::Sqrt($count))
    $columns = [Math]::Max(1, [Math]::Min($targetColumns, [Math]::Floor($width / $minWidth)))
    $cellWidth = [int][Math]::Floor($width / $columns)
    $cellHeight = $measurements.Height
    $options.SuspendLayout()
    try {
        foreach ($cell in $options.Controls) {
            $cell.Size = New-Object Drawing.Size($cellWidth, $cellHeight)
        }
    } finally { $options.ResumeLayout($true) }
}

function Update-OptionLayout {
    if ($layoutState.Updating) { return }
    $layoutState.Updating = $true
    try {
        # Size against the viewport, including when a previously wide preview has created a scrollable area.
        $clientWidth = if ($mode -eq 'grid') { $gridViewport.Width } else { $container.ClientSize.Width }
        if ($mode -eq 'grid') {
            $fixedWidth = $general.PreferredSize.Width + $encodingTopic.Width + 55
            $container.Width = $fixedWidth
        }
        $viewportWidth = $clientWidth - $container.Padding.Horizontal
        if ($mode -eq 'grid') { $viewportWidth = $fixedWidth - $container.Padding.Horizontal }
        elseif ($mode -ne 'telegram') { $viewportWidth -= [Windows.Forms.SystemInformation]::VerticalScrollBarWidth + 4 }
        $container.ColumnStyles[0].SizeType = 'Absolute'
        $container.ColumnStyles[0].Width = [Math]::Max(1, $viewportWidth)
        $container.PerformLayout()
        if ($mode -eq 'grid') {
            $timingTopic.Height = $encodingTopic.Height - $timingTopic.Top
            $rateList.Height = [Math]::Max(30,$timingTopic.Height - $rateList.Top - 6)
        }
        $passes = if ($layoutState.Resizing) { 1 } else { 2 }
        for ($pass = 0; $pass -lt $passes; $pass++) {
            $container.SuspendLayout()
            try {
                foreach ($pane in $panels) {
                    $table = $pane.Group.Controls[0]
                    if ($pane.Mode -notin 'frames','grid') { Set-OptionGrid $pane.Options }
                    $available = New-Object Drawing.Size(([Math]::Max(1, $pane.Options.ClientSize.Width)), 0)
                    $optionsHeight = [Math]::Max(34, $pane.Options.GetPreferredSize($available).Height + $pane.Options.Margin.Vertical)
                    $optionRow = $table.GetRow($pane.Options)
                    $table.RowStyles[$optionRow].Height = $optionsHeight
                    $height = $pane.Height + $optionsHeight - 34
                    if ($pane.Mode -eq 'telegram') {
                        $hint = $table.GetControlFromPosition(1,1)
                        $hintSize = $hint.GetPreferredSize([Drawing.Size]::new([Math]::Max(1,$hint.Width),0))
                        $hintHeight = [Math]::Max(23,$hintSize.Height + $hint.Margin.Vertical)
                        $table.RowStyles[1].Height = $hintHeight
                        $height += $hintHeight - 23
                        $minimumHeight = $height + $container.Padding.Vertical + $status.Height + ($form.Height - $form.ClientSize.Height)
                        $form.MinimumSize = [Drawing.Size]::new($form.MinimumSize.Width,$minimumHeight)
                    }
                    if ($pane.Mode -eq 'grid') {
                        $optionsRight = if ($encodingTopic.Top -eq $general.Top) { $encodingTopic.Right }
                            else { [Math]::Max($encodingTopic.Right,$general.Right) }
                        $rightMargin = [Math]::Max(3,$gridTable.ClientSize.Width - 8 - $pane.Options.Left - $optionsRight)
                        $table.Padding = [Windows.Forms.Padding]::new(8,4,($rightMargin + 5),4)
                        $layoutBox.Margin = [Windows.Forms.Padding]::new(3,3,3,3)
                        $gridWidth = [Math]::Max(20,$pane.Options.Left + $optionsRight - $layoutBox.Left - $layoutBox.Padding.Horizontal - 8)
                        $layoutInputs.Width = $gridWidth
                        $sizeInputs.Margin = if ($axisInputs.PreferredSize.Width + $sizeInputs.PreferredSize.Width + 12 -le $gridWidth) {
                            '12,0,0,0'
                        } else { '0,0,0,0' }
                        $layoutInputs.Height = $layoutInputs.GetPreferredSize((New-Object Drawing.Size($gridWidth,0))).Height
                        $gridHint.MaximumSize = New-Object Drawing.Size(($gridWidth - $gridHint.Margin.Horizontal), 0)
                        $layoutOptions.PerformLayout()
                        $gridHeight = $layoutOptions.Top + $gridHint.Bottom + $gridHint.Margin.Bottom +
                            $layoutBox.Padding.Bottom + $layoutBox.Margin.Vertical + 4
                        $table.RowStyles[5].Height = $gridHeight
                        $height += $gridHeight - 40
                        $compressionHelp.MaximumSize = [Drawing.Size]::new([Math]::Max(60,$videoBox.ClientSize.Width - 22),0)
                        $compressionHelp.Top = $compressionRow.Top + [Math]::Max(28,$compressionRow.PreferredSize.Height) + 2
                        $compressionHeight = if ($grid.Extension -eq '.gif') { 0 }
                            elseif ($showCompression.Checked) { $compressionHelp.Bottom + 9 }
                            else { $showCompression.Bottom + 9 }
                        $table.RowStyles[6].Height = [Math]::Max($compressionHeight,$antialiasHint.Bottom + 9) + $videoBox.Margin.Vertical
                        $rowsHeight = ($table.RowStyles | Measure-Object -Property Height -Sum).Sum
                        $height = [Math]::Max($height, $rowsHeight + $table.Top + $table.Padding.Vertical +
                            $pane.Group.Padding.Bottom + $pane.Group.Margin.Vertical + 4)
                        $container.Height = $height + $container.Padding.Vertical + 6
                    }
                    $container.RowStyles[$container.GetRow($pane.Group)].Height = $height
                }
            } finally { $container.ResumeLayout($true) }
        }
        if ($mode -eq 'grid') {
            $available = [Windows.Forms.Screen]::FromControl($form).WorkingArea
            $frameHeight = $form.Height - $form.ClientSize.Height
            $extraHeight = if ($container.Width -gt $gridViewport.Width) { [Windows.Forms.SystemInformation]::HorizontalScrollBarHeight } else { 0 }
            $needed = [Math]::Min($available.Height,$container.Height + $frameHeight + $status.Height + $extraHeight + 4)
            $form.MinimumSize = [Drawing.Size]::new($form.MinimumSize.Width,$needed)
            if ($workspaceSplit.Panel2Collapsed -and $form.WindowState -eq 'Normal') {
                $form.Height = $needed
                $form.Top = [Math]::Max($available.Top,[Math]::Min($form.Top,$available.Bottom-$form.Height))
            }
        }
    } finally { $layoutState.Updating = $false }
}
$form.Add_Shown({
    Update-OptionLayout
    if ($mode -eq 'grid') {
        # Raise this independent tool at startup, then restore its normal window ordering.
        $form.TopMost = $true
        $form.Activate()
        [void]$form.BeginInvoke([Action]{
            $form.TopMost = $false
            $activePanel.Source.Select(0, 0)
            $activePanel.Source.Refresh()
            Update-GridOutputFormat
            if ($startupSettings.undock_preview) { Show-UndockedPreview }
            else {
                Set-GridOptionsMinimum $true
                $desired = Get-GridOptionsWidth
                $maximum = $workspaceSplit.ClientSize.Width - $workspaceSplit.Panel2MinSize - $workspaceSplit.SplitterWidth
                $workspaceSplit.SplitterDistance = [Math]::Min($maximum,$desired)
            }
            $previewTimer.Start()
        })
    }
})
$layoutTimer.Add_Tick({
    $layoutTimer.Stop()
    Update-OptionLayout
})
$form.Add_ResizeBegin({
    $layoutState.Resizing = $true
    $layoutTimer.Stop()
    if ($mode -eq 'grid') { $previewClock.Stop() }
})
$form.Add_ResizeEnd({
    $layoutState.Resizing = $false
    $layoutTimer.Stop()
    Update-OptionLayout
    if ($mode -eq 'grid' -and $animationTimer.Enabled) { $previewClock.Start() }
})
$onWindowSizeChanged = {
    if (-not $form.Visible) { return }
    if ($layoutState.Resizing) {
        Update-OptionLayout
    } elseif (-not $layoutTimer.Enabled) { $layoutTimer.Start() }
}
if ($mode -eq 'grid') {
    $gridViewport.Add_SizeChanged($onWindowSizeChanged)
    $previewHost.Add_SizeChanged({ Update-GridPreviewSidebar })
}
else { $form.Add_SizeChanged($onWindowSizeChanged) }

if ($env:ANIM_GUI_DROP) {
    $dropped = $env:ANIM_GUI_DROP
    if ($mode -eq 'grid' -and [IO.File]::Exists($dropped)) {
        $dropped = [IO.Path]::GetDirectoryName($dropped)
    }
    $activePanel.Source.Text = $dropped
    [void]$activePanel.Source.Select()
}

function Format-FFmpegError([string]$stderr, [int]$exitCode) {
    $lines = @($stderr -split '\r?\n' | ForEach-Object {
        $_.Trim() -replace '^\[[^\]]+ @ [0-9A-Fa-f]+\]\s*', ''
    } | Where-Object { $_ } | Select-Object -Unique)
    $specific = @($lines | Where-Object {
        $_ -notmatch '^(Conversion failed!?$|Error opening input files:|Error opening output files:|Task finished with error code:|Terminating thread with return code|Nothing was written into output file|Error while filtering:|Error sending frames to consumers:|Error submitting a packet to the muxer:)'
    })
    if ($specific.Count) { $lines = $specific }
    if (-not $lines.Count) { return "FFmpeg exited with code $exitCode without an error message." }
    $message = $lines -join [Environment]::NewLine
    if ($message.Length -gt 1800) { return $message.Substring(0, 1800) + '...' }
    return $message
}

$job = @{ Process = $null; Stderr = $null; OutputLocks = @() }
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 200
$timer.Add_Tick({
    if (-not $job.Process.HasExited -or -not $job.Stderr.IsCompleted) { return }
    $timer.Stop()
    $code = $job.Process.ExitCode
    $details = $job.Stderr.GetAwaiter().GetResult()
    $job.Process.Dispose()
    $job.Process = $null
    $job.Stderr = $null
    $message = ''
    if (-not $job.Cancelled -and $code -eq 0 -and $job.Index + 1 -lt $job.Outputs.Count) {
        $job.Index++
        try { Start-QueuedConversion $job; return }
        catch { $message = $_.Exception.Message }
    }
    try {
        if ($job.Cancelled) { $status.Text = 'Conversion cancelled.' }
        elseif ($code -eq 0 -and -not $message) { Publish-Conversion $job }
        elseif (-not $message) { $message = Format-FFmpegError $details $code }
    } catch { $message = $_.Exception.Message }
    finally {
        try {
            if (-not $job.KeepStage) { Remove-ConversionStage $job.Stage }
        } catch {
            $message = @($message, "Could not remove temporary files in $($job.Stage): $($_.Exception.Message)" | Where-Object { $_ }) -join [Environment]::NewLine
        } finally {
            foreach ($lock in $job.OutputLocks) {
                $lock.ReleaseMutex()
                $lock.Dispose()
            }
            $job.OutputLocks = @()
            $container.Enabled = $true
        }
    }
    if ($message) {
        $status.Text = 'Conversion failed.'
        [void][Windows.Forms.MessageBox]::Show($form, $message, 'Conversion failed', 'OK', 'Error')
    } elseif ($job.Cancelled) {
        $form.Close()
    } else {
        $status.Text = if ($job.Outputs.Count -gt 1) { "Conversion complete. Created $($job.Outputs.Count) grids." }
            else { 'Conversion complete.' }
    }
})
$form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($job.Process) {
        $eventArgs.Cancel = $true
        if ($job.Cancelled) { return }
        $choice = [Windows.Forms.MessageBox]::Show($form, 'Cancel the conversion and close this window?',
            'Conversion in progress', 'YesNo', 'Question', 'Button2')
        if ($choice -ne 'Yes') { return }
        if (-not $job.Process) { $eventArgs.Cancel = $false; return }
        $job.Cancelled = $true
        $status.Text = 'Cancelling conversion...'
        try {
            if (-not $job.Process.HasExited) { $job.Process.Kill() }
        } catch {
            if (-not $job.Process.HasExited) {
                $job.Cancelled = $false
                [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not cancel conversion', 'OK', 'Error')
            }
        }
    }
})
try { [void]$form.ShowDialog() }
finally {
    $timer.Dispose()
    $layoutTimer.Dispose()

    if ($mode -eq 'grid') {
        $encodeTimer.Dispose()
        $frameFont.Dispose()
        Clear-EncodedPreview
        if ($commandView.Dialog) { $commandView.Dialog.Close() }
        $commandTimer.Dispose()
        $previewTimer.Dispose()
        $animationTimer.Dispose()
        $sidebarTimer.Dispose()
        $previewWindow.Dispose()
        Clear-GridMiniatures
        Clear-GridImages
    }
    $validationTip.Dispose()
    $form.Dispose()
}
