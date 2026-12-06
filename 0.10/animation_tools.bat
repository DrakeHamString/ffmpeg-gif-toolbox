@echo off
setlocal DisableDelayedExpansion
set "ANIM_GUI_SCRIPT=%~f0"
set "ANIM_GUI_DROP=%~1"
set "ANIM_GUI_MODE="
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$source=[IO.File]::ReadAllText($env:ANIM_GUI_SCRIPT); try { & ([scriptblock]::Create(($source -split '(?m)^# POWERSHELL\r?$',2)[1])) } catch { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Animation Tools') }"
exit /b
# POWERSHELL
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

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
            if ($defaults -and -not $defaults.ContainsKey($section)) { throw "$location - Unknown section '$section'." }
            if ($result.ContainsKey($section)) { throw "$location - Duplicate section '$section'." }
            $result[$section] = @{}
            continue
        }
        if (-not $section -or $line -notmatch '^ {2}([a-z_][a-z0-9_]*):\s*(.*?)\s*$') {
            throw "$location - Expected a section or a setting indented by two spaces."
        }
        $key = $Matches[1]
        $raw = $Matches[2]
        if ($defaults -and -not $defaults[$section].ContainsKey($key)) { throw "$location - Unknown setting '$section.$key'." }
        if ($result[$section].ContainsKey($key)) { throw "$location - Duplicate setting '$section.$key'." }
        if ($raw -match "^'((?:[^']|'')*)'\s*(?:#.*)?$") {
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

function Get-StartupSettings([string]$mode) {
    $section = switch ($mode) {
        'telegram' { 'png_to_mp4' }
        'gif' { 'gif_to_mp4' }
        default { $mode }
    }
    $defaults = Read-StartupYaml @"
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
  input: 'animation.gif'
  output: 'animation_for_telegram.mp4'
  auto_name_from_input: true
  background_color: '#151e27'
  clone_last_frame: true
  clone_frames: 1

grid:
  input: 'GIF_input'
  output: 'animation_grid.mp4'
  auto_name_from_input: true
  output_format: 'MP4' # MP4 or GIF. This also sets the output file extension.
  background_color: '#151e27'
  detect_source_fps: true # Preserve the frame timing stored in the input GIFs.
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
  gif_dither: 'Floyd-Steinberg' # None, Bayer, Heckbert, Floyd-Steinberg, Sierra 2, Sierra Lite, Sierra 3, Burkes, Atkinson
  keep_original_grid_numbers: true # Keep gaps when grids are unchecked.
  individual_gif_settings: false # Edit GIF encoding and the grid background separately for each grid.
  split_into_numbered_grids: true # Use all GIFs and number the output files.
  match_outer_padding_to_gap: true # Match the outer edge to the gap between GIFs.
  horizontal_alignment: 'Center' # Left, Center, Right
  vertical_alignment: 'Bottom' # Top, Center, Bottom
"@ 'Built-in defaults' $null
    $filename = Join-Path $scriptDir 'env.yaml'
    $custom = if ([IO.File]::Exists($filename)) {
        Read-StartupYaml ([IO.File]::ReadAllText($filename)) $filename $defaults
    } else { @{} }

    $values = @{}
    $ranges = @{
        output_size_px = @(2, 32766); padding_percent = @(0,100); padding_px = @(0,10000)
        fps = @(1,[int]::MaxValue); columns = @(1,[int]::MaxValue); rows = @(1,[int]::MaxValue)
        gif_size_px = @(1,10000); clone_frames = @(0,[int]::MaxValue); interpolation_fps = @(1,[int]::MaxValue)
    }
    $choices = @{
        output_format = @('MP4','GIF')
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
        } elseif ($key -in 'clone_last_frame','auto_name_from_input','match_outer_padding_to_gap','split_into_numbered_grids','keep_original_grid_numbers','individual_gif_settings','detect_source_fps','interpolate_frames') {
            if ($value -notin 'true','false') { $requirement = 'true or false' }
            else { $value = $value -eq 'true' }
        } elseif ($key -eq 'background_color') {
            if ($value -notmatch '^#?[0-9a-f]{6}$') { $requirement = 'a quoted six-digit HEX color, e.g. ''#151e27''' }
            else { $value = $value.TrimStart('#') }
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
    if ($value -notmatch '^[0-9a-fA-F]{6}$') { throw 'Enter a six-digit HEX color, such as 151e27.' }
    return "0x$value"
}

function Get-BackgroundFilter([string]$color) {
    $red = [Convert]::ToInt32($color.Substring(2, 2), 16)
    $green = [Convert]::ToInt32($color.Substring(4, 2), 16)
    $blue = [Convert]::ToInt32($color.Substring(6, 2), 16)
    "format=rgba,split[fg][base];[base]lutrgb=r=$red`:g=$green`:b=$blue`:a=255[bg];[bg][fg]overlay=shortest=1:format=rgb"
}

function Get-SortedGifNames([string]$folder) {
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
    [string[]]$names = @(Get-ChildItem -LiteralPath $folder -File -Filter '*.gif' |
        Where-Object Extension -eq '.gif' | Select-Object -ExpandProperty Name)
    [GifNameOrder]::Sort($names)
    $names
}

function Get-GridGifInfo([string]$path, [bool]$keepImage) {
    $stream = [IO.File]::Open($path, 'Open', 'Read', ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $image = $null
    $retained = $false
    try {
        $image = [Drawing.Image]::FromStream($stream)
        if ($image.RawFormat.Guid -ne [Drawing.Imaging.ImageFormat]::Gif.Guid) { throw "Not a GIF: $path" }
        $frames = $image.GetFrameCount([Drawing.Imaging.FrameDimension]::Time)
        if ($frames -lt 1) { throw "No GIF frames in $path." }
        $info = @{ Frames = $frames; Width = $image.Width; Height = $image.Height }
        if ($keepImage) {
            $info.Timing = (Get-GifPaletteInfo ([IO.FileInfo]$path)).Timing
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

function Get-GifPaletteInfo([IO.FileInfo]$file) {
    $cached = $paletteCache[$file.FullName]
    if ($cached -and $cached.Time -eq $file.LastWriteTimeUtc -and $cached.Length -eq $file.Length) { return $cached }
    Add-Type -AssemblyName PresentationCore
    $stream = $file.OpenRead()
    try {
        $decoder = [Windows.Media.Imaging.GifBitmapDecoder]::new($stream, 'DelayCreation', 'OnDemand')
        $globalSize = 0
        if ($decoder.Metadata.GetQuery('/logscrdesc/GlobalColorTableFlag')) {
            $globalSize = 2 -shl [int]$decoder.Metadata.GetQuery('/logscrdesc/GlobalColorTableSize')
        }
        $largest = 0
        $local = $false
        $colors = [Collections.Generic.HashSet[int]]::new()
        $readGlobal = $false
        $delays = [Collections.Generic.List[int]]::new()
        foreach ($frame in $decoder.Frames) {
            $delay = [int]$frame.Metadata.GetQuery('/grctlext/Delay')
            if ($delay -le 0) { $delay = 10 }
            $delays.Add($delay)
            $size = $globalSize
            $usesLocal = $frame.Metadata.GetQuery('/imgdesc/LocalColorTableFlag')
            if ($usesLocal) {
                $size = 2 -shl [int]$frame.Metadata.GetQuery('/imgdesc/LocalColorTableSize')
                $local = $true
            }
            if ($size -lt 2) { throw 'Missing active color table.' }
            if ($usesLocal -or !$readGlobal) {
                $table = if ($usesLocal) { $frame.Palette } else { $readGlobal = $true; $decoder.Palette }
                foreach ($color in $table.Colors) {
                    [void]$colors.Add((([int]$color.R -shl 16) -bor ([int]$color.G -shl 8) -bor $color.B))
                }
            }
            $largest = [Math]::Max($largest, $size)
        }
        if (-not $largest) { throw 'Missing GIF frames.' }
        $info = @{ Colors = $largest; Local = $local; Entries = $colors
            Time = $file.LastWriteTimeUtc; Length = $file.Length }
        $total = [int](($delays | Measure-Object -Sum).Sum)
        $rate = 100.0 * $delays.Count / $total
        $nominal = [int][Math]::Round($rate)
        $regular = $nominal -gt 0 -and $total * $nominal -eq 100 * $delays.Count
        $elapsed = 0; $frameNumber = 0; $unit = 100
        foreach ($d in $delays) {
            $elapsed += $d
            $frameNumber++
            if ([Math]::Abs($elapsed * $nominal - 100 * $frameNumber) -gt $nominal / 2) { $regular = $false }
            $unit = Get-GreatestCommonDivisor $unit $d
        }
        $clock = if ($regular) { $nominal } else { [int](100 / $unit) }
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
    if ($grid.Extension -eq '.gif' -and $index -ge 0 -and $paletteMatch.Count -gt 0) {
        $count = $paletteMatch.Count
        $auto = $box.SelectedIndex -eq 0
        $limit = if ($auto) { $paletteMatch.Colors } else { [int]$box.SelectedItem }
        if ($auto) { $box.Tag.Text = $paletteMatch.Hint }
        if ($auto -and $paletteMatch.Colors -gt $paletteMatch.Largest) {
            $box.Tag.Text = "Auto raised from $($paletteMatch.Largest) to $limit"
        }
        $scope = if ($individualGif.Checked) { "Grid $($index + 1)" } else { 'All grids' }
        $text = "${scope}: $($paletteMatch.InputCount) distinct input palette colors; $count including backgrounds."
        if ($paletteMatch.ExtraGrid) { $text += ' The grid background adds one color. Choose Palette to reuse an input color.' }
        if (!$paletteMatch.ExtraGrid -and $paletteMatch.MissingBackground) {
            $text += " The background adds a color in $($paletteMatch.MissingBackground) grid(s). Choose Palette for a shared color."
        }
        $extraTiles = $count - $paletteMatch.InputCount - [int]$paletteMatch.ExtraGrid
        if ($extraTiles -gt 0) { $text += " Individual GIF backgrounds add $extraTiles distinct color(s)." }
        $grid.Settings.GifDither.Enabled = $count -ge $limit
        if ($batchSession.Active) {
            $batchSession.SyncDither = $true
            try { $grid.Settings.GifDither.SelectedItem = if ($count -lt $limit) { 'None' } else { $batchSession.Active.GifDither } }
            finally { $batchSession.SyncDither = $false }
        }
        if ($count -gt $limit) { $text += [Environment]::NewLine + "Above $limit colors. Dithering recommended." }
    }
    $colorNotice.Text = $text
    $colorNotice.Visible = [bool]$text
    $height = $colorNotice.Top + 2
    if ($text) { $height += $colorNotice.PreferredSize.Height + 4 }
    if ($colorNotice.Parent.Height -ne $height) {
        $colorNotice.Parent.Height = $height
        if ($layoutState -and $form.Visible) { Update-OptionLayout }
    }
}

function Get-GifBackground($folder,$name) {
    $file = [IO.FileInfo](Join-Path $folder $name)
    $stamp = "$($file.Length)/$($file.LastWriteTimeUtc.Ticks)"
    $value = $gifBackgrounds[$file.FullName]
    if (!$value -or $value.Stamp -ne $stamp) {
        $enabled = $file.BaseName -match '([a-f0-9]{6})$'
        $hex = if ($enabled) { $Matches[1].ToUpperInvariant() } else { 'FFFFFF' }
        $value = @{ Enabled = $enabled; Hex = $hex; Stamp = $stamp }
        $gifBackgrounds[$file.FullName] = $value
    }
    return $value
}

function Get-PaletteEntries($folder,$groups) {
    $result = $null
    foreach ($group in $groups) {
        $entries = [Collections.Generic.HashSet[int]]::new()
        foreach ($name in $group.Names) {
            $entries.UnionWith((Get-GifPaletteInfo ([IO.FileInfo](Join-Path $folder $name))).Entries)
        }
        if ($null -eq $result) { $result = $entries } else { $result.IntersectWith($entries) }
    }
    $result | Sort-Object
}

function Select-PaletteColor($owner,$entries) {
    if (!$entries.Count) {
        [void][Windows.Forms.MessageBox]::Show($owner,'No input palette colors are shared by these grids.','Background color')
        return
    }
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Choose an input palette color'; $dialog.StartPosition = 'CenterParent'; $dialog.ShowIcon = $false
    $list = New-Object Windows.Forms.ListBox
    $list.Dock = 'Fill'; $list.DrawMode = 'OwnerDrawFixed'; $list.ItemHeight = 25
    foreach ($rgb in $entries) { [void]$list.Items.Add(('#{0:X6}' -f $rgb)) }
    $list.Add_DrawItem({ param($sender,$e)
        if ($e.Index -lt 0) { return }
        $e.DrawBackground()
        $label = $sender.Items[$e.Index]
        $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($label))
        try { $e.Graphics.FillRectangle($brush,5,$e.Bounds.Top + 3,46,18) } finally { $brush.Dispose() }
        [Windows.Forms.TextRenderer]::DrawText($e.Graphics,$label,$e.Font,[Drawing.Point]::new(58,$e.Bounds.Top + 4),$e.ForeColor)
    })
    $dialog.Controls.Add($list)
    $list.Add_MouseClick({ if ($list.SelectedIndex -ge 0) { $dialog.DialogResult = 'OK' } }.GetNewClosure())
    $ok = New-Object Windows.Forms.Button
    $ok.Text = 'Use selected color'; $ok.Dock = 'Bottom'; $ok.DialogResult = 'OK'
    $dialog.Controls.Add($ok); $dialog.AcceptButton = $ok
    try { if ($dialog.ShowDialog($owner) -eq 'OK' -and $list.SelectedItem) { return $list.SelectedItem.Substring(1) } }
    finally { $dialog.Dispose() }
}

function Get-BatchPaletteMatch($folder, $names, $background = $grid.Settings.Color.Text) {
    $largest = 0
    $local = $false
    $combined = [Collections.Generic.HashSet[int]]::new()
    $match = @{ Colors = 256; Mode = 'Per frame'; Hint = 'Waiting for input GIFs'; Largest = 0; Count = 0 }
    try {
        foreach ($name in $names) {
            $info = Get-GifPaletteInfo ([IO.FileInfo](Join-Path $folder $name))
            $largest = [Math]::Max($largest, $info.Colors)
            $combined.UnionWith($info.Entries)
            if ($info.Local) { $local = $true }
        }
        if ($largest) {
            $match.InputCount = $combined.Count
            $value = $background.TrimStart('#')
            $match.ExtraGrid = $value -match '^[a-f0-9]{6}$' -and $combined.Add([Convert]::ToInt32($value,16))
            foreach ($name in $names) {
                $bg = Get-GifBackground $folder $name
                if ($bg.Enabled) { [void]$combined.Add([Convert]::ToInt32($bg.Hex,16)) }
            }
            $limit = $largest
            while ($limit -lt 256 -and $limit -lt $combined.Count) { $limit *= 2 }
            $match.Colors = $limit
            $match.Largest = $largest
            $match.Count = $combined.Count
            $match.Mode = if ($local) { 'Per frame' } else { 'Whole animation' }
            $match.Hint = 'Matched from input GIFs'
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
    foreach ($key in 'GifPalette','GifColorLimit','GifDither') {
        $box = $grid.Settings[$key]
        if ($choices[$key] -eq 'Auto') { $box.SelectedIndex = 0 }
        else { $box.SelectedIndex = $box.FindStringExact([string]$choices[$key]) }
    }
    if (!$individualGif.Checked -and $grid.Extension -eq '.gif') {
        if (!$batchSession.SharedMatch) {
            $batchSession.SharedMatch = Get-BatchPaletteMatch $previewCache.Folder @($previewCache.Batches | ForEach-Object { $_.Names })
        }
        $match = $batchSession.SharedMatch
        if (!$match.ContainsKey('MissingBackground') -and $match.Count -and $previewCache.Batches.Count -gt 1) {
            $rgb = [Convert]::ToInt32($choices.Background.TrimStart('#'),16)
            $missing = 0
            foreach ($group in $previewCache.Batches) {
                $found = $false
                foreach ($name in $group.Names) {
                    if ((Get-GifPaletteInfo ([IO.FileInfo](Join-Path $previewCache.Folder $name))).Entries.Contains($rgb)) { $found = $true; break }
                }
                if (!$found) { $missing++ }
            }
            $match.MissingBackground = $missing
        }
    } else {
        $match = Get-BatchPaletteMatch $previewCache.Folder $(if ($grid.Extension -eq '.gif') { $batch.Names })
    }
    $paletteMatch.MissingBackground = 0
    foreach ($key in $match.Keys) { $paletteMatch[$key] = $match[$key] }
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
    Get-SortedGifNames $folder | Where-Object { $_ -ne $excludeName -and (-not $numberedPattern -or $_ -notmatch $numberedPattern) } |
        Select-Object -First ([Math]::Min($limit, [int]::MaxValue))
}

function Format-GridNumber([int]$index, [int]$total) {
    return $index.ToString('D' + $total.ToString().Length, [Globalization.CultureInfo]::InvariantCulture)
}

function Get-GridSelectedNames($panel, [string]$folder, [string]$output, [long]$limit) {
    $selection = $panel.Settings.GifSelection
    $excluded = if ($selection.Folder -eq $folder.TrimEnd('\')) { ,$selection.Excluded }
    Get-GridInputNames $folder $output ([int]::MaxValue) $panel.Settings.SplitIntoGrids.Checked |
        Where-Object { -not $excluded -or -not $excluded.Contains($_) } |
        Select-Object -First ([Math]::Min($limit, [int]::MaxValue))
}

function Get-GridBatches($panel, [string]$folder, [string]$output) {
    $columns = Get-Integer $panel.Settings.Columns 'Columns' 1 2147483647
    $rows = Get-Integer $panel.Settings.Rows 'Rows' 1 2147483647
    $capacity = [long]$columns * $rows
    $numbered = $panel.Settings.SplitIntoGrids.Checked
    $limit = if ($numbered) { [int]::MaxValue } else { $capacity }
    $names = @(Get-GridSelectedNames $panel $folder $output $limit)
    for ($start = 0; $start -lt $names.Count; $start += $capacity) {
        $last = [Math]::Min($start + $capacity, $names.Count) - 1
        $members = @($names[$start..$last])
        $key = $members -join "|"
        if ($batchSession.Folder -ne $folder) {
            $batchSession.Options.Clear()
            $batchSession.Folder = $folder
        }
        if (!$batchSession.Options.ContainsKey($key)) {
            $previousIndex = [int]($start / $capacity)
            $previous = if ($batchSession.Refresh -and $previewCache.Folder -eq $folder -and $previousIndex -lt $previewCache.Batches.Count) { $previewCache.Batches[$previousIndex] }
            $batchSession.Options[$key] = if ($previous) { $previous.Options.Clone() } else { $batchDefaults.Clone() }
        }
        @{ Names = $members; Options = $batchSession.Options[$key] }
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
    $item = Get-GridGifInfo $path $true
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

function Show-GridGifSelection($panel, $owner) {
    $folder = (Get-FullPath $panel.Source.Text)
    if (-not [IO.Directory]::Exists($folder)) { throw 'Choose an existing GIF folder first.' }
    $output = try { Get-FullPath $panel.Target.Text } catch { $null }
    if ($output -and -not [IO.Path]::HasExtension($output)) { $output += $panel.Extension }
    $names = @(Get-GridInputNames $folder $output ([int]::MaxValue) $panel.Settings.SplitIntoGrids.Checked)
    if (-not $names.Count) { throw 'There are no GIFs available in this folder.' }
    $selection = $panel.Settings.GifSelection
    $state = @{ Checked = [bool[]]::new($names.Count); Anchor = -1; Cache = @{}; FocusedIndex = 0; Columns = 1; CellWidth = 142; Hover = -1 }
    for ($i = 0; $i -lt $names.Count; $i++) {
        $state.Checked[$i] = $selection.Folder -ne $folder.TrimEnd('\') -or -not $selection.Excluded.Contains($names[$i])
    }

    $selector = New-Object Windows.Forms.Form
    $selector.Text = 'Manage input GIFs'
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
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 38)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 39)))
    $selector.Controls.Add($layout)
    $editor = New-Object Windows.Forms.FlowLayoutPanel
    $editor.Dock = 'Bottom'; $editor.Height = 70; $editor.Padding = '8,0,0,0'
    $selector.Controls.Add($editor)
    $backgroundCheck = New-Object Windows.Forms.CheckBox
    $backgroundCheck.AutoSize = $true
    $backgroundCheck.Text = 'Use individual background'
    $editor.Controls.Add($backgroundCheck)
    $draft = @{}
    foreach ($name in $names) { $draft[$name] = (Get-GifBackground $folder $name).Clone() }
    $backgroundCheck.Add_Click({
        $draft[$names[$state.FocusedIndex]].Enabled = $backgroundCheck.Checked
        $backgroundCheck.Parent.FindForm().Invalidate($true)
    }.GetNewClosure())
    $pickPalette = ${function:Select-PaletteColor}
    $getEntries = ${function:Get-PaletteEntries}
    $gridCapacity = [long]$panel.Settings.Rows.Text * [long]$panel.Settings.Columns.Text
    foreach ($caption in 'Choose color...','From grid palette...','Set all: color...','Set all: shared palette...') {
        $choice = New-Object Windows.Forms.Button
        $choice.Text = $caption; $choice.AutoSize = $true
        $editor.Controls.Add($choice)
        $choice.Add_Click({ param($sender,$e)
            $name = $names[$state.FocusedIndex]
            $all = $sender.Text.StartsWith('Set all')
            try {
                if ($sender.Text -like '*palette*') {
                    $included = @(for ($k=0; $k -lt $names.Count; $k++) { if ($state.Checked[$k] -or (!$all -and $names[$k] -eq $name)) { $names[$k] } })
                    $groups = @(for ($k=0; $k -lt $included.Count; $k += $gridCapacity) {
                        $last = [Math]::Min($k + $gridCapacity,$included.Count) - 1
                        $members = @($included[$k..$last])
                        if ($all -or $name -in $members) { @{ Names = $members } }
                        if ($all -and !$panel.Settings.SplitIntoGrids.Checked) { break }
                    })
                    $hex = & $pickPalette $selector @(& $getEntries $folder $groups)
                } else {
                    $picker = New-Object Windows.Forms.ColorDialog
                    $picker.FullOpen = $true
                    $picker.Color = [Drawing.ColorTranslator]::FromHtml('#' + $draft[$name].Hex)
                    try {
                        if ($picker.ShowDialog($selector) -ne 'OK') { return }
                        $hex = '{0:X2}{1:X2}{2:X2}' -f $picker.Color.R,$picker.Color.G,$picker.Color.B
                    } finally { $picker.Dispose() }
                }
                if ($hex) {
                    foreach ($key in $(if ($all) { $names } else { $name })) { $draft[$key].Enabled = $true; $draft[$key].Hex = $hex }
                    $backgroundCheck.Checked = $true
                    $backgroundCheck.Text = "Use individual background (#$hex)"
                    $selector.Invalidate($true)
                }
            } catch { [void][Windows.Forms.MessageBox]::Show($selector,$_.Exception.Message,'Background color') }
        }.GetNewClosure())
    }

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
    $tileHeight = 111
    $tileToolTip = New-Object Windows.Forms.ToolTip
    $setTileLayout = {
        $width = [Math]::Max(1, $files.ClientSize.Width - $fileScroll.Width)
        $state.Columns = [Math]::Max(1, [int][Math]::Floor($width / 142))
        $state.CellWidth = [Math]::Max(1, [int][Math]::Floor($width / $state.Columns))
        $rows = [int][Math]::Ceiling($names.Count / $state.Columns)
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

    $actions = New-Object Windows.Forms.FlowLayoutPanel
    $actions.Dock = 'Fill'
    $actions.WrapContents = $false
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
    $actions.Controls.AddRange(@($selectAll,$clearSelection,$applySelection,$cancelSelection))
    $selector.AcceptButton = $applySelection
    $selector.CancelButton = $cancelSelection

    $refresh = {
        $count = 0
        foreach ($included in $state.Checked) { if ($included) { $count++ } }
        $bg = $draft[$names[$state.FocusedIndex]]
        $backgroundCheck.Checked = $bg.Enabled
        $backgroundCheck.Text = "Use individual background (#$($bg.Hex))"
        $summary.Text = "$count of $($names.Count) selected. Click a tile to edit its background. Shift-click to include a range."
        $summary.AutoEllipsis = $true
        $editor.AccessibleName = 'Background for ' + $names[$state.FocusedIndex]
        $files.AccessibleDescription = $summary.Text + ' ' + $names[$state.FocusedIndex]
        $files.Invalidate()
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
        if ($index -ge 0 -and $index -lt $names.Count -and $eventArgs.Button -eq 'Left') {
            $state.FocusedIndex = $index
            $shift = ([Windows.Forms.Control]::ModifierKeys -band [Windows.Forms.Keys]::Shift) -ne 0
            if ($shift -or (($eventArgs.X % $state.CellWidth) -lt 27 -and ($eventArgs.Y % $tileHeight) -lt 27)) {
                & $changeRow $state $index $shift
            }
            & $refresh
        }
    }.GetNewClosure())
    $files.Add_MouseMove({
        param($sender, $eventArgs)
        $index = & $tileIndex $eventArgs.X $eventArgs.Y
        if ($index -ne $state.Hover) {
            $state.Hover = $index
            $tileToolTip.SetToolTip($files, $(if ($index -ge 0 -and $index -lt $names.Count) { $names[$index] } else { '' }))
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
            'End' { $index = $names.Count - 1 }
            default { return }
        }
        $eventArgs.SuppressKeyPress = $true
        $state.FocusedIndex = [Math]::Max(0, [Math]::Min($names.Count - 1, $index))
        $row = [int][Math]::Floor($state.FocusedIndex / $state.Columns)
        if ($row -lt $fileScroll.Value) { $fileScroll.Value = $row }
        elseif ($row -ge $fileScroll.Value + $fileScroll.LargeChange) {
            $fileScroll.Value = $row - $fileScroll.LargeChange + 1
        }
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
    $releaseImage = (Get-Command Close-GifSelectionImage).ScriptBlock
    $frameAtTime = (Get-Command Get-GifSelectionFrame).ScriptBlock
    $files.Add_Paint({
        param($sender, $eventArgs)
        $graphics = $eventArgs.Graphics
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $first = $fileScroll.Value * $state.Columns
        $visibleRows = [int][Math]::Ceiling($sender.ClientSize.Height / $tileHeight)
        $last = [Math]::Min($names.Count, $first + $visibleRows * $state.Columns)
        for ($index = $first; $index -lt $last; $index++) {
            $offset = $index - $first
            $left = 4 + ($offset % $state.Columns) * $state.CellWidth
            $top = 4 + [int][Math]::Floor($offset / $state.Columns) * $tileHeight
            $width = [Math]::Max(20, $state.CellWidth - 8)
            $rect = [Drawing.Rectangle]::new($left, $top, $width, ($tileHeight - 8))
            $brush = if ($state.Checked[$index]) { [Drawing.SystemBrushes]::Window } else { [Drawing.SystemBrushes]::ControlLight }
            $graphics.FillRectangle($brush, $rect)
            $bg = $draft[$names[$index]]
            if ($bg.Enabled) {
                $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $bg.Hex))
                try { $graphics.FillRectangle($fill,[int]($left + ($width-60)/2),($top+18),60,60) } finally { $fill.Dispose() }
            }
            $border = if ($index -eq $state.FocusedIndex) { [Drawing.SystemPens]::Highlight } else { [Drawing.SystemPens]::ControlDark }
            $graphics.DrawRectangle($border, $rect)
            $flag = if ($state.Checked[$index]) { [Windows.Forms.ButtonState]::Checked } else { [Windows.Forms.ButtonState]::Normal }
            [Windows.Forms.ControlPaint]::DrawCheckBox($graphics, [Drawing.Rectangle]::new(($left + 6), ($top + 6), 15, 15), $flag)
            if (-not $state.Cache.ContainsKey($index)) {
                try { $state.Cache[$index] = & $loadImage (Join-Path $folder $names[$index]) }
                catch { $state.Cache[$index] = $null }
            }
            $item = $state.Cache[$index]
            if ($item) {
                try {
                    $frame = & $frameAtTime $item $clock.ElapsedMilliseconds
                    if ($item.Frame -ne $frame) {
                        [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                        $item.Frame = $frame
                    }
                    $ratio = [Math]::Min(($width - 16) / $item.Width, 60.0 / $item.Height)
                    $w = $item.Width * $ratio
                    $h = $item.Height * $ratio
                    $graphics.DrawImage($item.Image, [single]($left + ($width - $w)/2),
                        [single]($top + 18 + (60 - $h)/2), [single]$w, [single]$h)
                } catch {
                    & $releaseImage $item
                    $state.Cache[$index] = $null
                }
            }
            if (-not $state.Cache[$index]) {
                $graphics.DrawString('Unavailable', $sender.Font, [Drawing.SystemBrushes]::GrayText, [single]($left + 8), [single]($top + 38))
            }
            $textBounds = [Drawing.Rectangle]::new(($left + 5), ($top + 79), ($width - 10), 20)
            $flags = [Windows.Forms.TextFormatFlags]'HorizontalCenter, EndEllipsis, SingleLine, NoPrefix'
            [Windows.Forms.TextRenderer]::DrawText($graphics, $names[$index], $sender.Font, $textBounds, [Drawing.SystemColors]::WindowText, $flags)
        }
    }.GetNewClosure())
    $animation = New-Object Windows.Forms.Timer
    $animation.Interval = 50
    $animation.Add_Tick({
        $first = $fileScroll.Value * $state.Columns
        $last = $first + [int][Math]::Ceiling($files.ClientSize.Height / $tileHeight) * $state.Columns
        $repaint = $false
        foreach ($index in @($state.Cache.Keys)) {
            $item = $state.Cache[$index]
            if ($index -lt $first -or $index -ge $last) {
                & $releaseImage $item
                $state.Cache.Remove($index)
            } elseif ($item -and $item.Frames -gt 1 -and $item.Frame -ne (& $frameAtTime $item $clock.ElapsedMilliseconds)) {
                $repaint = $true
            }
        }
        if ($repaint) { $files.Invalidate() }
    }.GetNewClosure())
    $selector.Add_Shown({ & $setTileLayout; [void]$files.Focus() }.GetNewClosure())
    $animation.Start()
    try {
        if ($selector.ShowDialog($owner) -ne 'OK') { return $false }
        foreach ($name in $names) { $gifBackgrounds[(Join-Path $folder $name)] = $draft[$name] }
        $selection.Folder = $folder.TrimEnd('\')
        $selection.Excluded.Clear()
        for ($i = 0; $i -lt $names.Count; $i++) {
            if (-not $state.Checked[$i]) { [void]$selection.Excluded.Add($names[$i]) }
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
    if ($timing.Nominal -and $clock % $timing.Nominal -eq 0) { return [int]([Math]::Floor($tick * $timing.Nominal / $clock) % $item.Frames) }
    $position = [Math]::Floor($tick * 100 / $clock) % $timing.Period
    $end = 0
    for ($i = 0; $i -lt $timing.Frames; $i++) {
        $end += $timing.Delays[$i]
        if ($position -lt $end) { return $i }
    }
    return 0
}

function Get-NativeClock($timings) {
    $clock = 1
    foreach ($t in $timings) {
        $clock = Get-GridCycle @($clock,$t.Clock)
        # GIF timestamps are always representable at 100 ticks per second.
        if ($clock -gt 100) { return 100 }
    }
    return $clock
}

function Set-NativePreviewRates($rates,$batch) {
    if ($detect.Checked -and $batch.Clock) {
        $rates.Source = $batch.Clock
        if (!$grid.Settings.Interpolate.Checked) { $rates.Target = $batch.Clock }
    }
}

function Get-TimingCycle($timings,$clock) {
    Get-GridCycle @(foreach ($t in $timings) { [long]($t.Period * [long]$clock / 100) })
}

function Get-GridFrameRates($settings, [string]$extension) {
    $maximum = if ($extension -eq '.gif') { 100 } else { [int]::MaxValue }
    $sourceRate = if ($settings.Detect.Checked -and $settings.NativeClock) { $settings.NativeClock }
        elseif ($settings.ChosenRate -and $settings.ChosenText -eq $settings.Fps.Text) { $settings.ChosenRate }
        else { Get-Integer $settings.Fps 'Source FPS' 1 $maximum }
    $targetRate = $sourceRate
    if ($settings.Interpolate.Checked) {
        $targetRate = Get-Integer $settings.InterpolationFps 'Target FPS' 1 $maximum
        if (!$settings.Detect.Checked -and $targetRate -le $sourceRate) { throw 'Target FPS must be higher than Source FPS for interpolation.' }
    }
    $rates = @{ Source = $sourceRate; Target = $targetRate }
    if (!$settings.Detect.Checked -and $settings.ChosenRate -and $settings.ChosenText -eq $settings.Fps.Text) {
        $rates.Numerator = $settings.ChosenTiming.Frames * 100L
        $rates.Denominator = $settings.ChosenTiming.Period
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

function Get-GridSourceFrame($rates, $plan, [long]$outputIndex) {
    $index = [Math]::Min($outputIndex, $plan.OutputFrames - 1)
    return [long][Math]::Floor([decimal]$index * $rates.Source / $rates.Target)
}

function Get-Arguments($panel, [string]$source, [string]$target, [string]$filterOutput = $target, [string[]]$gridNames, $batchOptions, $sharedMatch) {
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
            @('-i', $source, '-filter_complex', $filter, '-map', '[v]', '-fps_mode', 'passthrough',
                '-c:v', 'libx264rgb', '-crf', '0', '-preset', 'slow', '-movflags', '+faststart', $target)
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
            $padding = Get-Integer $settings.Padding 'Padding percentage' 0 100
            # Keep rectangular inputs centered without stretching them to a square.
            $side = "max(iw,ih)+2*floor(min(iw,ih)*$padding/100+0.5)"
            $sequence = Get-PngSequence $source
            $filter = "color=c=${color}:s=${size}x${size}:r=$fps[bg];[0:v]format=rgba,pad='$side':'$side':(ow-iw)/2:(oh-ih)/2:color=$color,scale=${size}:${size}:flags=neighbor[fg];[bg][fg]overlay=shortest=1:format=auto,$tail,format=yuv420p[v]"
            @('-framerate', "$fps", '-start_number', "$($sequence.Start)", '-start_number_range', '1', '-i', $sequence.Pattern,
                '-filter_complex', $filter, '-map', '[v]', '-c:v', 'libx264', '-crf', '12',
                '-preset', 'slow', '-movflags', '+faststart', $target)
        }
        'grid' {
            [void](Get-Color $settings.Color)
            $color = if ($batchOptions.Background) { Get-Color @{Text=$batchOptions.Background} } else { Get-Color $settings.Color }
            $size = Get-Integer $settings.Size 'GIF Size (px)' 1 10000
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 10000
            $exportGif = $panel.Extension -eq '.gif'
            $rates = Get-GridFrameRates $settings $panel.Extension
            $fps = $rates.Source
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $tile = $size + 2 * $pad
            $outerExtra = Get-GridOuterExtra $settings $pad
            $width = [long]$columns * $tile + 2 * $outerExtra
            $height = [long]$rows * $tile + 2 * $outerExtra
            if ($width -gt 32767 -or $height -gt 32767) { throw 'Output width and height must each be 32,767 px or less.' }
            $names = if ($gridNames) { $gridNames } else { @(Get-GridSelectedNames $panel $source $filterOutput ($columns * $rows)) }
            $names = @($names | Where-Object { $_ })
            if (-not $names.Count) { throw 'No GIFs are selected. Add GIFs to the folder or change the selection.' }
            $timings = @(foreach ($name in $names) {
                try { (Get-GifPaletteInfo ([IO.FileInfo](Join-Path $source $name))).Timing }
                catch { throw "Could not read GIF frames from $name." }
            })
            $frameCounts = @($timings | ForEach-Object { $_.Frames })
            if ($settings.Detect.Checked) {
                $fps = Get-NativeClock $timings
                $rates.Source = $fps
                if (!$settings.Interpolate.Checked) { $rates.Target = $fps }
                if ($exportGif -and $rates.Target -gt 100) { $rates.Target = 100 }
                $cycle = Get-TimingCycle $timings $fps
            } else { $cycle = Get-GridCycle $frameCounts }
            $plan = Get-GridFramePlan $rates $cycle
            $labels = for ($i = 0; $i -lt $names.Count; $i++) {
                "[tile$i]"
            }
            $filters = for ($i = 0; $i -lt $names.Count; $i++) {
                $bg = Get-GifBackground $source $names[$i]
                $tileColor = if ($bg.Enabled) { '0x' + $bg.Hex } else { $color }
                $x = @('0','(ow-iw)/2','ow-iw')[$settings.Horizontal.Tag]
                $y = @('0','(oh-ih)/2','oh-ih')[$settings.Vertical.Tag]
                $flatten = (Get-BackgroundFilter $tileColor).Replace('[fg]',"[fg$i]").Replace('[bg]',"[bg$i]").Replace('[base]',"[base$i]")
                $tileFilter = "format=rgba,scale=${size}:${size}:flags=neighbor:force_original_aspect_ratio=decrease,pad=${size}:${size}:${x}:${y}:color=$tileColor,$flatten,setsar=1"
                $method = $motionModes[$settings.InterpolationMethod.Text]
                if ($settings.Interpolate.Checked -and $method -ne 'fps') {
                    $side = [Math]::Max(32,$size)
                    $tileFilter += ",format=yuv444p,pad=${side}:${side}:0:0,minterpolate=fps=$($rates.Target):${method}:scd=none,crop=${size}:${size}:0:0"
                } else { $tileFilter += ",fps=fps=$($rates.Target):round=up" }
                "[${i}:v]$tileFilter,pad=${tile}:${tile}:${pad}:${pad}:color=$color,trim=end_frame=$($plan.OutputFrames)[tile$i]"
            }
            $stack = ''
            $inputLabel = '[tile0]'
            if ($names.Count -gt 1) {
                $positions = for ($i = 0; $i -lt $names.Count; $i++) {
                    "$(($i % $columns) * $tile)_$([Math]::Floor($i / $columns) * $tile)"
                }
                $stack = ($labels -join '') + "xstack=inputs=$($names.Count):layout=$($positions -join '|'):shortest=1:fill=$color[stack];"
                $inputLabel = '[stack]'
            }
            $filter = ($filters -join ';') + ";${stack}${inputLabel}pad=${width}:${height}:${outerExtra}:${outerExtra}:color=$color,$tail,format=rgb24"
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
                $maxColors = $batchOptions.GifColorLimit
                if ($palette -eq 'Auto' -or $maxColors -eq 'Auto') {
                    if ($palette -eq 'Auto') { $palette = $match.Mode }
                    if ($maxColors -eq 'Auto') { $maxColors = $match.Colors }
                }
                $stats = $gifPalettes[$palette]
                $perFrame = [int]($stats -eq 'single')
                $dither = if ($match.Count -gt 0 -and $match.Count -lt [int]$maxColors) { 0 } else { $gifDithers[$batchOptions.GifDither] }
                $filter += ",split[frames][colors];[colors]palettegen=stats_mode=${stats}:max_colors=${maxColors}:reserve_transparent=0[palette];[frames][palette]paletteuse=new=${perFrame}:dither=$dither[v]"
            } else {
                $filter += '[v]'
            }
            for ($i = 0; $i -lt $names.Count; $i++) {
                @('-ignore_loop','1','-min_delay','0','-default_delay','10','-stream_loop','-1')
                if (!$settings.Detect.Checked) {
                    $inputRate = if ($rates.Numerator) { "$($rates.Numerator)/$($rates.Denominator)" } else { [string]$fps }
                    @('-r',$inputRate)
                } elseif ($timings[$i].Nominal -and $fps % $timings[$i].Nominal -eq 0) { @('-r',"$($timings[$i].Nominal)") }
                @('-i',(Join-Path $source $names[$i]))
            }
            @('-filter_complex', $filter, '-map', '[v]')
            if ($exportGif) {
                @('-c:v', 'gif', '-loop', '0', $target)
            } else {
                @('-c:v', 'libx264rgb', '-crf', '0', '-preset', 'slow', '-movflags', '+faststart', $target)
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
    $outputBase = $outputPath -replace '\.(png|mp4|gif)$', ''
    $defaultTarget = $outputBase + $extension
    Assert-OutputFilename $defaultTarget
    $group = New-Object Windows.Forms.GroupBox
    $group.Text = $title
    $group.Dock = 'Fill'
    $group.Margin = '4,2,4,2'
    $table = New-Object Windows.Forms.TableLayoutPanel
    $table.Dock = 'Fill'
    $table.Padding = '8,4,8,4'
    $table.ColumnCount = 3
    $table.RowCount = 5
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 102)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 110)))
    $hintHeight = if ($mode -eq 'telegram') { 23 } else { 0 }
    $layoutHeight = if ($mode -eq 'grid') { 40 } else { 0 }
    foreach ($height in 31,$hintHeight,31,34,$layoutHeight) {
        [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $height)))
    }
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
        if ($mode -eq 'grid' -and $row -eq 0) {
            $paths = New-Object Windows.Forms.TableLayoutPanel
            $paths.Dock = 'Fill'; $paths.Margin = '0,0,0,0'; $paths.ColumnCount = 2
            [void]$paths.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
            [void]$paths.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',72))
            $paths.Controls.Add($field,0,0)
            $reload = New-Object Windows.Forms.Button
            $reload.Text = 'Refresh'; $reload.Dock = 'Fill'
            $reload.Add_Click({
                $batchSession.Refresh = $true
                try { Refresh-GridImages } finally { $batchSession.Refresh = $false }
            })
            $paths.Controls.Add($reload,1,0)
            $table.Controls.Add($paths,1,$layoutRow)
        } else { $table.Controls.Add($field, 1, $layoutRow) }
        $table.Controls.Add($button, 2, $layoutRow)
        $button.Add_Click({
            & $selectPath $panel ($row -eq 1)
        }.GetNewClosure())
    }
    $options = New-Object Windows.Forms.FlowLayoutPanel
    $options.Dock = 'Fill'
    $options.WrapContents = $true
    $table.Controls.Add($options, 0, 3)
    $table.SetColumnSpan($options, 2)
    $panel.Options = $options
    $run = New-Object Windows.Forms.Button
    $run.Text = 'Run'
    $actions = New-Object Windows.Forms.TableLayoutPanel
    $actions.Dock = 'Top'
    $actions.Margin = '0,0,0,0'
    $actions.Height = 34
    $actions.ColumnCount = 2
    [void]$actions.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent',100))
    [void]$actions.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute',36))
    $table.Controls.Add($actions, 2, 3)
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
    $stream = [IO.MemoryStream]::new($bytes)
    try {
        $image = [Drawing.Image]::FromStream($stream)
        try { $box.Tag = [Drawing.Bitmap]::new($image) } finally { $image.Dispose() }
    } finally { $stream.Dispose() }
    $box.Width = 176
    $box.DropDownWidth = 220
    $box.DrawMode = 'OwnerDrawFixed'
    $box.ItemHeight = [Math]::Max(28,$box.Font.Height + 6)
    # WinForms reports the normal combo preferred height even for taller owner-drawn items.
    $box.Parent.MinimumSize = [Drawing.Size]::new(0,($box.ItemHeight + 8 + $box.Margin.Vertical))
    $box.Add_DrawItem({
        param($sender,$e)
        $e.DrawBackground()
        if ($e.Index -lt 0) { return }
        $bounds = $e.Bounds
        $width = [Math]::Min(96,[Math]::Max(1,$bounds.Width - 100))
        $dest = [Drawing.Rectangle]::new(($bounds.Right - $width - 2),($bounds.Y + [int](($bounds.Height - 24) / 2)),$width,24)
        $src = [Drawing.Rectangle]::new(0,($e.Index * 24),96,24)
        $e.Graphics.DrawImage($sender.Tag,$dest,$src,[Drawing.GraphicsUnit]::Pixel)
        $label = [Drawing.Rectangle]::new(($bounds.X + 2),$bounds.Y,($dest.Left - $bounds.X - 4),$bounds.Height)
        [Windows.Forms.TextRenderer]::DrawText($e.Graphics,[string]$sender.Items[$e.Index],$e.Font,$label,$e.ForeColor,'Left,VerticalCenter,NoPadding')
        $e.DrawFocusRectangle()
    })
    $box.Add_Disposed({ param($sender,$e) $sender.Tag.Dispose() })
    $validationTip.SetToolTip($box,'Same gradient reduced to two colors with each FFmpeg dithering method')
}

function Add-UnitLabel($inputRow, [string]$unit) {
    $suffix = New-Object Windows.Forms.Label
    $suffix.Text = $unit
    $suffix.AutoSize = $true
    $suffix.Margin = '3,5,0,0'
    $inputRow.Controls.Add($suffix)
}

function New-DigitTextBox {
    if (-not ('AnimationDigitTextBox' -as [type])) {
        Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class AnimationDigitTextBox : TextBox {
    public AnimationDigitTextBox() {
        ImeMode = ImeMode.Disable;
    }

    private static bool DigitsOnly(string text) {
        foreach (char c in text) {
            if (c < '0' || c > '9') return false;
        }
        return true;
    }

    protected override void OnKeyPress(KeyPressEventArgs e) {
        base.OnKeyPress(e);
        if (!Char.IsControl(e.KeyChar) && (e.KeyChar < '0' || e.KeyChar > '9'))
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
    return (New-Object AnimationDigitTextBox)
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
    $field = if ($key -eq 'Color') { New-Object Windows.Forms.TextBox } else { New-DigitTextBox }
    $field.Text = "$default"
    $field.Width = $width
    $field.Margin = '0,2,5,0'
    $inputRow.Controls.Add($field)
    $panel.Settings[$key] = $field
    if ($unit) { Add-UnitLabel $inputRow $unit }
}

function Add-Color($panel) {
    Add-Setting $panel 'Color' 'Background Color (HEX) #' $startupSettings.background_color 63
    $field = $panel.Settings.Color
    $picker = New-Object Windows.Forms.Button
    $picker.Text = 'Pick...'
    $picker.Size = New-Object Drawing.Size(52, 25)
    $picker.Margin = '0,0,0,0'
    $picker.Add_Click({
        $dialog = New-Object Windows.Forms.ColorDialog
        $dialog.FullOpen = $true
        $hex = $field.Text.Trim() -replace '^#', ''
        if ($hex -match '^[0-9a-f]{6}$') {
            $dialog.Color = [Drawing.ColorTranslator]::FromHtml("#$hex")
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

function Select-Path($panel, [bool]$save) {
    $field = if ($save) { $panel.Target } else { $panel.Source }
    if ($panel.Mode -eq 'grid' -and -not $save) {
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Select a folder containing GIFs'
        $dialog.SelectedPath = if ([IO.Directory]::Exists($field.Text)) { $field.Text } else { $scriptDir }
        try {
            if ($dialog.ShowDialog($form) -eq 'OK') { $field.Text = $dialog.SelectedPath }
        } finally { $dialog.Dispose() }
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

function New-ConversionProcessInfo($arguments) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $ffmpeg
    $info.WorkingDirectory = $scriptDir
    $info.Arguments = ((@('-hide_banner', '-nostdin', '-nostats', '-loglevel', 'error', '-n') + $arguments) |
        ForEach-Object { Quote-Argument $_ }) -join ' '
    if ($info.Arguments.Length + $info.FileName.Length -gt 32000) {
        throw 'The paths and filter settings exceed the Windows command line limit. Try shorter paths or use fewer GIFs per grid.'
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
            if (-not [IO.Directory]::Exists($source)) { throw 'Select an existing folder of GIFs.' }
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
        if ($panel.Mode -eq 'grid' -and ($numbered -or $panel.Extension -eq '.gif')) {
            $batches = @(Get-GridBatches $panel $source $target)
            $sharedMatch = $null
            if ($panel.Extension -eq '.gif' -and !$individualGif.Checked) {
                $sharedMatch = Get-BatchPaletteMatch $source @($batches | ForEach-Object { $_.Names }) $batchSession.Shared.Background
            }
        }
        $outputs = if ($numbered) {
            if (-not $batches.Count) { throw 'No GIFs are selected. Add GIFs to the folder or change the selection.' }
            $basename = [IO.Path]::GetFileNameWithoutExtension($target)
            $included = @($batches | Where-Object { $_.Options.Export }).Count
            if (!$included) { throw 'Select at least one grid for export in All grids.' }
            $sequence = 0
            for ($index = 0; $index -lt $batches.Count; $index++) {
                if (!$batches[$index].Options.Export) { continue }
                $sequence++
                $number = if ($keepGridNumbers.Checked) { Format-GridNumber ($index + 1) $batches.Count }
                          else { Format-GridNumber $sequence $included }
                $filename = '{0}_{1}{2}' -f $basename, $number, $panel.Extension
                $final = Join-Path $targetDir $filename
                Assert-OutputFilename $final
                $staged = Join-Path $stagePath $filename
                $options = if (!$individualGif.Checked) { $batchSession.Shared } else { $batches[$index].Options }
                $arguments = @(Get-Arguments $panel $source $staged $target $batches[$index].Names $options $sharedMatch)
                @{ Staged = $staged; Target = $final; Info = (New-ConversionProcessInfo $arguments) }
            }
        } else {
            $staged = Join-Path $stagePath ([IO.Path]::GetFileName($target))
            if ($panel.Mode -eq 'grid' -and $batches.Count) {
                $options = if (!$individualGif.Checked) { $batchSession.Shared } else { $batches[0].Options }
                $arguments = @(Get-Arguments $panel $source $staged $target $batches[0].Names $options $sharedMatch)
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

function Show-AnimationHome {
    $launcherForm = New-Object Windows.Forms.Form
    $launcherForm.Text = 'FFmpeg Animation Tools'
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
        @{ Mode = 'grid'; Title = 'GIF Grid'; Detail = 'Arrange and preview looping GIFs'; Color = [Drawing.Color]::FromArgb(57, 78, 108) }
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
if ($mode -notin 'frames','telegram','gif','grid') {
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
    $workspaceSplit.SplitterWidth = 6
    $workspaceSplit.SplitterDistance = [int]($form.ClientSize.Width * 0.56)
    $workspaceSplit.Panel1MinSize = 484
    $workspaceSplit.Panel2MinSize = 215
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
    $activePanel = $telegram
}

if ($mode -eq 'gif') {
    $gif = New-Panel 'GIF to MP4' 'gif' 'GIF file' '.mp4'
    Add-Color $gif
    Add-Clone $gif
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
    $grid = New-Panel 'GIF Grid' 'grid' 'GIF folder' $gridExtension
    Add-Color $grid
    $paletteButton = New-Object Windows.Forms.Button
    $paletteButton.Text = 'Palette...'; $paletteButton.AutoSize = $true
    $grid.Settings.Color.Parent.Controls.Add($paletteButton)
    $paletteButton.Add_Click({
        try {
            $groups = if ($individualGif.Checked) { $previewCache.Batches[$previewCache.Selected] } else { $previewCache.Batches }
            $value = Select-PaletteColor $form @(Get-PaletteEntries $previewCache.Folder $groups)
            if ($value) { $grid.Settings.Color.Text = $value }
        } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Background color') }
    })

    Add-Setting $grid 'Fps' 'Source FPS' $startupSettings.fps 45
    $detect = New-Object Windows.Forms.CheckBox
    $detect.Text = 'From GIFs'; $detect.AutoSize = $true; $detect.Checked = $startupSettings.detect_source_fps
    $grid.Settings.Detect = $detect
    $grid.Settings.Fps.Parent.Controls.Add($detect)
    $grid.Settings.Fps.Enabled = !$detect.Checked
    $detect.Add_CheckedChanged({
        $grid.Settings.Fps.Enabled = !$detect.Checked
        if (!$detect.Checked -and $grid.Settings.Fps.Text -notmatch '^\d+$') {
            $grid.Settings.Fps.Text = [string]$startupSettings.fps
        }
        Refresh-GridImages
    })
    Add-Clone $grid

    $formatLabel = New-Object Windows.Forms.Label
    $formatLabel.Text = 'Output format'
    $formatRow = New-OptionCell $grid.Options $formatLabel
    foreach ($extension in '.mp4', '.gif') {
        $formatButton = New-Object Windows.Forms.RadioButton
        $formatButton.Text = $extension.TrimStart('.').ToUpperInvariant()
        $formatButton.Tag = $extension
        $formatButton.AutoSize = $true
        $formatButton.Margin = '0,3,8,0'
        $formatRow.Controls.Add($formatButton)
        $formatButton.Checked = $extension -eq $grid.Extension
        $formatButton.Add_CheckedChanged({
            param($sender, $eventArgs)
            if (-not $sender.Checked) { return }
            $grid.Extension = [string]$sender.Tag
            if ($colorNotice) { Update-GridColorNotice }
            $grid.Settings.GifPalette.Enabled = $grid.Extension -eq '.gif'
            $grid.Settings.GifDither.Enabled = $grid.Extension -eq '.gif'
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
    $batchDefaults = @{ Background = $startupSettings.background_color; Export = $true; GifPalette = $startupSettings.gif_palette; GifColorLimit = [string]$startupSettings.gif_color_limit; GifDither = $startupSettings.gif_dither }
    $batchSession = @{ Folder = $null; Options = @{}; Active = $null; Shared = $batchDefaults.Clone(); SharedMatch = $null }
    $paletteMatch = @{ Count = 0; Colors = 256; Mode = 'Per frame'; Hint = 'Waiting for input GIFs' }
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
            $box.Width = 166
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
    $general = New-OptionGroup $grid.Options
    $general.FlowDirection = 'TopDown'
    New-ExportTopic $general 'Output' @($cells[0],$cells[3])
    New-ExportTopic $general 'Animation timing' @($cells[1],$cells[2])
    $timingTopic = $general.Controls[1]
    $timingTopic.Width = [Math]::Max($general.Controls[0].Width,$timingTopic.Width)
    $rateList = New-Object Windows.Forms.FlowLayoutPanel
    $rateList.Location = [Drawing.Point]::new(4,$timingTopic.Height)
    $rateList.Width = $timingTopic.Width - 8; $rateList.Height = 46
    $rateList.Visible = $false
    $rateList.WrapContents = $false; $rateList.AutoScroll = $true
    $timingTopic.Controls.Add($rateList)
    New-ExportTopic $grid.Options 'GIF encoding' @($cells[4],$cells[5],$cells[6])
    $encodingTopic = $cells[6].Parent
    $individualGif = New-Object Windows.Forms.CheckBox
    $individualGif.Text = 'Edit each grid separately'
    $individualGif.AutoSize = $true
    $scopeRow = New-Object Windows.Forms.FlowLayoutPanel
    $scopeRow.Location = [Drawing.Point]::new(4,$encodingTopic.Height)
    $scopeRow.AutoSize = $true
    $scopeRow.WrapContents = $false
    $encodingTopic.Controls.Add($scopeRow)
    $individualGif.Checked = $startupSettings.individual_gif_settings
    $individualGif.Enabled = $true
    $scopeRow.Controls.Add($individualGif)
    $resetGif = New-Object Windows.Forms.Button
    $resetGif.Text = 'Reset to defaults'
    $resetGif.AutoSize = $true
    $resetGif.Location = [Drawing.Point]::new(($individualGif.Right + 5),($encodingTopic.Height - 2))
    $scopeRow.Controls.Add($resetGif)
    $scopeRow.PerformLayout()
    $encodingTopic.Width = [Math]::Max($encodingTopic.Width,$scopeRow.PreferredSize.Width + 10)
    $encodingTopic.Height = $scopeRow.Top + $scopeRow.PreferredSize.Height + 5
    $resetGif.Enabled = $false
    $individualGif.Add_CheckedChanged({
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        Show-BatchGifOptions $batch
    })
    $resetGif.Add_Click({
        if (!$batchSession.Active) { return }
        foreach ($key in 'GifPalette','GifColorLimit','GifDither') { $batchSession.Active[$key] = $batchDefaults[$key] }
        $batchSession.Active.Background = $batchDefaults.Background
        $batchSession.SharedMatch = $null
        $batch = if ($previewCache.Batches.Count) { $previewCache.Batches[$previewCache.Selected] }
        Show-BatchGifOptions $batch
        $preview.Invalidate(); $smallPreviews.Invalidate()
    })
    $colorNotice = New-Object Windows.Forms.Label
    $colorNotice.Location = [Drawing.Point]::new(6,($encodingTopic.Height - 2))
    $colorNotice.AutoSize = $true
    $colorNotice.MaximumSize = [Drawing.Size]::new(($encodingTopic.Width - 12),0)
    $colorNotice.Visible = $false
    $encodingTopic.Controls.Add($colorNotice)
    $grid.Settings.GifColorLimit.Add_SelectedIndexChanged({
        if ($grid.Settings.GifColorLimit.SelectedIndex -ge 0) { Update-GridColorNotice }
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
    $gridTable.Controls.Add($layoutBox, 0, 4)
    $gridTable.SetColumnSpan($layoutBox, 3)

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
                    $slider.Enabled = [int]::TryParse($tileSizeField.Text.Trim(), [ref]$tileSize) -and $tileSize -ge 1 -and $tileSize -le 10000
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
    Add-GridLayoutInput $sizeInputs 'Size' 'GIF Size' $startupSettings.gif_size_px 1 0 'px'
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
    $splitIntoGrids.Text = 'Create multiple grids from selected GIFs'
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
    $grid.Settings.GifSelection = @{
        Folder = ''
        Excluded = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    $selectGifs = New-Object Windows.Forms.Button
    $selectGifs.Text = 'Manage input GIFs...'
    $selectGifs.AutoSize = $true
    $selectGifs.Margin = '4,5,4,0'
    $selectionRow = New-OptionGroup $layoutOptions
    $selectionRow.Controls.Add($selectGifs)
    $selectionCount = New-Object Windows.Forms.Label
    $selectionCount.AutoSize = $true
    $selectionCount.Margin = '7,9,0,0'
    $selectionCount.Visible = $false
    $selectionRow.Controls.Add($selectionCount)
    $gridHint = New-Object Windows.Forms.Label
    $gridHint.AutoSize = $true
    $gridHint.Margin = '4,4,4,4'
    $gridHint.Text = 'Sorted by filename (A to Z). Empty slots stay blank. Extra GIFs are skipped.'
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
    $previewBar.Height = 32
    $dockButton = New-Object Windows.Forms.Button
    $dockButton.Text = 'Undock preview'
    $dockButton.Dock = 'Right'
    $dockButton.Width = 120
    $previewBar.Controls.Add($dockButton)
    foreach ($caption in 'Clear selection','Select all') {
        $bulk = New-Object Windows.Forms.Button
        $bulk.Text = $caption
        $bulk.AutoSize = $true
        $bulk.Dock = 'Left'
        $bulk.Add_Click({ param($sender,$e)
            foreach ($batch in $previewCache.Batches) { $batch.Options.Export = $sender.Text -eq 'Select all' }
            $smallPreviews.Invalidate()
        })
        $previewBar.Controls.Add($bulk)
    }
    $previewGroup.Controls.Add($previewBar)
    $workspaceSplit.Panel2.Controls.Add($previewGroup)

    $previewWindow = New-Object Windows.Forms.Form
    $previewWindow.Text = 'Grid preview - Animation Tools'
    $previewWindow.Font = $form.Font
    $previewWindow.ShowIcon = $false
    $previewWindow.StartPosition = 'CenterParent'
    $previewWindow.MinimumSize = [Drawing.Size]::new(340,260)
    $previewWindow.ClientSize = [Drawing.Size]::new([Math]::Min(850,$desktop.Width - 24),[Math]::Min(620,$desktop.Height - 64))
    function Restore-DockedPreview {
        $workspaceSplit.Panel2Collapsed = $false
        $workspaceSplit.Panel2.Controls.Add($previewGroup)
        $dockButton.Text = 'Undock preview'
        $previewWindow.Hide()
        if ($previewWindow.Tag) {
            $form.Bounds = $previewWindow.Tag.Bounds
            $form.WindowState = $previewWindow.Tag.State
            $workspaceSplit.SplitterDistance = $previewWindow.Tag.Distance
        }
        $form.Activate()
        Update-OptionLayout
    }
    $dockButton.Add_Click({
        if ($previewWindow.Visible) { Restore-DockedPreview; return }
        $previewWindow.Tag = @{ Bounds = $form.Bounds; State = $form.WindowState; Distance = $workspaceSplit.SplitterDistance }
        $previewWindow.Controls.Add($previewGroup)
        $workspaceSplit.Panel2Collapsed = $true
        $dockButton.Text = 'Dock preview'
        if ($form.WindowState -ne 'Normal') { $previewWindow.Tag.Bounds = $form.RestoreBounds; $form.WindowState = 'Normal' }
        $area = [Windows.Forms.Screen]::FromControl($form).WorkingArea
        $form.Width = [Math]::Min($area.Width,[Math]::Max($form.MinimumSize.Width,$general.PreferredSize.Width + $encodingTopic.Width + 230))
        Update-OptionLayout
        $form.Height = [Math]::Min($area.Height,$container.Height + $form.Height - $gridViewport.ClientSize.Height + 4)
        $form.Top = [Math]::Max($area.Top,[Math]::Min($form.Top,$area.Bottom - $form.Height))
        $form.Left = [Math]::Max($area.Left,[Math]::Min($form.Left,$area.Right - $form.Width))
        $previewWindow.Show($form)
        Update-OptionLayout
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
    $previewPlayback = @{ Fps = 0; Total = [long]0; PaintedFrame = [long]-1; SidebarFrame = [long]-1 }

    $animationTimer = New-Object Windows.Forms.Timer
    $animationTimer.Interval = 33
    $previewTimer = New-Object Windows.Forms.Timer
    $previewTimer.Interval = 250

    function Clear-GridMiniatures {
        foreach ($miniature in $previewCache.Miniatures.Values) {
            Close-GifSelectionImage $miniature
        }
        $previewCache.Miniatures.Clear()
    }

    function Update-GridPreviewSidebar {
        $count = $previewCache.Batches.Count
        $showSidebar = $splitIntoGrids.Checked -and $count -gt 0
        $sidebarWidth = if ($showSidebar) { [Math]::Min(155, [int]($previewHost.Width * 0.30)) } else { 0 }
        $gutter = if ($showSidebar) { 8 } else { 0 }
        $preview.SetBounds(0, 0, [Math]::Max(1, $previewHost.Width - $sidebarWidth - $gutter), $previewHost.Height)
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
            try { $previewCache.Miniatures[$name] = Get-GridGifInfo (Join-Path $previewCache.Folder $name) $true }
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
            $size = Get-Integer $settings.Size 'GIF Size (px)' 1 10000
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 10000
            $hex = Get-Color $settings.Color
            $color = [Drawing.ColorTranslator]::FromHtml('#' + $hex.Substring(2))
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
                $brush.Color = if ($individualGif.Checked) { [Drawing.ColorTranslator]::FromHtml('#' + $batch.Options.Background.TrimStart('#')) } else { $color }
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
                            if ($sourceImage) { if ($detect.Checked) { [long]($sourceImage.Timing.Period * $rates.Source / 100) } else { $sourceImage.Frames } }
                        })
                        try { $batch.Cycle = Get-GridCycle $frameCounts }
                        catch { $batch.Cycle = 1 }
                    }
                    try {
                        $plan = Get-GridFramePlan $rates $batch.Cycle
                        $frameInBatch = Get-GridSourceFrame $rates $plan ($elapsedFrame % ($plan.OutputFrames + $copies))
                    } catch { $frameInBatch = 0 }
                    for ($i = 0; $i -lt $names.Count; $i++) {
                        $item = Get-GridMiniature $names[$i]
                        if (-not $item) { continue }
                        try {
                            $frame = if ($detect.Checked) { Get-NativeFrame $item $frameInBatch $rates.Source } else { [int]($frameInBatch % $item.Frames) }
                            if ($item.Frame -ne $frame) {
                                [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                                $item.Frame = $frame
                            }
                        } catch {
                            Close-GifSelectionImage $item
                            $previewCache.Miniatures[$names[$i]] = $null
                            continue
                        }
                        $longest = [Math]::Max($item.Width, $item.Height)
                        $w = [Math]::Max(1, [Math]::Round($size * $item.Width / $longest, [MidpointRounding]::AwayFromZero))
                        $h = [Math]::Max(1, [Math]::Round($size * $item.Height / $longest, [MidpointRounding]::AwayFromZero))
                        $dx = [Math]::Floor(($size - $w) * $settings.Horizontal.Tag / 2)
                        $dy = [Math]::Floor(($size - $h) * $settings.Vertical.Tag / 2)
                        $gifLeft = $extra + ($i % $columns) * $tile + $pad + $dx
                        $gifTop = $extra + [Math]::Floor($i / $columns) * $tile + $pad + $dy
                        $custom = $gifBackgrounds[(Join-Path $previewCache.Folder $names[$i])]
                        if ($custom.Enabled) {
                            $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $custom.Hex))
                            try { $graphics.FillRectangle($fill,[single]($left+($gifLeft-$dx)*$scale),[single]($top+($gifTop-$dy)*$scale),[single]($size*$scale),[single]($size*$scale)) } finally { $fill.Dispose() }
                        }
                        $graphics.DrawImage($item.Image, [single]($left + $gifLeft * $scale), [single]($top + $gifTop * $scale),
                            [single]($w * $scale), [single]($h * $scale))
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
        $batch = if ($index -ge 0 -and $index -lt $previewCache.Batches.Count) { $previewCache.Batches[$index] }
        Show-BatchGifOptions $batch
        $names = if ($index -ge 0 -and $index -lt $previewCache.Batches.Count) {
            $previewCache.Batches[$index].Names
        }
        $names = @($names | Where-Object { $_ })
        $signatures = @(foreach ($name in $names) {
            $file = [IO.FileInfo](Join-Path $previewCache.Folder $name)
            "$name/$($file.Length)/$($file.LastWriteTimeUtc.Ticks)"
        })
        if (($signatures -join '|') -cne ($previewCache.ImageKeys -join '|')) {
            $previous = @{}
            for ($i=0; $i -lt $previewCache.Items.Count; $i++) { $previous[$previewCache.ImageKeys[$i]] = $previewCache.Items[$i] }
            $previewCache.Items = @(for ($i=0; $i -lt $names.Count; $i++) {
                $key = $signatures[$i]
                if ($previous[$key]) { $previous[$key]; $previous.Remove($key) }
                else { try { Get-GridGifInfo (Join-Path $previewCache.Folder $names[$i]) $true } catch { $null } }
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
                $selectedCount = @($availableNames | Where-Object { -not $selection.Excluded.Contains($_) }).Count
                if ($selectedCount -lt $availableNames.Count) {
                    $selectionCount.Text = "$selectedCount of $($availableNames.Count) GIFs currently selected"
                    $selectionCount.Visible = $true
                }
            } catch { }
        }
        try {
            $columns = Get-Integer $grid.Settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $grid.Settings.Rows 'Rows' 1 2147483647
            if ([IO.Directory]::Exists($folder)) {
                $size = Get-Integer $grid.Settings.Size 'GIF Size (px)' 1 10000
                $padding = Get-Integer $grid.Settings.Padding 'Padding (px)' 0 10000
                $tile = $size + 2 * $padding
                $outerExtra = Get-GridOuterExtra $grid.Settings $padding
                if ([long]$rows * $tile + 2 * $outerExtra -le 32767 -and [long]$columns * $tile + 2 * $outerExtra -le 32767) {
                    $outputPath = try { Get-FullPath $grid.Target.Text } catch { $null }
                    if ($outputPath -and -not [IO.Path]::HasExtension($outputPath)) { $outputPath += $grid.Extension }
                    $batches = @(Get-GridBatches $grid $folder $outputPath)
                    if (-not $batches.Count -and ($grid.Settings.GifSelection.Folder -eq $folder.TrimEnd('\') -and $grid.Settings.GifSelection.Excluded.Count)) {
                        $previewCache.SourceError = 'No GIFs selected. Use Manage input GIFs to include files.'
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
            $file = [IO.FileInfo](Join-Path $folder $key)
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
                    (Get-GifPaletteInfo ([IO.FileInfo](Join-Path $folder $name))).Timing
                })
                $group.Clock = Get-NativeClock $groupTiming
                $groupTiming
            })
            $ratesFound = @($timings | ForEach-Object { $_.Rate } | Sort-Object -Unique)
            if (!$detect.Checked -and $grid.Settings.ChosenRate -and $grid.Settings.ChosenRate -notin $ratesFound) {
                $grid.Settings.ChosenRate = $null
            }
            $grid.Settings.NativeClock = if ($timings.Count) { Get-NativeClock $timings }
            if ($detect.Checked) {
                $grid.Settings.Fps.Text = if ($ratesFound.Count -eq 1) { '{0:0.###}' -f $ratesFound[0] }
                    elseif ($ratesFound.Count) { [string]$grid.Settings.NativeClock } else { [string]$startupSettings.fps }
            }
            if ($rateList.Tag -ne ($ratesFound -join '|')) {
                foreach ($button in @($rateList.Controls)) { $button.Dispose() }
                $rateList.Tag = $ratesFound -join '|'
                if ($ratesFound.Count -gt 1) {
                    foreach ($rate in @('Keep original timing') + $ratesFound) {
                        $button = New-Object Windows.Forms.Button
                        $button.AutoSize = $true; $button.Tag = if ($rate -is [string]) { $rate } else { $timings | Where-Object { $_.Rate -eq $rate } | Select-Object -First 1 }
                        $button.Text = if ($rate -is [string]) { $rate } else { '{0:0.###} FPS' -f $rate }
                        $button.Add_Click({ param($sender,$e)
                            if ($sender.Tag -is [string]) { $detect.Checked = $true; return }
                            $detect.Checked = $false
                            $grid.Settings.ChosenTiming = $sender.Tag
                            $grid.Settings.ChosenRate = $sender.Tag.Rate
                            $grid.Settings.ChosenText = '{0:0.###}' -f $sender.Tag.Rate
                            $grid.Settings.Fps.Text = $grid.Settings.ChosenText
                        })
                        $rateList.Controls.Add($button)
                    }
                }
                $rateList.Visible = $ratesFound.Count -gt 1
                $timingTopic.Height = $rateList.Top + $(if ($ratesFound.Count -gt 1) { $rateList.Height } else { 0 })
                Update-OptionLayout
            }
        } catch { $previewCache.SourceError = $_.Exception.Message }
        $batchSession.SharedMatch = $null
        Set-MainGridPreview ([Math]::Min($previewCache.Selected, [Math]::Max(0, $batches.Count - 1)))
        Update-GridPreviewSidebar
        $previewClock.Restart()
        if ($previewCache.Cycle -or $batches.Count -gt 1) { $animationTimer.Start() } else { $animationTimer.Stop() }
    }

    function Get-GridPreviewFrame {
        if ($previewPlayback.Total -le 0) { return [long]0 }
        return [long]([Math]::Floor($previewClock.Elapsed.TotalSeconds * $previewPlayback.Fps) % $previewPlayback.Total)
    }

    function Test-DarkPreviewColor([Drawing.Color]$color) {
        $red, $green, $blue = foreach ($channel in $color.R, $color.G, $color.B) {
            $value = $channel / 255.0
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
        $previewPlayback.Total = [long]0
        $font = $canvas.Font
        $ink = [Drawing.SystemBrushes]::WindowText
        try {
            $settings = $grid.Settings
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $size = Get-Integer $settings.Size 'GIF Size (px)' 1 10000
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 10000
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
        $frameInfo = if ($previewCache.Error) { $previewCache.Error } else { 'Select a GIF folder to play the preview.' }
        $frameIndex = [long]0
        $videoFrame = [long]0
        if ($previewCache.Cycle) {
            try {
                $rates = Get-GridFrameRates $settings $grid.Extension
                Set-NativePreviewRates $rates $previewCache.Batches[$previewCache.Selected]
                $plan = Get-GridFramePlan $rates $previewCache.Cycle
                $copies = if ($grid.Check.Checked) { Get-Integer $settings.Clone 'Frame copies' 0 2147483647 } else { 0 }
                $total = $plan.OutputFrames + $copies
                $previewPlayback.Fps = $rates.Target
                $previewPlayback.Total = $total
                $frameIndex = Get-GridPreviewFrame
                $videoFrame = Get-GridSourceFrame $rates $plan $frameIndex
                $previewPlayback.PaintedFrame = $frameIndex
                $frameInfo = "Frame $($frameIndex + 1) / $total  |  $($rates.Target) FPS  |  $($previewCache.Names.Count) GIFs"
                if ($settings.Interpolate.Checked) { $frameInfo += '  |  Interpolated on export' }
                if ($copies) { $frameInfo += "  |  $copies cloned" }
            } catch { $frameInfo = $_.Exception.Message }
        }
        if ($previewCache.Batches.Count -gt 1) { $frameInfo = "Grid $(Format-GridNumber ($previewCache.Selected + 1) $previewCache.Batches.Count)  |  $frameInfo" }
        $canvas.AccessibleDescription = "$dimensions. $tileInfo. $padInfo. $frameInfo"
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
            $color = [Drawing.ColorTranslator]::FromHtml($colorLabel)
        } catch { }
        $darkBackground = Test-DarkPreviewColor $color

        $gridLine = if ($darkBackground) { [Drawing.Pens]::White } else { [Drawing.Pens]::Black }
        $swatchGap = 9
        # Allocate the image before reserving space for any annotations.
        $minScale = 100.0 / [Math]::Min($width,$height)
        $header = $font.Height + 12
        $minWidth = [int][Math]::Ceiling($width * $minScale) + 8
        $minHeight = [int][Math]::Ceiling($height * $minScale) + $header + 4
        $minimum = [Drawing.Size]::new($minWidth,$minHeight)
        if ($canvas.AutoScrollMinSize -ne $minimum) { $canvas.AutoScrollMinSize = $minimum }
        $canvasWidth = [Math]::Max($canvas.ClientSize.Width,$minWidth)
        $canvasHeight = [Math]::Max($canvas.ClientSize.Height,$minHeight)
        $offset = $canvas.AutoScrollPosition
        $graphics.TranslateTransform($offset.X,$offset.Y)
        $graphics.DrawString($frameInfo, $font, $ink, 4, 4)
        $showDimensions = ($canvasWidth - 48 -ge $width * $minScale) -and
                          ($canvasHeight - $header - 35 -ge $height * $minScale)
        $plotLeft = if ($showDimensions) { 36 } else { 4 }
        $bottomMargin = if ($showDimensions) { 35 } else { 4 }
        $availableWidth = $canvasWidth - $plotLeft - 4
        $showSwatch = $availableWidth - $swatchGap -ge ($width + 100) * $minScale
        $scaledWidth = $width
        if ($showSwatch) { $availableWidth -= $swatchGap; $scaledWidth += 100 }
        $maxRows = [Math]::Max(0,[Math]::Floor(($canvasHeight - $header - $bottomMargin - $height * $minScale - 20) / $measureLineHeight))
        $reservedRows = 0
        do {
            $plotTop = $header
            if ($reservedRows) { $plotTop += 20 + $reservedRows * $measureLineHeight }
            $availableHeight = $canvasHeight - $plotTop - $bottomMargin
            $scale = [Math]::Min($availableWidth / $scaledWidth,$availableHeight / $height)
            $x = $plotLeft + ($availableWidth - $scaledWidth * $scale) / 2
            $measureLayout = @()
            $usedRows = 0
            if ($maxRows) {
                $measureLayout = @(Get-GridMeasureLayout $measures $x $scale $canvasWidth | Where-Object { $_.Lane -lt $maxRows })
                $usedRows = 1 + ($measureLayout | ForEach-Object Lane | Measure-Object -Maximum).Maximum
            }
            $needsMoreRows = $usedRows -gt $reservedRows
            if ($needsMoreRows) { $reservedRows = $usedRows }
        } while ($needsMoreRows)
        $step = $cell * $scale
        $inset = $pad * $scale
        $inner = $size * $scale
        $y = $plotTop + ($availableHeight - $height * $scale) / 2
        $right = $x + $width * $scale
        $bottom = $y + $height * $scale
        $line = [Drawing.SystemPens]::ControlDarkDark
        $gridX = $x + $outerExtra * $scale
        $gridY = $y + $outerExtra * $scale
        $measureY = $y - 12 - $usedRows * $measureLineHeight
        Draw-GridPreviewGuides $graphics $measureLayout $measureY $measureLineHeight $y
        foreach ($measure in $measureLayout) {
            Draw-GridPreviewMeasure $graphics $font $measure ($measureY + $measure.Lane * $measureLineHeight)
        }
        if ($showDimensions) {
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
        $swatchWidth = [Math]::Max(1, 100 * $scale)
        $brush = New-Object Drawing.SolidBrush($color)
        try {
            $graphics.FillRectangle($brush, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
            if ($showSwatch) { $graphics.FillRectangle($brush, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y)) }
        } finally { $brush.Dispose() }
        if ($outerExtra -gt 0) {
            $graphics.DrawRectangle($gridLine, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
        }
        if ($showSwatch) {
            $graphics.DrawRectangle($line, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y))
            if ($showDimensions -and $canvasWidth - ($widthLabelX + $widthLabelSize.Width) -gt 80) {
                $graphics.DrawString($colorLabel, $font, $ink, [single][Math]::Min($swatchX, $canvasWidth - 75), [single]($bottom + 14))
            }
        }
        # Below three display pixels per tile, individual slots cannot be drawn legibly.
        if ($step -lt 3) {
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
        for ($row = $firstRow; $row -lt $lastRow; $row++) {
            for ($column = $firstColumn; $column -lt $lastColumn; $column++) {
                $left = $gridX + $column * $step
                $top = $gridY + $row * $step
                $index = $row * $columns + $column
                $item = if ($index -lt $previewCache.Items.Count) { $previewCache.Items[$index] }
                if ($item -and $inner -ge 5) {
                    $custom = $gifBackgrounds[(Join-Path $previewCache.Folder $previewCache.Names[$index])]
                    if ($custom.Enabled) {
                        $fill = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#' + $custom.Hex))
                        try { $graphics.FillRectangle($fill,[single]($left+$inset),[single]($top+$inset),[single]$inner,[single]$inner) } finally { $fill.Dispose() }
                    }
                    $frame = if ($detect.Checked) { Get-NativeFrame $item $videoFrame $rates.Source } else { [int]($videoFrame % $item.Frames) }
                    if ($item.Frame -ne $frame) {
                        [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                        $item.Frame = $frame
                    }
                    $longest = [Math]::Max($item.Width, $item.Height)
                    $w = [Math]::Max(1, [Math]::Round($size * $item.Width / $longest, [MidpointRounding]::AwayFromZero))
                    $h = [Math]::Max(1, [Math]::Round($size * $item.Height / $longest, [MidpointRounding]::AwayFromZero))
                    $dx = [Math]::Floor(($size - $w) * $settings.Horizontal.Tag / 2)
                    $dy = [Math]::Floor(($size - $h) * $settings.Vertical.Tag / 2)
                    $rect = [Drawing.Rectangle]::new(
                        [int]($left + ($pad + $dx) * $scale),
                        [int]($top + ($pad + $dy) * $scale),
                        [Math]::Max(1, [int]($w * $scale)), [Math]::Max(1, [int]($h * $scale)))
                    $graphics.DrawImage($item.Image, $rect, 0, 0, $item.Width, $item.Height,
                        [Drawing.GraphicsUnit]::Pixel)
                } elseif (-not $previewCache.Names.Count) {
                    $graphics.FillRectangle([Drawing.Brushes]::WhiteSmoke, [single]($left + $inset), [single]($top + $inset), [single]$inner, [single]$inner)
                    if ($inner -ge 30) {
                        $graphics.DrawString('GIF', $font, $ink, [single]($left + $step/2 - 10), [single]($top + $step/2 - 7))
                    }
                }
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
    $grid.Settings.Color.Add_TextChanged({
        if ($batchSession.Active -and $grid.Settings.Color.Text -match '^#?[0-9a-f]{6}$') {
            $batchSession.Active.Background = $grid.Settings.Color.Text
            $batchSession.SharedMatch = $null
            Show-BatchGifOptions $previewCache.Batches[$previewCache.Selected]
        }
        $preview.Invalidate(); $smallPreviews.Invalidate()
    })
    $splitIntoGrids.Add_CheckedChanged({
        $keepGridNumbers.Enabled = $splitIntoGrids.Checked
        $gridHint.Text = if ($splitIntoGrids.Checked) { 'Sorted by filename (A to Z). Outputs are numbered. The last grid can have empty slots.' }
            else { 'Sorted by filename (A to Z). Empty slots stay blank. Extra GIFs are skipped.' }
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
            [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not select GIFs', 'OK', 'Warning')
        }
    })
    $previewTimer.Add_Tick({
        if ($form.Visible -and -not $layoutState.Resizing) { Refresh-GridImages }
    })
    $animationTimer.Add_Tick({
        if ($layoutState.Resizing) { return }
        if ($preview.Visible -and $previewPlayback.Total -gt 1 -and
            (Get-GridPreviewFrame) -ne $previewPlayback.PaintedFrame) {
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
                if ($sender.Checked) { $preview.Invalidate(); $smallPreviews.Invalidate() }
            })
        }
    }
    $interpolate.Add_CheckedChanged({
        $methodBox.Enabled = $interpolate.Checked
        $targetRate.Enabled = $interpolate.Checked
        $previewClock.Restart()
        $preview.Invalidate()
        $smallPreviews.Invalidate()
    })
    $targetRate.Add_TextChanged({ $previewClock.Restart(); $preview.Invalidate(); $smallPreviews.Invalidate() })
    $grid.Settings.Fps.Add_TextChanged({ $previewClock.Restart(); $preview.Invalidate() })
    $grid.Settings.Clone.Add_TextChanged({ $previewClock.Restart(); $preview.Invalidate() })
    $grid.Check.Add_CheckedChanged({ $previewClock.Restart(); $preview.Invalidate() })
    foreach ($field in $grid.Settings.Columns,$grid.Settings.Rows,$grid.Settings.Size,$grid.Settings.Padding,$grid.Source,$grid.Target) {
        $field.Add_TextChanged({
            $preview.Invalidate()
            $previewTimer.Stop()
            if ($form.Visible) { $previewTimer.Start() }
        })
    }
    $activePanel = $grid
}

$form.Text = $activePanel.Group.Text + ' - Animation Tools'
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
            $container.Width = [Math]::Max(1, $clientWidth - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth)
            $scroll = $gridViewport.AutoScrollPosition
            if ($scroll.X -lt 0) { $gridViewport.AutoScrollPosition = [Drawing.Point]::new(0, -$scroll.Y) }
        }
        $viewportWidth = $clientWidth - $container.Padding.Horizontal
        if ($mode -ne 'telegram') { $viewportWidth -= [Windows.Forms.SystemInformation]::VerticalScrollBarWidth + 4 }
        $container.ColumnStyles[0].SizeType = 'Absolute'
        $container.ColumnStyles[0].Width = [Math]::Max(1, $viewportWidth)
        $container.PerformLayout()
        $passes = if ($layoutState.Resizing) { 1 } else { 2 }
        for ($pass = 0; $pass -lt $passes; $pass++) {
            $container.SuspendLayout()
            try {
                foreach ($pane in $panels) {
                    $table = $pane.Group.Controls[0]
                    if ($pane.Mode -notin 'frames','grid') { Set-OptionGrid $pane.Options }
                    $available = New-Object Drawing.Size(([Math]::Max(1, $pane.Options.ClientSize.Width)), 0)
                    $optionsHeight = [Math]::Max(34, $pane.Options.GetPreferredSize($available).Height + $pane.Options.Margin.Vertical)
                    $table.RowStyles[3].Height = $optionsHeight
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
                        $gridWidth = [Math]::Max(20, [Math]::Min($gridTable.ClientSize.Width, $viewportWidth) - $gridTable.Padding.Horizontal - 34)
                        $layoutInputs.Width = $gridWidth
                        $sizeInputs.Margin = if ($axisInputs.PreferredSize.Width + $sizeInputs.PreferredSize.Width + 12 -le $gridWidth) {
                            '12,0,0,0'
                        } else { '0,0,0,0' }
                        $layoutInputs.Height = $layoutInputs.GetPreferredSize((New-Object Drawing.Size($gridWidth,0))).Height
                        $gridHint.MaximumSize = New-Object Drawing.Size(($gridWidth - $gridHint.Margin.Horizontal), 0)
                        $layoutOptions.PerformLayout()
                        $gridHeight = $gridHint.Bottom + $gridHint.Margin.Bottom + 28
                        $table.RowStyles[4].Height = $gridHeight
                        $height += $gridHeight - 40
                        $container.Height = $height + $container.Padding.Vertical + 4
                    }
                    $container.RowStyles[$container.GetRow($pane.Group)].Height = $height
                }
            } finally { $container.ResumeLayout($true) }
        }
        if ($mode -eq 'grid' -and $workspaceSplit.Panel2Collapsed -and $form.WindowState -eq 'Normal' -and !$layoutState.Resizing) {
            $needed = $container.Height + $form.Height - $gridViewport.ClientSize.Height + 4
            $available = [Windows.Forms.Screen]::FromControl($form).WorkingArea
            if ($gridViewport.ClientSize.Height -lt $container.Height -and $form.Height -lt $available.Height) {
                $form.Height = [Math]::Min($available.Height,$needed)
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
