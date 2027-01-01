# iCloud Photos Zip Workflow - unpacks photo/video zips (e.g. from icloud.com/photos) as they download.
#
#   Right-click this file > Run with PowerShell   to install or remove it.
#   Afterwards it runs quietly at sign-in and watches your Downloads folder
#   and its subfolders.
#   It also adds "Unpack photos here..." to the right-click menu of .zip files.
#
# Only zips made up entirely of photos/videos are touched. Nothing goes online.
# The zip goes to the Recycle Bin, and only after every file is checked.

param(
    [string]$Zip,      # unpack one zip (used by the right-click menu)
    [switch]$Watch     # run the background watcher
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$AppName   = 'UnpackPhotos'
$MediaExt  = '.jpg','.jpeg','.heic','.heif','.png','.gif','.webp','.avif','.tif','.tiff','.bmp',
             '.dng','.mov','.mp4','.m4v','.hevc','.avi','.3gp','.aae'

# ---------- core ----------

function Get-MediaEntries($archive) {
    # Returns the files in the zip, or nothing if it holds anything but photos/videos.
    $files = @($archive.Entries | Where-Object {
        $_.Name -and $_.FullName -notmatch '(^|[\\/])__MACOSX[\\/]' -and $_.Name -ne '.DS_Store' })
    foreach ($f in $files) {
        if ($MediaExt -notcontains [IO.Path]::GetExtension($f.Name).ToLower()) { return }
    }
    $files
}

function Get-MediaCount([string]$zipPath) {
    try {
        $a = [IO.Compression.ZipFile]::OpenRead($zipPath)
        try { @(Get-MediaEntries $a).Count } finally { $a.Dispose() }
    } catch { 0 }
}

function Get-NextNumber([string]$folder, [string]$name) {
    # Carry on from the highest number already used, so nothing is overwritten.
    $max = 0
    $pattern = '^' + [regex]::Escape($name) + '(\d{1,9})$'
    foreach ($p in [IO.Directory]::GetFiles($folder)) {
        $m = [regex]::Match([IO.Path]::GetFileNameWithoutExtension($p), $pattern, 'IgnoreCase')
        if ($m.Success) { $max = [Math]::Max($max, [int]$m.Groups[1].Value) }
    }
    $max + 1
}

function Send-ToRecycleBin([string]$path) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
}

function Get-SafeBaseName([string]$entryName) {
    # File name only: no folders, drive letters or characters Windows treats specially.
    $leaf = ($entryName -split '[\\/:]')[-1]
    $base = ([IO.Path]::GetFileNameWithoutExtension($leaf) -replace '[<>"|?*\x00-\x1f]', '_').Trim(' .')
    if (-not $base -or $base -match '^(con|prn|aux|nul|com\d|lpt\d)(\.|$)') { $base = "photo_$base" }
    $base
}

function Assert-FreeSpace([string]$folder, [long]$needed) {
    try { $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($folder))).AvailableFreeSpace } catch { return }
    if ($needed + 200MB -gt $free) { throw 'There is not enough free disk space to unpack this zip.' }
}

function Copy-EntryToFile($entry, [string]$dest, $written) {
    # Never overwrites, and stops if the zip holds more data than it claims to (a "zip bomb").
    $out = New-Object IO.FileStream($dest, [IO.FileMode]::CreateNew)
    $written.Add($dest)
    try {
        $in = $entry.Open()
        try {
            $buffer = New-Object byte[] 1MB
            [long]$total = 0
            while (($read = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $total += $read
                if ($total -gt $entry.Length) { throw "$($entry.Name) is larger than the zip says it is." }
                $out.Write($buffer, 0, $read)
            }
            if ($total -ne $entry.Length) { throw "$($entry.Name) did not unpack fully." }
        } finally { $in.Dispose() }
    } finally { $out.Dispose() }
    [IO.File]::SetLastWriteTime($dest, $entry.LastWriteTime.DateTime)
}

function Get-WebMark([string]$path) {
    try { Get-Content -LiteralPath $path -Stream Zone.Identifier -ErrorAction Stop } catch { }
}

function Set-WebMark([string]$path, $mark) {
    # Keep Windows' "came from the internet" tag on the unpacked files.
    if ($mark) { try { Set-Content -LiteralPath $path -Stream Zone.Identifier -Value $mark -ErrorAction Stop } catch { } }
}

function Expand-Photos([string]$zipPath, [string]$folder, [string]$name) {
    $written = New-Object System.Collections.Generic.List[string]
    $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $entries = @(Get-MediaEntries $archive)
        if ($entries.Count -eq 0) { throw 'This zip is not made up of only photos and videos, so it was left alone.' }
        [void][IO.Directory]::CreateDirectory($folder)
        Assert-FreeSpace $folder ($entries | Measure-Object -Property Length -Sum).Sum
        $mark = Get-WebMark $zipPath

        # Live Photos are a still + a .mov with the same name: keep each pair on one number.
        $groups = $entries |
            Group-Object { ($_.FullName -replace '\.[^.\\/]+$', '').ToLower() } |
            Sort-Object { ($_.Group | ForEach-Object { $_.LastWriteTime.UtcDateTime } | Sort-Object)[0] }, Name

        $n = if ($name) { Get-NextNumber $folder $name } else { 0 }
        foreach ($g in $groups) {
            foreach ($e in $g.Group) {
                $ext  = [IO.Path]::GetExtension($e.Name)
                $base = if ($name) { "$name$n" } else { Get-SafeBaseName $e.Name }
                $dest = [IO.Path]::Combine($folder, $base + $ext)
                $i = 2
                while ([IO.File]::Exists($dest)) {
                    $dest = [IO.Path]::Combine($folder, "$base ($i)$ext"); $i++
                }
                Copy-EntryToFile $e $dest $written
                Set-WebMark $dest $mark
            }
            $n++
        }
    } catch {
        # Undo a half-finished unpack. The zip is still there.
        foreach ($w in $written) { try { [IO.File]::Delete($w) } catch { } }
        throw
    } finally { $archive.Dispose() }

    Send-ToRecycleBin $zipPath
    $written.Count
}

# ---------- windows ----------

function Show-Message([string]$text, [string]$icon = 'Information') {
    [void][Windows.Forms.MessageBox]::Show($text, 'Unpack photos', 'OK', $icon)
}

function Show-UnpackDialog([string]$zipPath, [int]$count) {
    $form = New-Object Windows.Forms.Form -Property @{
        Text = 'Unpack photos'; ClientSize = '460,205'; StartPosition = 'CenterScreen'
        FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false; TopMost = $true
        Font = New-Object Drawing.Font('Segoe UI', 9)
    }
    $info = New-Object Windows.Forms.Label -Property @{
        Text = "$count files in $([IO.Path]::GetFileName($zipPath))"; Location = '15,12'; Size = '430,20'; AutoEllipsis = $true }
    $nameLabel = New-Object Windows.Forms.Label -Property @{
        Text = 'Name (leave blank to keep the original names)'; Location = '15,38'; Size = '430,18' }
    $nameBox = New-Object Windows.Forms.TextBox -Property @{ Location = '15,58'; Size = '430,24' }
    $preview = New-Object Windows.Forms.Label -Property @{
        Text = 'Keeping original names'; Location = '15,84'; Size = '430,18'; ForeColor = 'DimGray'; AutoEllipsis = $true }
    $folderLabel = New-Object Windows.Forms.Label -Property @{ Text = 'Folder'; Location = '15,108'; Size = '430,18' }
    $folderBox = New-Object Windows.Forms.TextBox -Property @{
        Text = [IO.Path]::GetDirectoryName($zipPath); Location = '15,128'; Size = '345,24' }
    $browse = New-Object Windows.Forms.Button -Property @{ Text = 'Browse...'; Location = '367,126'; Size = '78,27' }
    $ok = New-Object Windows.Forms.Button -Property @{ Text = 'Unpack'; Location = '265,166'; Size = '88,28' }
    $cancel = New-Object Windows.Forms.Button -Property @{
        Text = 'Leave as zip'; Location = '357,166'; Size = '88,28'; DialogResult = 'Cancel' }

    $nameBox.Add_TextChanged({
        $t = $nameBox.Text.Trim()
        $preview.Text = if ($t) { "${t}1, ${t}2, ${t}3 ..." } else { 'Keeping original names' }
    })
    $browse.Add_Click({
        $d = New-Object Windows.Forms.FolderBrowserDialog -Property @{ SelectedPath = $folderBox.Text }
        if ($d.ShowDialog($form) -eq 'OK') { $folderBox.Text = $d.SelectedPath }
    })
    $ok.Add_Click({
        if ($nameBox.Text.Trim().IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) {
            [void][Windows.Forms.MessageBox]::Show($form, 'A name can''t contain \ / : * ? " < > |', 'Unpack photos')
        } elseif (-not [IO.Path]::IsPathRooted($folderBox.Text.Trim())) {
            [void][Windows.Forms.MessageBox]::Show($form, 'Please choose a full folder path.', 'Unpack photos')
        } else { $form.DialogResult = 'OK' }
    })
    $form.Controls.AddRange(@($info,$nameLabel,$nameBox,$preview,$folderLabel,$folderBox,$browse,$ok,$cancel))
    $form.AcceptButton = $ok; $form.CancelButton = $cancel
    $form.Add_Shown({ $form.WindowState = 'Normal'; $form.Activate(); $nameBox.Focus() })

    try {
        if ($form.ShowDialog() -eq 'OK') {
            @{ Name = $nameBox.Text.Trim(); Folder = $folderBox.Text.Trim() }
        }
    } finally { $form.Dispose() }
}

function Invoke-Unpack([string]$zipPath, [int]$count) {
    $choice = Show-UnpackDialog $zipPath $count
    if (-not $choice) { return }
    try { [void](Expand-Photos $zipPath $choice.Folder $choice.Name) }
    catch { Show-Message "Couldn't finish: $($_.Exception.Message)`n`nThe zip has been kept." 'Warning' }
}

# ---------- watcher ----------

function Get-WatchedFolders {
    $list = Join-Path $InstallDir 'folders.txt'
    if (Test-Path -LiteralPath $list) {
        Get-Content -LiteralPath $list | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and -not $_.StartsWith('#') -and (Test-Path -LiteralPath $_ -PathType Container) }
    }
}

function Find-Zips($dir, [int]$depth) {
    # Looks in this folder and up to $depth levels of subfolders. Skips links and unreadable folders.
    try { $dir.GetFiles('*.zip') } catch { }
    if ($depth -gt 0) {
        $subs = try { $dir.GetDirectories() } catch { @() }
        foreach ($d in $subs) {
            if (-not ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Find-Zips $d ($depth - 1) }
        }
    }
}

function Get-ZipFiles {
    foreach ($f in @(Get-WatchedFolders)) { Find-Zips (New-Object IO.DirectoryInfo $f) 3 }
}

function Get-FileKey($f) { "$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)" }

function Test-Unlocked([string]$path) {
    try { [IO.File]::Open($path, 'Open', 'Read', 'None').Dispose(); $true } catch { $false }
}

function Start-Watcher {
    $mutex = New-Object Threading.Mutex($false, "Local\$AppName")
    try { if (-not $mutex.WaitOne(15000)) { return } } catch [Threading.AbandonedMutexException] { }

    $done = @{}; $previous = @{}
    foreach ($f in Get-ZipFiles) { $done[(Get-FileKey $f)] = $true }   # ignore zips already there

    while (Test-Path -LiteralPath $InstalledScript) {                  # stops itself once removed
        Start-Sleep -Seconds 2
        $current = @{}
        foreach ($f in @(Get-ZipFiles)) {
            $key = Get-FileKey $f
            if ($done[$key] -or $f.Length -eq 0) { continue }
            $current[$key] = $true
            # Ready once it has stopped growing and the browser has let go of it.
            if ($previous[$key] -and (Test-Unlocked $f.FullName)) {
                $done[$key] = $true
                $count = Get-MediaCount $f.FullName
                if ($count -gt 0) { Invoke-Unpack $f.FullName $count }
            }
        }
        $previous = $current
    }
}

# ---------- install / remove ----------

function Get-DownloadsFolder {
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $p = (Get-ItemProperty $k).'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($p) { [Environment]::ExpandEnvironmentVariables($p) } else { Join-Path $env:USERPROFILE 'Downloads' }
}

function Install-App {
    [void][IO.Directory]::CreateDirectory($InstallDir)
    if (-not $PSCommandPath) { throw 'Run the saved .ps1 file rather than pasting its contents into PowerShell.' }
    if ($PSCommandPath -ne $InstalledScript) {
        if (Test-Path -LiteralPath $InstalledScript) {
            # A running watcher stops itself when its script disappears.
            Remove-Item -LiteralPath $InstalledScript -Force; Start-Sleep -Seconds 4
        }
        Copy-Item -LiteralPath $PSCommandPath -Destination $InstalledScript -Force
    }
    Unblock-File -LiteralPath $InstalledScript
    $list = Join-Path $InstallDir 'folders.txt'
    if (-not (Test-Path -LiteralPath $list)) {
        Set-Content -LiteralPath $list -Encoding UTF8 -Value '# Folders to watch, one per line. Subfolders are included, 3 levels deep.', (Get-DownloadsFolder)
    }
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstalledScript`""

    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($StartupLink)
    $s.TargetPath = $PowerShellExe; $s.Arguments = "$psArgs -Watch"; $s.WindowStyle = 7; $s.Save()

    [void](New-Item -Path "$MenuKey\command" -Force)
    Set-ItemProperty -LiteralPath $MenuKey -Name '(default)' -Value 'Unpack photos here...'
    Set-ItemProperty -LiteralPath "$MenuKey\command" -Name '(default)' -Value "`"$PowerShellExe`" $psArgs -Zip `"%1`""

    Start-Process $PowerShellExe -ArgumentList "$psArgs -Watch" -WindowStyle Hidden
}

function Uninstall-App {
    foreach ($p in $StartupLink, $MenuKey, $InstallDir) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
    }
}

# ---------- start ----------

if ($MyInvocation.InvocationName -eq '.') { return }   # loaded for testing

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

# Windows applies the hidden/minimised launch state to the first window a program shows.
# Use that up on an invisible one, so the real popup appears normally.
$dummy = New-Object Windows.Forms.Form -Property @{ Opacity = 0; ShowInTaskbar = $false }
$dummy.Show(); $dummy.Close(); $dummy.Dispose()

$InstallDir      = Join-Path $env:LOCALAPPDATA $AppName
$InstalledScript = Join-Path $InstallDir "$AppName.ps1"
$StartupLink     = Join-Path ([Environment]::GetFolderPath('Startup')) "$AppName.lnk"
$MenuKey         = "HKCU:\Software\Classes\SystemFileAssociations\.zip\shell\$AppName"
$PowerShellExe   = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

try {
    if ($Watch) { Start-Watcher }
    elseif ($Zip) {
        $count = Get-MediaCount $Zip
        if ($count -gt 0) { Invoke-Unpack $Zip $count }
        else { Show-Message 'This zip is not made up of only photos and videos, so it was left alone.' }
    }
    elseif (Test-Path -LiteralPath $InstalledScript) {
        $a = [Windows.Forms.MessageBox]::Show("Already installed.`n`nYes = remove it`nNo = update to this version", 'Unpack photos', 'YesNoCancel', 'Question')
        if ($a -eq 'Yes') { Uninstall-App; Show-Message 'Removed.' }
        elseif ($a -eq 'No') { Install-App; Show-Message 'Updated and running.' }
    }
    else {
        $a = [Windows.Forms.MessageBox]::Show("Install iCloud Photos Zip Workflow?`n`nIt will start when you sign in, watch your Downloads folder and its subfolders, and add an option to the right-click menu for zip files.", 'Unpack photos', 'OKCancel', 'Question')
        if ($a -eq 'OK') { Install-App; Show-Message 'Installed and running. Try downloading a few photos from iCloud.' }
    }
} catch { Show-Message $_.Exception.Message 'Error' }
