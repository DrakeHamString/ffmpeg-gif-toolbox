@echo off
setlocal DisableDelayedExpansion
set "ANIM_GUI_SCRIPT=%~f0"
set "ANIM_GUI_DROP=%~1"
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

function Get-Arguments($panel, [string]$source, [string]$target) {
    $settings = $panel.Settings
    $clone = 0
    if ($panel.Check -and $panel.Check.Checked) {
        $clone = Get-Integer $settings.Clone 'Frame copies' 1 2147483647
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
            $border = Get-Integer $settings.Border 'Border percentage' 0 100
            # Keep rectangular inputs centered without stretching them to a square.
            $side = "max(iw,ih)+2*floor(min(iw,ih)*$border/100+0.5)"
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
            $size = Get-Integer $settings.Size 'Tile size (px)' 1 10000
            $pad = Get-Integer $settings.Padding 'Border (px)' 0 10000
            $fps = Get-Integer $settings.Fps 'Frames per second' 1 2147483647
            $columns = [int]$settings.Columns.SelectedItem
            $rows = [int]$settings.Rows.SelectedItem
            $names = @(Get-SortedGifNames $source | Select-Object -First ($columns * $rows))
            if (-not $names.Count) { throw 'The folder must contain at least one GIF.' }
            $tile = $size + 2 * $pad
            $width = $columns * $tile
            $height = $rows * $tile
            $tileFilter = "format=rgba,scale=${size}:${size}:flags=neighbor,pad=${tile}:${tile}:${pad}:${pad}:color=$color,setsar=1"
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
            $filter = ($filters -join ';') + ";${stack}${inputLabel}pad=${width}:${height}:0:0:color=$color,$background,$tail,format=rgb24[v]"
            foreach ($name in $names) {
                @('-r', "$fps", '-i', (Join-Path $source $name))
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

function Add-Setting($panel, $key, $label, $default, $width, $caption) {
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

function Start-Conversion($panel) {
    if ($job.Process) { return }
    $process = $null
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
        if (-not [IO.Directory]::Exists($targetDir)) { throw 'Select an existing output folder.' }

        $arguments = @(Get-Arguments $panel $source $target)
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
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($info)
        $job.Stderr = $process.StandardError.ReadToEndAsync()
        $job.Process = $process
        $status.Text = 'FFmpeg is processing...'
        $container.Enabled = $false
        $timer.Start()
    } catch {
        if ($process -and -not $job.Process) { $process.Dispose() }
        [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Could not start conversion', 'OK', 'Warning')
    }
}

$form = New-Object Windows.Forms.Form
$form.Text = 'FFmpeg Animation Tools'
$form.Font = New-Object Drawing.Font('Segoe UI', 9)
$form.AutoScaleMode = 'Font'
$form.StartPosition = 'CenterScreen'
$form.ShowIcon = $false
$form.ClientSize = New-Object Drawing.Size(910, 850)
$form.BackColor = [Drawing.SystemColors]::Control
$form.MinimumSize = New-Object Drawing.Size(500, 400)

$container = New-Object Windows.Forms.TableLayoutPanel
$container.Dock = 'Fill'
$container.AutoScroll = $true
$container.ColumnCount = 1
$container.RowCount = 7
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

$telegram = New-Panel 'PNG sequence to MP4' 'telegram' 'First PNG' 'animation_0001.png' 'animation_for_telegram' '.mp4'
Add-Color $telegram
Add-Setting $telegram 'Size' 'Output size (px)' 800 48
Add-Setting $telegram 'Border' 'Border (%)' 10 38
Add-Setting $telegram 'Fps' 'FPS' 5 38
Add-Clone $telegram $true

$gif = New-Panel 'GIF to MP4' 'gif' 'GIF file' 'animation.gif' 'animation_for_telegram' '.mp4'
Add-Color $gif
Add-Clone $gif $true

$frames = New-Panel 'Animation to PNG frames' 'frames' 'Input file' 'animation.gif' 'animation' '.png'
$hint = New-Object Windows.Forms.Label
$hint.AutoSize = $true
$hint.Margin = '3,7,0,0'
$hint.Text = 'Output filenames end in _0001.png, _0002.png, and so on.'
$frames.Options.Controls.Add($hint)

$grid = New-Panel 'GIFs to an MP4 grid' 'grid' 'GIF folder' 'GIF_input' 'animation_grid' '.mp4'
Add-Color $grid
Add-Setting $grid 'Size' 'Tile size (px)' 200 44
Add-Setting $grid 'Padding' 'Border (px)' 0 36
Add-Setting $grid 'Fps' 'FPS' 4 38
Add-Clone $grid $false

$layoutOptions = New-Object Windows.Forms.FlowLayoutPanel
$layoutOptions.Dock = 'Fill'
$layoutOptions.WrapContents = $true
$gridTable = $grid.Group.Controls[0]
$gridTable.Controls.Add($layoutOptions, 0, 4)
$gridTable.SetColumnSpan($layoutOptions, 3)
$layoutGroup = New-OptionGroup $layoutOptions
$layoutGroup.AccessibleName = 'Grid layout'

foreach ($axis in 'Columns','Rows') {
    $caption = New-Object Windows.Forms.Label
    $caption.Text = $axis
    $caption.AutoSize = $true
    $caption.Margin = '3,6,3,0'
    $layoutGroup.Controls.Add($caption)
    $choice = New-Object Windows.Forms.ComboBox
    $choice.DropDownStyle = 'DropDownList'
    $choice.Width = 44
    $choice.Items.AddRange([object[]](1..8))
    $choice.SelectedIndex = if ($axis -eq 'Columns') { 2 } else { 1 }
    $choice.Margin = '0,3,8,0'
    $layoutGroup.Controls.Add($choice)
    $grid.Settings[$axis] = $choice
}
$preview = New-Object Windows.Forms.Panel
$preview.Size = New-Object Drawing.Size(52, 33)
$preview.Margin = '0,0,0,0'
$preview.AccessibleName = 'Grid layout preview'
$columnChoice = $grid.Settings.Columns
$rowChoice = $grid.Settings.Rows
$preview.Add_Paint({
    param($sender, $eventArgs)
    $columns = [int]$columnChoice.SelectedItem
    $rows = [int]$rowChoice.SelectedItem
    $cell = [Math]::Floor([Math]::Min(($sender.ClientSize.Width - 6) / $columns, ($sender.ClientSize.Height - 4) / $rows))
    $left = [int][Math]::Floor(($sender.ClientSize.Width - $cell * $columns) / 2)
    $top = [int][Math]::Floor(($sender.ClientSize.Height - $cell * $rows) / 2)
    for ($row = 0; $row -lt $rows; $row++) {
        for ($column = 0; $column -lt $columns; $column++) {
            $eventArgs.Graphics.FillRectangle([Drawing.SystemBrushes]::ControlDarkDark,
                [int]($left + $column * $cell), [int]($top + $row * $cell), [int]($cell - 1), [int]($cell - 1))
        }
    }
}.GetNewClosure())
$updatePreview = {
    $preview.AccessibleDescription = "$($columnChoice.SelectedItem) columns by $($rowChoice.SelectedItem) rows"
    $preview.Invalidate()
}.GetNewClosure()
$columnChoice.Add_SelectedIndexChanged($updatePreview)
$rowChoice.Add_SelectedIndexChanged($updatePreview)
& $updatePreview
$layoutGroup.Controls.Add($preview)
$gridHint = New-Object Windows.Forms.Label
$gridHint.AutoSize = $true
$gridHint.Margin = '8,7,0,0'
$gridHint.Text = 'Sorted by filename (A to Z). Empty slots stay blank. Extra GIFs are skipped.'
$layoutOptions.Controls.Add($gridHint)

$panels = @($frames, $telegram, $gif, $grid)
for ($index = 0; $index -lt $panels.Count; $index++) {
    $row = 2 * $index
    if ($index -gt 0) {
        [void]$container.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', ($form.Font.Height + 8))))
    }
    $panel = $panels[$index]
    [void]$container.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $panel.Height)))
    $container.Controls.Add($panel.Group, 0, $row)
}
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
                        $gridWidth = [Math]::Max(1, $layoutOptions.ClientSize.Width)
                        $gridHint.MaximumSize = New-Object Drawing.Size(($gridWidth - $gridHint.Margin.Horizontal), 0)
                        $available = New-Object Drawing.Size($gridWidth, 0)
                        $gridHeight = [Math]::Max(40, $layoutOptions.GetPreferredSize($available).Height + $layoutOptions.Margin.Vertical)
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
    if ([IO.Directory]::Exists($dropped)) {
        $grid.Source.Text = $dropped
        [void]$grid.Source.Select()
    } else {
        $frames.Source.Text = $dropped
        switch ([IO.Path]::GetExtension($dropped)) {
            '.gif' { $gif.Source.Text = $dropped; [void]$gif.Source.Select() }
            '.png' { $telegram.Source.Text = $dropped; [void]$telegram.Source.Select() }
            default { [void]$frames.Source.Select() }
        }
    }
}

$job = @{ Process = $null; Stderr = $null }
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
    $container.Enabled = $true
    if ($code -eq 0) {
        $status.Text = 'Conversion complete.'
    } else {
        $status.Text = "FFmpeg error (code $code)."
        if ($details.Length -gt 2200) { $details = $details.Substring($details.Length - 2200) }
        [void][Windows.Forms.MessageBox]::Show($form, ($status.Text + [Environment]::NewLine + $details), 'Conversion failed', 'OK', 'Error')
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
finally { $timer.Dispose(); $form.Dispose() }
