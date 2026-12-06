param(
    [Parameter(Mandatory, Position=0)]
    [ValidateNotNullOrEmpty()]
    [string[]]$Changes
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$entries = @($Changes | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if (!$entries.Count) { throw 'Enter at least one change.' }
$previous = Get-ChildItem -LiteralPath $root -Directory |
    Where-Object { $_.Name -match '^0\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (!$previous) { throw 'No previous version folder was found.' }
$version = '0.' + (([version]$previous.Name).Minor + 1)
$history = [IO.File]::ReadAllText((Join-Path $previous.FullName 'CHANGELOG.md'))
$stamp = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'W. Europe Standard Time').ToString('yyyy-MM-dd HH:mm:ss zzz')
$nl = [Environment]::NewLine
$entry = $nl + "## $version · $stamp" + $nl + $nl + (($entries | ForEach-Object { '- ' + $_ }) -join $nl) + $nl
if (!$history.EndsWith("`n")) { $entry = $nl + $entry }
$stage = Join-Path $root ('.release-' + [guid]::NewGuid().ToString('N'))
$destination = Join-Path $root $version
[void][IO.Directory]::CreateDirectory($stage)
try {
    foreach ($name in 'animation_tools.bat','env.yaml') {
        [IO.File]::Copy((Join-Path $root $name),(Join-Path $stage $name))
    }
    [void](New-Item -ItemType HardLink -Path (Join-Path $stage 'ffmpeg.exe') -Target (Join-Path $root 'ffmpeg.exe'))
    [IO.File]::WriteAllText((Join-Path $stage 'CHANGELOG.md'),$history + $entry)
    [IO.Directory]::Move($stage,$destination)
} finally {
    if ([IO.Directory]::Exists($stage)) {
        foreach ($name in 'animation_tools.bat','env.yaml','ffmpeg.exe','CHANGELOG.md') {
            [IO.File]::Delete((Join-Path $stage $name))
        }
        [IO.Directory]::Delete($stage)
    }
}
Write-Output $destination
