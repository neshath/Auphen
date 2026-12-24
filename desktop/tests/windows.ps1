# Runs the real app against a real window. Do not touch the mouse while it runs.
param([string]$Auphen = "$PSScriptRoot\..\target\release\auphen.exe", [string]$Picture = "$env:TEMP\auphen.png")
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Hand {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    public static void Key(byte key, bool down) { keybd_event(key, 0, down ? 0u : 2u, UIntPtr.Zero); }
}
'@
[Hand]::SetProcessDPIAware() | Out-Null
$work = Join-Path $env:TEMP ("auphen-" + [guid]::NewGuid())
New-Item -ItemType Directory $work | Out-Null
$clicks = "$work\clicks.txt"
$env:APPDATA = $work
$shell = (Get-Process -Id $PID).Path
$running = @()

function Save-Picture {
    $area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $map = New-Object System.Drawing.Bitmap $area.Width, $area.Height
    [System.Drawing.Graphics]::FromImage($map).CopyFromScreen(0, 0, 0, 0, $map.Size)
    $map.Save($Picture)
    if ($env:AUPHEN_TEST_LOG_PICTURE) {
        $small = New-Object System.Drawing.Bitmap $map, ([int]($area.Width / 2)), ([int]($area.Height / 2))
        $stream = New-Object System.IO.MemoryStream
        $small.Save($stream, [System.Drawing.Imaging.ImageFormat]::Jpeg)
        Write-Host "PICTURE:$([Convert]::ToBase64String($stream.ToArray()))"
    }
}
function Expect($got, $want, $what) {
    if ("$got" -ne "$want") { Save-Picture; throw "FAILED: $what. Expected '$want', got '$got'" }
    Write-Host "ok: $what"
}
function Clicked { (Get-Content $clicks | Where-Object { $_ }) -join ',' }
function Tap-Control { [Hand]::Key(0xA2, $true); Start-Sleep -Milliseconds 60; [Hand]::Key(0xA2, $false) }
function Set-Hand($x, $y) { [Hand]::SetCursorPos([int]$x, [int]$y) | Out-Null }

try {
    $running += Start-Process $shell "-NoProfile -File `"$PSScriptRoot\sample_app.ps1`" `"$clicks`"" -PassThru -RedirectStandardError "$work\sample.txt"
    Start-Sleep 6
    $running += $list = Start-Process $Auphen targets -PassThru -RedirectStandardOutput "$work\targets.txt" -RedirectStandardError "$work\errors.txt"
    $list.WaitForExit(20000) | Out-Null
    $places = @{}
    foreach ($line in Get-Content "$work\targets.txt") {
        if ($line -match "^\w+\t(.+)\t(-?\d+),(-?\d+) (\d+)x(\d+)$") {
            $places[$Matches[1]] = @(([int]$Matches[2] + [int]$Matches[4] / 2), ([int]$Matches[3] + [int]$Matches[5] / 2))
        }
    }
    Get-Content "$work\targets.txt", "$work\errors.txt" | Select-Object -Last 25 | Write-Host
    foreach ($title in 'New', 'Save', 'Redo', 'Delete', 'Send') { Expect ($places.ContainsKey($title)) $true "finds $title" }

    $area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $cx, $cy = ($area.Width / 2), ($area.Height / 2)
    $running += Start-Process $Auphen -PassThru -RedirectStandardError "$work\app.txt" -RedirectStandardOutput "$work\out.txt"
    Start-Sleep 2

    Set-Hand $cx $cy
    [Hand]::Key(0xA2, $true); [Hand]::Key(0x43, $true); [Hand]::Key(0x43, $false); [Hand]::Key(0xA2, $false)
    Start-Sleep -Milliseconds 2500
    Expect (Clicked) '' 'Ctrl+C does not open the overlay'

    Tap-Control
    Start-Sleep 3
    Expect (Clicked) '' 'opening never clicks by itself'

    $save = $places['Save']
    Set-Hand ($cx + ($save[0] - $cx) / 4) ($cy + ($save[1] - $cy) / 4)
    Start-Sleep -Milliseconds 1000
    Save-Picture
    Start-Sleep -Milliseconds 1500
    Expect (Clicked) 'Save' 'aiming from the dial clicks by direction'
    Start-Sleep 4
    Expect (Clicked) 'Save' 'resting does not click again'

    $send = $places['Send']
    Set-Hand $send[0] $send[1]
    Start-Sleep 3
    Expect (Clicked) 'Save' 'Send asks first'
    Set-Hand ($cx + 250) $cy
    Start-Sleep -Milliseconds 600
    Set-Hand $send[0] $send[1]
    Start-Sleep -Milliseconds 2500
    Expect (Clicked) 'Save,Send' 'coming back confirms'
    Write-Host 'all good on Windows'
}
finally {
    foreach ($log in "$work\app.txt", "$work\sample.txt") { if (Test-Path $log) { Get-Content $log | Write-Host } }
    $running | Where-Object { -not $_.HasExited } | Stop-Process -Force -ErrorAction SilentlyContinue
}
