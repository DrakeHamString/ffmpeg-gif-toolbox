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
    $value = $field.Text.Trim()
    if ($value -notmatch '^[0-9a-fA-F]{6}$') { throw 'Enter a six-digit hex color, such as 151e27.' }
    return "0x$value"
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
            @('-i', $source, '-vf', $tail, '-fps_mode', 'passthrough',
                '-c:v', 'libx264rgb', '-crf', '0', '-preset', 'slow', '-movflags', '+faststart', $target)
        }
        'frames' {
            @('-i', $source, '-fps_mode', 'passthrough', '-c:v', 'png',
                '-compression_level', '9', '-pix_fmt', 'rgba', '-start_number', '1',
                ($target.Substring(0, $target.Length - 4).Replace('%','%%') + '_%04d.png'))
        }
        'telegram' {
            $color = Get-Color $settings.Color
            $size = Get-Integer $settings.Size 'Output size' 2 32766
            if ($size % 2) { throw 'Output size must be even for MP4.' }
            $fps = Get-Integer $settings.Fps 'Frames per second' 1 2147483647
            $name = [IO.Path]::GetFileNameWithoutExtension($source)
            if ($name -notmatch '^(.*?)([0-9]+)$') {
                throw 'Select the first numbered PNG in the sequence, such as animation_0001.png.'
            }
            $prefix = $Matches[1]
            $digits = $Matches[2]
            $start = 0
            if (-not [int]::TryParse($digits, [ref]$start)) { throw 'The first PNG number is too large.' }
            $format = if ($digits.Length -gt 1 -and $digits.StartsWith('0')) { '%0' + $digits.Length + 'd' } else { '%d' }
            $directory = [IO.Path]::GetDirectoryName($source)
            $pattern = (Join-Path $directory $prefix).Replace('%','%%')
            # Join-Path may omit the final separator when the prefix is empty.
            if (-not $prefix) { $pattern = $directory.TrimEnd('\').Replace('%','%%') + '\' }
            $pattern += $format + [IO.Path]::GetExtension($source)
            $filter = "color=c=${color}:s=${size}x${size}:r=$fps[bg];[0:v]format=rgba,pad=60:60:5:5:color=$color,scale=${size}:${size}:flags=neighbor[fg];[bg][fg]overlay=shortest=1:format=auto,$tail,format=yuv420p[v]"
            @('-framerate', "$fps", '-start_number', "$start", '-start_number_range', '1', '-i', $pattern,
                '-filter_complex', $filter, '-map', '[v]', '-c:v', 'libx264', '-crf', '12',
                '-preset', 'slow', '-movflags', '+faststart', $target)
        }
        'grid' {
            $color = Get-Color $settings.Color
            $size = Get-Integer $settings.Size 'Tile size' 1 10000
            $pad = Get-Integer $settings.Padding 'Padding' 0 10000
            $fps = Get-Integer $settings.Fps 'Frames per second' 1 2147483647
            $files = @(Get-ChildItem -LiteralPath $source -File -Filter '*.gif' |
                Where-Object Extension -eq '.gif' | Sort-Object Name)
            if ($files.Count -ne 6) { throw "The folder must contain exactly 6 GIFs. Found $($files.Count)." }
            $tile = $size + 2 * $pad
            $tileFilter = "scale=${size}:${size}:flags=neighbor,pad=${tile}:${tile}:${pad}:${pad}:color=$color,setsar=1"
            $chains = for ($i = 0; $i -lt 6; $i++) {
                @('-r', "$fps", '-i', $files[$i].FullName) | Write-Output
            }
            $filters = for ($i = 0; $i -lt 6; $i++) { "[${i}:v]$tileFilter[v$i]" }
            $layout = "0_0|${tile}_0|$($tile * 2)_0|0_$tile|${tile}_$tile|$($tile * 2)_$tile"
            $filter = ($filters -join ';') + ";[v0][v1][v2][v3][v4][v5]xstack=inputs=6:layout=${layout}:shortest=1,$tail,format=rgb24[v]"
            $chains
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
    $group.Margin = '4,4,4,4'
    $table = New-Object Windows.Forms.TableLayoutPanel
    $table.Dock = 'Fill'
    $table.Padding = '8,4,8,4'
    $table.ColumnCount = 3
    $table.RowCount = 3
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 102)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 110)))
    foreach ($height in 31,31,34) {
        [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $height)))
    }
    $group.Controls.Add($table)
    $source = New-Object Windows.Forms.TextBox
    $target = New-Object Windows.Forms.TextBox
    $source.Text = Join-Path $scriptDir $defaultSource
    $target.Text = Join-Path $scriptDir ($defaultTarget + $extension)
    $panel = @{ Mode = $mode; Source = $source; Target = $target; Extension = $extension
        TargetEdited = $false; SettingTarget = $false; Settings = @{}; Group = $group }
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
        $table.Controls.Add($label, 0, $row)
        $table.Controls.Add($field, 1, $row)
        $table.Controls.Add($button, 2, $row)
        $button.Add_Click({
            & $selectPath $panel ($row -eq 1)
        }.GetNewClosure())
    }
    $options = New-Object Windows.Forms.FlowLayoutPanel
    $options.Dock = 'Fill'
    $options.WrapContents = $false
    $table.Controls.Add($options, 0, 2)
    $table.SetColumnSpan($options, 2)
    $panel.Options = $options
    $run = New-Object Windows.Forms.Button
    $run.Text = 'Run'
    $run.Dock = 'Fill'
    $table.Controls.Add($run, 2, 2)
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

function Add-Setting($panel, $key, $label, $default, $width) {
    $caption = New-Object Windows.Forms.Label
    $caption.Text = $label
    $caption.AutoSize = $true
    $caption.Margin = '3,7,0,0'
    $panel.Options.Controls.Add($caption)
    $field = New-Object Windows.Forms.TextBox
    $field.Text = "$default"
    $field.Width = $width
    $panel.Options.Controls.Add($field)
    $panel.Settings[$key] = $field
}

function Add-Clone($panel, [bool]$enabled) {
    $check = New-Object Windows.Forms.CheckBox
    $check.Text = 'Clone last frame'
    $check.AutoSize = $true
    $check.Checked = $enabled
    $check.Margin = '3,5,0,0'
    $panel.Options.Controls.Add($check)
    Add-Setting $panel 'Clone' 'Copies' 1 44
    $panel.Check = $check
    $panel.Settings.Clone.Enabled = $enabled
    $check.Add_CheckedChanged({ $panel.Settings.Clone.Enabled = $check.Checked }.GetNewClosure())
}

function Select-Path($panel, [bool]$save) {
    $field = if ($save) { $panel.Target } else { $panel.Source }
    if ($panel.Mode -eq 'grid' -and -not $save) {
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Select a folder containing exactly six GIFs'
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
    if (-not $path) { throw 'Enter the input and output paths.' }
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
            if (-not [IO.Directory]::Exists($source)) { throw 'Select an existing GIF folder.' }
        } else {
            if (-not [IO.File]::Exists($source)) { throw 'Select an existing input file.' }
            $extension = [IO.Path]::GetExtension($source)
            if ($panel.Mode -eq 'gif' -and $extension -ne '.gif') { throw 'Select a GIF file.' }
            if ($panel.Mode -eq 'telegram' -and $extension -ne '.png') { throw 'Select a numbered PNG.' }
        }
        if (-not [IO.Path]::GetExtension($target)) { $target += $panel.Extension }
        if ([IO.Path]::GetExtension($target) -ne $panel.Extension) { throw "The output filename must end in $($panel.Extension)." }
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
        if ($existing -contains $source) { throw 'Choose another output filename to preserve the input.' }
        $overwrite = '-n'
        if ($existing.Count) {
            $choice = [Windows.Forms.MessageBox]::Show($form, 'Overwrite existing output files with the same name?',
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
        $status.Text = 'FFmpeg is processing the input...'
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
$form.ClientSize = New-Object Drawing.Size(800, 560)
$form.MinimumSize = $form.Size

$container = New-Object Windows.Forms.TableLayoutPanel
$container.Dock = 'Fill'
$container.AutoScroll = $true
$container.ColumnCount = 1
$container.RowCount = 4
$container.Padding = '8,6,8,2'
[void]$container.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
foreach ($index in 0..3) {
    [void]$container.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 25)))
}
$status = New-Object Windows.Forms.Label
$status.Dock = 'Bottom'
$status.Height = 29
$status.Padding = '12,2,12,0'
$status.AutoEllipsis = $true
$status.Text = 'Drop a file on the input field, or drop it on Run to convert immediately.'
$form.Controls.Add($container)
$form.Controls.Add($status)

$telegram = New-Panel 'PNG sequence to Telegram MP4' 'telegram' 'First PNG' 'animation_0001.png' 'animation_for_telegram' '.mp4'
Add-Setting $telegram 'Color' 'Color' '151e27' 62
Add-Setting $telegram 'Size' 'Side length' 800 48
Add-Setting $telegram 'Fps' 'FPS' 5 38
Add-Clone $telegram $true

$gif = New-Panel 'GIF to MP4' 'gif' 'GIF file' 'animation.gif' 'animation_for_telegram' '.mp4'
Add-Clone $gif $true

$frames = New-Panel 'Animation to PNG frames' 'frames' 'Animation' 'animation.gif' 'animation' '.png'
$hint = New-Object Windows.Forms.Label
$hint.AutoSize = $true
$hint.Margin = '3,7,0,0'
$hint.Text = 'Output filenames end in _0001.png, _0002.png, and so on.'
$frames.Options.Controls.Add($hint)

$grid = New-Panel 'Six GIFs to a 3 x 2 MP4 grid' 'grid' 'GIF folder' 'GIF_input' 'animation_grid' '.mp4'
Add-Setting $grid 'Color' 'Color' '151e27' 62
Add-Setting $grid 'Size' 'Tile size' 200 44
Add-Setting $grid 'Padding' 'Padding' 0 36
Add-Setting $grid 'Fps' 'FPS' 4 38
Add-Clone $grid $false

$panels = @($telegram, $gif, $frames, $grid)
for ($index = 0; $index -lt $panels.Count; $index++) {
    $container.Controls.Add($panels[$index].Group, 0, $index)
}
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
        $status.Text = 'FFmpeg is still running. You can close this window when conversion finishes.'
    }
})
try { [void]$form.ShowDialog() }
finally { $timer.Dispose(); $form.Dispose() }
