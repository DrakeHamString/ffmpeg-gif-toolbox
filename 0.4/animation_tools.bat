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

function Get-Arguments($panel, [string]$source, [string]$target) {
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
            $name = [IO.Path]::GetFileNameWithoutExtension($source)
            if ($name -notmatch '^(.*?)([0-9]+)$') {
                throw 'Select the first numbered PNG in the sequence, such as animation_0001.png.'
            }
            $prefix = $Matches[1]
            $digits = $Matches[2]
            $start = 0
            if (-not [int]::TryParse($digits, [ref]$start)) { throw 'The number in the first PNG filename is too large.' }
            $format = if ($digits.Length -gt 1 -and $digits.StartsWith('0')) { '%0' + $digits.Length + 'd' } else { '%d' }
            $directory = [IO.Path]::GetDirectoryName($source)
            $pattern = (Join-Path $directory $prefix).Replace('%','%%')
            # Join-Path may omit the final separator when the prefix is empty.
            if (-not $prefix) { $pattern = $directory.TrimEnd('\').Replace('%','%%') + '\' }
            $pattern += $format + [IO.Path]::GetExtension($source)
            $filter = "color=c=${color}:s=${size}x${size}:r=$fps[bg];[0:v]format=rgba,pad='$side':'$side':(ow-iw)/2:(oh-ih)/2:color=$color,scale=${size}:${size}:flags=neighbor[fg];[bg][fg]overlay=shortest=1:format=auto,$tail,format=yuv420p[v]"
            @('-framerate', "$fps", '-start_number', "$start", '-start_number_range', '1', '-i', $pattern,
                '-filter_complex', $filter, '-map', '[v]', '-c:v', 'libx264', '-crf', '12',
                '-preset', 'slow', '-movflags', '+faststart', $target)
        }
        'grid' {
            $color = Get-Color $settings.Color
            $size = Get-Integer $settings.Size 'GIF Size (px)' 1 10000
            $pad = Get-Integer $settings.Padding 'Padding (px)' 0 10000
            $fps = Get-Integer $settings.Fps 'Frames per second' 1 2147483647
            $columns = Get-Integer $settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $settings.Rows 'Rows' 1 2147483647
            $tile = $size + 2 * $pad
            $width = [long]$columns * $tile
            $height = [long]$rows * $tile
            if ($width -gt 32767 -or $height -gt 32767) { throw 'Output width and height must each be 32,767 px or less.' }
            $names = @(Get-SortedGifNames $source | Select-Object -First ($columns * $rows))
            if (-not $names.Count) { throw 'The folder must contain at least one GIF.' }
            $frameCounts = @(foreach ($name in $names) {
                try { (Get-GridGifInfo (Join-Path $source $name) $false).Frames }
                catch { throw "Could not read GIF frames from $name." }
            })
            $cycle = Get-GridCycle $frameCounts
            $tileFilter = "format=rgba,scale=${size}:${size}:flags=neighbor:force_original_aspect_ratio=decrease,pad=${tile}:${tile}:(ow-iw)/2:oh-ih-${pad}:color=$color,setsar=1"
            $labels = for ($i = 0; $i -lt $names.Count; $i++) {
                "[tile$i]"
            }
            $filters = for ($i = 0; $i -lt $names.Count; $i++) {
                "[${i}:v]$tileFilter[tile$i]"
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
            $background = Get-BackgroundFilter $color
            $filter = ($filters -join ';') + ";${stack}${inputLabel}pad=${width}:${height}:0:0:color=$color,trim=end_frame=$cycle,$background,$tail,format=rgb24[v]"
            for ($i = 0; $i -lt $names.Count; $i++) {
                $repeats = [long]($cycle / $frameCounts[$i]) - 1
                @('-ignore_loop', '1', '-stream_loop', "$repeats", '-r', "$fps", '-i', (Join-Path $source $names[$i]))
            }
            @('-filter_complex', $filter, '-map', '[v]', '-c:v', 'libx264rgb', '-crf', '0',
                '-preset', 'slow', '-movflags', '+faststart', $target)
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
    try { $panel.Target.Text = Join-Path $scriptDir ($baseName + $panel.Extension) }
    finally { $panel.SettingTarget = $false }
}

function New-Panel($title, $mode, $sourceLabel, $defaultSource, $defaultTarget, $extension) {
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
    $source.Text = Join-Path $scriptDir $defaultSource
    $target.Text = Join-Path $scriptDir ($defaultTarget + $extension)
    $panel = @{ Mode = $mode; Source = $source; Target = $target; Extension = $extension
        TargetEdited = $false; SettingTarget = $false; Settings = @{}; Group = $group
        Height = $panelHeight }
    $setDefault = ${function:Set-DefaultTarget}
    $selectPath = ${function:Select-Path}
    $startConversion = ${function:Start-Conversion}
    $source.Add_TextChanged({
        if ($panel.TargetEdited) { return }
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
        $table.Controls.Add($field, 1, $layoutRow)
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
        $run.Anchor = 'Top, Left, Right'
    $run.Height = 28
    $table.Controls.Add($run, 2, 3)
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

function Add-UnitLabel($inputRow, [string]$unit) {
    $suffix = New-Object Windows.Forms.Label
    $suffix.Text = $unit
    $suffix.AutoSize = $true
    $suffix.Margin = '3,5,0,0'
    $inputRow.Controls.Add($suffix)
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
    $field = New-Object Windows.Forms.TextBox
    $field.Text = "$default"
    $field.Width = $width
    $field.Margin = '0,2,5,0'
    $inputRow.Controls.Add($field)
    $panel.Settings[$key] = $field
    if ($unit) { Add-UnitLabel $inputRow $unit }
}

function Add-Color($panel) {
    Add-Setting $panel 'Color' 'Background Color (HEX) #' '151e27' 63
    $field = $panel.Settings.Color
    $picker = New-Object Windows.Forms.Button
    $picker.Text = 'Pick...'
    $picker.Size = New-Object Drawing.Size(52, 25)
    $picker.Margin = '0,0,0,0'
    $picker.Add_Click({
        $dialog = New-Object Windows.Forms.ColorDialog
        $dialog.FullOpen = $true
        $hex = $field.Text.Trim() -replace '^#', ''
        if ($hex -match '^[0-9a-fA-F]{6}$') {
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

function Add-Clone($panel, [bool]$enabled) {
    $check = New-Object Windows.Forms.CheckBox
    $check.Text = 'Clone last frame'
    $check.AutoSize = $true
    $check.Checked = $enabled
    Add-Setting $panel 'Clone' 'Copies' 1 44 $check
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
            $dialog.Filter = if ($panel.Mode -eq 'frames') { 'PNG base name (*.png)|*.png' } else { 'MP4 video (*.mp4)|*.mp4' }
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

function Start-Conversion($panel) {
    if ($job.Process) { return }
    $process = $null
    $outputLock = $null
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
        if (-not [IO.Path]::GetExtension($target)) { $target += $panel.Extension }
        if ([IO.Path]::GetExtension($target) -ne $panel.Extension) { throw "The output file must have the extension $($panel.Extension)." }
        $targetDir = [IO.Path]::GetDirectoryName($target)

        $arguments = @(Get-Arguments $panel $source $target)
        if (-not [IO.Directory]::Exists($targetDir)) {
            if (-not (Confirm-CreateOutputFolder $targetDir)) { return }
            [void][IO.Directory]::CreateDirectory($targetDir)
        }
        $outputLock = Enter-OutputLock $target
        $existing = @()
        if ($panel.Mode -eq 'frames') {
            $pattern = '^' + [regex]::Escape([IO.Path]::GetFileNameWithoutExtension($target)) + '_[0-9]{4,}\.png$'
            $existing = @(Get-ChildItem -LiteralPath $targetDir -File -Force -Filter '*.png' |
                Where-Object Name -Match $pattern | Select-Object -ExpandProperty FullName)
        } elseif ([IO.File]::Exists($target)) {
            $existing = @($target)
        }
        if ($existing -contains $source) { throw 'Choose a different output name to preserve the input file.' }
        $overwrite = '-n'
        if ($existing.Count) {
            $choice = [Windows.Forms.MessageBox]::Show($form, 'Overwrite existing output files with the same names?',
                'Output already exists', 'YesNo', 'Warning', 'Button2')
            if ($choice -ne 'Yes') { return }
            $overwrite = '-y'
        }
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $ffmpeg
        $info.WorkingDirectory = $scriptDir
        $info.Arguments = ((@('-hide_banner', '-nostdin', '-nostats', '-loglevel', 'error', $overwrite) + $arguments) |
            ForEach-Object { Quote-Argument $_ }) -join ' '
        if ($info.Arguments.Length + $info.FileName.Length -gt 32000) {
            throw 'The paths and filter settings exceed the Windows command line limit. Try shorter paths or use fewer GIFs.'
        }
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($info)
        $job.Stderr = $process.StandardError.ReadToEndAsync()
        $job.Process = $process
        $job.OutputLock = $outputLock
        $outputLock = $null
        $status.Text = 'FFmpeg is processing...'
        $container.Enabled = $false
        $timer.Start()
    } catch {
        if ($process -and -not $job.Process) { $process.Dispose() }
        [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not start conversion', 'OK', 'Warning')
    } finally {
        if ($outputLock) {
            $outputLock.ReleaseMutex()
            $outputLock.Dispose()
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
        @{ Mode = 'grid'; Title = 'GIFs to an MP4 grid'; Detail = 'Arrange and preview looping GIFs'; Color = [Drawing.Color]::FromArgb(57, 78, 108) }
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

$form = New-Object Windows.Forms.Form
$form.Text = 'FFmpeg Animation Tools'
$form.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.AutoScaleMode = 'Font'
$form.StartPosition = 'CenterScreen'
$form.ShowIcon = $false
$validationTip = New-Object Windows.Forms.ToolTip
$form.ClientSize = if ($mode -eq 'grid') { New-Object Drawing.Size(910, 800) }
    elseif ($mode -eq 'telegram') { New-Object Drawing.Size(720, 245) }
    else { New-Object Drawing.Size(690, 205) }
$form.BackColor = [Drawing.SystemColors]::Control
$form.MinimumSize = if ($mode -eq 'grid') { New-Object Drawing.Size(500, 400) }
    else { New-Object Drawing.Size(500, 210) }

$container = New-Object Windows.Forms.TableLayoutPanel
$container.Dock = 'Fill'
$container.AutoScroll = $true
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
$form.Controls.Add($container)
$form.Controls.Add($status)

if ($mode -eq 'telegram') {
    $telegram = New-Panel 'PNG sequence to MP4' 'telegram' 'First PNG' 'animation_0001.png' 'animation_for_telegram' '.mp4'
    Add-Color $telegram
    Add-Setting $telegram 'Size' 'Output size (px)' 800 48
    Add-Setting $telegram 'Padding' 'Padding (%)' 10 38
    Add-Setting $telegram 'Fps' 'FPS' 5 38
    Add-Clone $telegram $true
    $activePanel = $telegram
}

if ($mode -eq 'gif') {
    $gif = New-Panel 'GIF to MP4' 'gif' 'GIF file' 'animation.gif' 'animation_for_telegram' '.mp4'
    Add-Color $gif
    Add-Clone $gif $true
    $activePanel = $gif
}

if ($mode -eq 'frames') {
    $frames = New-Panel 'Animation to PNG frames' 'frames' 'Input file' 'animation.gif' 'animation' '.png'
    $hint = New-Object Windows.Forms.Label
    $hint.AutoSize = $true
    $hint.Margin = '3,7,0,0'
    $hint.Text = 'Output filenames end in _0001.png, _0002.png, and so on.'
    $frames.Options.Controls.Add($hint)
    $activePanel = $frames
}

if ($mode -eq 'grid') {
    $grid = New-Panel 'GIFs to an MP4 grid' 'grid' 'GIF folder' 'GIF_input' 'animation_grid' '.mp4'
    Add-Color $grid

    Add-Setting $grid 'Fps' 'FPS' 4 38
    Add-Clone $grid $false

    $layoutOptions = New-Object Windows.Forms.FlowLayoutPanel
    $layoutOptions.Dock = 'Fill'
    $layoutOptions.FlowDirection = 'TopDown'
    $layoutOptions.WrapContents = $false
    $layoutBox = New-Object Windows.Forms.GroupBox
    $layoutBox.Text = 'Grid layout and preview'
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
        $label.Size = New-Object Drawing.Size(66, 29)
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
            $slider.Value = $initial
            $slider.AccessibleName = $title
            $line.Controls.Add($slider)

        }

        $field = New-Object Windows.Forms.TextBox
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

    Add-GridLayoutInput $axisInputs 'Columns' 'Columns' 3 1 5
    Add-GridLayoutInput $axisInputs 'Rows' 'Rows' 2 1 5
    Add-GridLayoutInput $sizeInputs 'Size' 'GIF Size' 200 1 0 'px'
    $tileSizeField = $grid.Settings.Size
    Add-GridLayoutInput $sizeInputs 'Padding' 'Padding' 0 0 50 'px' $tileSizeField
    $grid.Settings.Size.Parent.MinimumSize = New-Object Drawing.Size(0, $grid.Settings.Padding.Parent.PreferredSize.Height)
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
    $layoutOptions.Controls.Add($preview)
    $previewCache = @{ Folder = ''; Names = @(); Items = @(); Cycle = 0; Error = '' }
    $previewClock = New-Object Diagnostics.Stopwatch
    $previewPlayback = @{ Fps = 0; Total = [long]0; PaintedFrame = [long]-1 }

    $animationTimer = New-Object Windows.Forms.Timer
    $animationTimer.Interval = 33
    $previewTimer = New-Object Windows.Forms.Timer
    $previewTimer.Interval = 250

    function Clear-GridImages {
        foreach ($item in $previewCache.Items) {
            if ($item) {
                $item.Image.Dispose()
                $item.Stream.Dispose()
            }
        }
        $previewCache.Items = @()
    }

    function Refresh-GridImages {
        $previewTimer.Stop()
        $folder = $grid.Source.Text.Trim()
        try { if ($folder) { $folder = Get-FullPath $folder } } catch { $folder = '' }
        $names = @()
        $previewCache.Error = ''
        try {
            $columns = Get-Integer $grid.Settings.Columns 'Columns' 1 2147483647
            $rows = Get-Integer $grid.Settings.Rows 'Rows' 1 2147483647
            if ([IO.Directory]::Exists($folder)) {
                $limit = [Math]::Min([int]::MaxValue, [long]$rows * $columns)
                $names = @(Get-SortedGifNames $folder | Select-Object -First $limit)
            }
        } catch { $previewCache.Error = $_.Exception.Message }
        if ($previewCache.Folder -ne $folder -or ($names -join '|') -cne ($previewCache.Names -join '|')) {
            Clear-GridImages
            $previewCache.Folder = $folder
            $previewCache.Names = $names
            $previewCache.Items = @(foreach ($name in $names) {
                try { Get-GridGifInfo (Join-Path $folder $name) $true }
                catch { $null }
            })
        }
        $previewCache.Cycle = 0
        if ($names.Count) {
            $counts = @($previewCache.Items | Where-Object { $_ } | ForEach-Object Frames)
            if ($counts.Count -ne $names.Count) {
                $previewCache.Error = 'At least one selected GIF could not be decoded.'
            } else {
                try { $previewCache.Cycle = Get-GridCycle $counts }
                catch { $previewCache.Error = $_.Exception.Message }
            }
        }
        $previewClock.Restart()
        if ($previewCache.Cycle) { $animationTimer.Start() } else { $animationTimer.Stop() }
        $preview.Invalidate()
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

    function Draw-GridPreviewMeasure($graphics, $font, [string]$text, [single]$left, [single]$right, [single]$y) {
        $pen = [Drawing.SystemPens]::ControlDarkDark
        $graphics.DrawLine($pen, $left, $y, $right, $y)
        $graphics.DrawLine($pen, $left, ($y - 4), $left, ($y + 4))
        $graphics.DrawLine($pen, $right, ($y - 4), $right, ($y + 4))
        $graphics.DrawString($text, $font, [Drawing.SystemBrushes]::WindowText, 10, [single]($y - $font.Height / 2))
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
        $width = [long]$columns * $cell
        $height = [long]$rows * $cell
        $gap = 2 * $pad
        $dimensions = "Video: $width x $height px"
        $tileInfo = "Tile: $cell x $cell px  |  GIF area: $size x $size px"
        $padInfo = "Padding: $pad px per side  |  Gap between GIF areas: $gap px"
        $frameInfo = if ($previewCache.Error) { $previewCache.Error } else { 'Select a GIF folder to play the preview.' }
        $frameIndex = [long]0
        if ($previewCache.Cycle) {
            try {
                $fps = Get-Integer $settings.Fps 'FPS' 1 2147483647
                $copies = if ($grid.Check.Checked) { Get-Integer $settings.Clone 'Frame copies' 0 2147483647 } else { 0 }
                $total = $previewCache.Cycle + $copies
                $previewPlayback.Fps = $fps
                $previewPlayback.Total = $total
                $frameIndex = Get-GridPreviewFrame
                $previewPlayback.PaintedFrame = $frameIndex
                $frameInfo = "Frame $($frameIndex + 1) / $total  |  $fps FPS  |  $($previewCache.Names.Count) GIFs"
                if ($copies) { $frameInfo += "  |  $copies cloned" }
            } catch { $frameInfo = $_.Exception.Message }
        }
        $canvas.AccessibleDescription = "$dimensions. $tileInfo. $padInfo. $frameInfo"
        $graphics.DrawString($frameInfo, $font, $ink, 10, 65)
        $graphics.DrawString($dimensions, $font, $ink, 10, 8)
        $graphics.DrawString($tileInfo, $font, $ink, 10, 27)
        if ($pad -gt 0) { $graphics.DrawString($padInfo, $font, $ink, 10, 46) }
        if ($width -gt 32767 -or $height -gt 32767) {
            $graphics.DrawString('Each output dimension must be 32,767 px or less.', $font, [Drawing.Brushes]::Firebrick, 10, 68)
            return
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
        $availableWidth = $canvas.ClientSize.Width - 152 - $swatchGap
        $availableHeight = $canvas.ClientSize.Height - 218
        if ($availableWidth -lt 1 -or $availableHeight -lt 1) { return }
        $scale = [Math]::Min($availableWidth / ($width + 100), $availableHeight / $height)
        $step = $cell * $scale
        $inset = $pad * $scale
        $inner = $size * $scale
        $x = 140 + ($availableWidth - ($width + 100) * $scale) / 2
        $y = 204 + ($availableHeight - $height * $scale) / 2
        $right = $x + $width * $scale
        $bottom = $y + $height * $scale
        $line = [Drawing.SystemPens]::ControlDarkDark
        Draw-GridPreviewMeasure $graphics $font "Video: $width px" $x $right ($y - 108)
        Draw-GridPreviewMeasure $graphics $font "Tile: $cell px" $x ($x + $step) ($y - 87)
        Draw-GridPreviewMeasure $graphics $font "GIF area: $size px" ($x + $inset) ($x + $inset + $inner) ($y - 66)
        if ($pad -gt 0) {
            Draw-GridPreviewMeasure $graphics $font "Padding: $pad px" $x ($x + $inset) ($y - 45)
            if ($columns -gt 1) {
                $boundary = $x + $step
                Draw-GridPreviewMeasure $graphics $font "Gap: $gap px" ($boundary - $inset) ($boundary + $inset) ($y - 24)
            }
        }
        $graphics.DrawLine($line, [single]($x - 9), [single]$y, [single]($x - 9), [single]$bottom)
        $graphics.DrawLine($line, [single]($x - 13), [single]$y, [single]($x - 5), [single]$y)
        $graphics.DrawLine($line, [single]($x - 13), [single]$bottom, [single]($x - 5), [single]$bottom)
        $graphics.DrawString("$height px", $font, $ink, [single]($x - 83), [single]$y)
        $swatchX = $right + $swatchGap
        $swatchWidth = [Math]::Max(1, 100 * $scale)
        $brush = New-Object Drawing.SolidBrush($color)
        try {
            $graphics.FillRectangle($brush, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
            $graphics.FillRectangle($brush, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y))
        } finally { $brush.Dispose() }
        $graphics.DrawRectangle($line, [single]$swatchX, [single]$y, [single]$swatchWidth, [single]($bottom - $y))
        $graphics.DrawString($colorLabel, $font, $ink, [single][Math]::Min($swatchX, $canvas.ClientSize.Width - 75), [single]($y - 30))
        # Below three display pixels per tile, individual slots cannot be drawn legibly.
        if ($step -lt 3) {
            $graphics.DrawRectangle($line, [single]$x, [single]$y, [single]($right - $x), [single]($bottom - $y))
            $graphics.DrawString("$columns columns x $rows rows", $font, $ink, 10, [single]($y + 20))
            return
        }
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
        $videoFrame = [Math]::Min($frameIndex, [Math]::Max(0, $previewCache.Cycle - 1))
        for ($row = 0; $row -lt $rows; $row++) {
            for ($column = 0; $column -lt $columns; $column++) {
                $left = $x + $column * $step
                $top = $y + $row * $step
                $index = $row * $columns + $column
                $item = if ($index -lt $previewCache.Items.Count) { $previewCache.Items[$index] }
                if ($item -and $inner -ge 5) {
                    $frame = [int]($videoFrame % $item.Frames)
                    if ($item.Frame -ne $frame) {
                        [void]$item.Image.SelectActiveFrame([Drawing.Imaging.FrameDimension]::Time, $frame)
                        $item.Frame = $frame
                    }
                    $longest = [Math]::Max($item.Width, $item.Height)
                    $w = [Math]::Max(1, [Math]::Round($size * $item.Width / $longest)) * $scale
                    $h = [Math]::Max(1, [Math]::Round($size * $item.Height / $longest)) * $scale
                    $rect = [Drawing.Rectangle]::new(
                        [int]($left + $inset + ($inner - $w)/2),
                        [int]($top + $inset + $inner - $h),
                        [int]$w, [int]$h)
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
    $grid.Settings.Color.Add_TextChanged({ $preview.Invalidate() })
    $previewTimer.Add_Tick({ Refresh-GridImages })
    $animationTimer.Add_Tick({
        if ($preview.Visible -and $previewPlayback.Total -gt 1 -and
            (Get-GridPreviewFrame) -ne $previewPlayback.PaintedFrame) {
            $preview.Invalidate()
        }
    })
    $grid.Settings.Fps.Add_TextChanged({ $previewClock.Restart(); $preview.Invalidate() })
    $grid.Settings.Clone.Add_TextChanged({ $previewClock.Restart(); $preview.Invalidate() })
    $grid.Check.Add_CheckedChanged({ $previewClock.Restart(); $preview.Invalidate() })
    foreach ($field in $grid.Settings.Columns,$grid.Settings.Rows,$grid.Settings.Size,$grid.Settings.Padding,$grid.Source) {
        $field.Add_TextChanged({
            $preview.Invalidate()
            $previewTimer.Stop()
            $previewTimer.Start()
        })
    }
    $previewTimer.Start()
    $activePanel = $grid
}

$form.Text = $activePanel.Group.Text + ' - Animation Tools'
$panels = @($activePanel)
[void]$container.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $activePanel.Height)))
$container.Controls.Add($activePanel.Group, 0, 0)
$layoutState = @{ Updating = $false }
function Set-OptionGrid($options) {
    $count = $options.Controls.Count
    if (-not $count) { return }
    $width = [Math]::Max(1, $options.ClientSize.Width)
    $captions = @($options.Controls | ForEach-Object { $_.Controls[0] })
    $captionWidth = ($captions | ForEach-Object { $_.GetPreferredSize([Drawing.Size]::Empty).Width } |
        Measure-Object -Maximum).Maximum + 2
    foreach ($caption in $captions) { $caption.Width = $captionWidth }
    $preferred = @($options.Controls | ForEach-Object { $_.GetPreferredSize([Drawing.Size]::Empty) })
    $minWidth = [Math]::Max(144, ($preferred | Measure-Object Width -Maximum).Maximum + 8)
    $targetColumns = [Math]::Ceiling([Math]::Sqrt($count))
    $columns = [Math]::Max(1, [Math]::Min($targetColumns, [Math]::Floor($width / $minWidth)))
    $cellWidth = [int][Math]::Floor($width / $columns)
    $cellHeight = ($preferred | Measure-Object Height -Maximum).Maximum + 6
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
        # A vertical scrollbar can change the available width after the first pass.
        for ($pass = 0; $pass -lt 2; $pass++) {
            $container.SuspendLayout()
            try {
                foreach ($pane in $panels) {
                    $table = $pane.Group.Controls[0]
                    if ($pane.Mode -ne 'frames') { Set-OptionGrid $pane.Options }
                    $available = New-Object Drawing.Size(([Math]::Max(1, $pane.Options.ClientSize.Width)), 0)
                    $optionsHeight = [Math]::Max(34, $pane.Options.GetPreferredSize($available).Height + $pane.Options.Margin.Vertical)
                    $table.RowStyles[3].Height = $optionsHeight
                    $height = $pane.Height + $optionsHeight - 34
                    if ($pane.Mode -eq 'grid') {
                        $gridWidth = [Math]::Max(20, $gridTable.ClientSize.Width - $gridTable.Padding.Horizontal - 20)
                        $layoutInputs.Width = $gridWidth
                        $sizeInputs.Margin = if ($axisInputs.PreferredSize.Width + $sizeInputs.PreferredSize.Width + 12 -le $gridWidth) {
                            '12,0,0,0'
                        } else { '0,0,0,0' }
                        $layoutInputs.Height = $layoutInputs.GetPreferredSize((New-Object Drawing.Size($gridWidth,0))).Height
                        $preview.Width = $gridWidth - $preview.Margin.Horizontal
                        $gridHint.MaximumSize = New-Object Drawing.Size(($gridWidth - $gridHint.Margin.Horizontal), 0)
                        $available = New-Object Drawing.Size($gridWidth, 0)
                        $gridHeight = [Math]::Max(40, $layoutOptions.GetPreferredSize($available).Height + 28)
                        $table.RowStyles[4].Height = $gridHeight
                        $height += $gridHeight - 40
                    }
                    $container.RowStyles[$container.GetRow($pane.Group)].Height = $height
                }
            } finally { $container.ResumeLayout($true) }
        }
    } finally { $layoutState.Updating = $false }
}
$form.Add_Shown({ Update-OptionLayout })
$form.Add_SizeChanged({ Update-OptionLayout })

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

$job = @{ Process = $null; Stderr = $null; OutputLock = $null }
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
    $job.OutputLock.ReleaseMutex()
    $job.OutputLock.Dispose()
    $job.OutputLock = $null
    $container.Enabled = $true
    if ($code -eq 0) {
        $status.Text = 'Conversion complete.'
    } else {
        $status.Text = "FFmpeg error (code $code)."
        $message = Format-FFmpegError $details $code
        [void][Windows.Forms.MessageBox]::Show($form, $message, 'Conversion failed', 'OK', 'Error')
    }
})
$form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($job.Process) {
        $eventArgs.Cancel = $true
        $status.Text = 'FFmpeg is still running. You can close the window when the conversion finishes.'
    }
})
try { [void]$form.ShowDialog() }
finally {
    $timer.Dispose()
    if ($mode -eq 'grid') {
        $previewTimer.Dispose()
        $animationTimer.Dispose()
        Clear-GridImages
    }
    $validationTip.Dispose()
    $form.Dispose()
}
