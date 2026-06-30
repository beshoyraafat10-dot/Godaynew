# ─── Share Link Timer ────────────────────────────────────────────────────────
# Run this after you forward the port in VS Code.
# It counts down and fires a Windows notification when time is up.
# Usage:  .\revoke-timer.ps1 -Hours 24
#         .\revoke-timer.ps1 -Hours 2 -Minutes 30
# ─────────────────────────────────────────────────────────────────────────────

param(
    [int]$Hours   = 24,
    [int]$Minutes = 0
)

$totalSeconds = ($Hours * 3600) + ($Minutes * 60)
$expiresAt    = (Get-Date).AddSeconds($totalSeconds)

Write-Host ""
Write-Host "  Share-link timer started." -ForegroundColor Cyan
Write-Host "  Link expires at: $($expiresAt.ToString('ddd dd MMM yyyy  HH:mm'))" -ForegroundColor Yellow
Write-Host "  Waiting $Hours h $Minutes min..." -ForegroundColor Gray
Write-Host ""

# Progress bar while waiting
$interval = 60  # update every 60 s
$elapsed  = 0
while ($elapsed -lt $totalSeconds) {
    $sleep = [Math]::Min($interval, $totalSeconds - $elapsed)
    Start-Sleep -Seconds $sleep
    $elapsed += $sleep
    $remaining = $totalSeconds - $elapsed
    $pct = [int](($elapsed / $totalSeconds) * 100)
    $remH = [Math]::Floor($remaining / 3600)
    $remM = [Math]::Floor(($remaining % 3600) / 60)
    Write-Progress -Activity "Share link active" `
        -Status "$remH h $remM min remaining" `
        -PercentComplete $pct
}

Write-Progress -Activity "Share link active" -Completed

# ── Windows toast notification ───────────────────────────────────────────────
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

$appId = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
$xml   = [Windows.Data.Xml.Dom.XmlDocument]::new()
$xml.LoadXml(@"
<toast duration="long">
  <visual>
    <binding template="ToastGeneric">
      <text>GoDay — Share Link Expired</text>
      <text>The $Hours h timer is up. Go to VS Code → PORTS panel, right-click port 4173 → Stop Forwarding Port.</text>
    </binding>
  </visual>
  <actions>
    <action content="Got it" arguments="dismiss" activationType="background"/>
  </actions>
</toast>
"@)

$toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)

Write-Host ""
Write-Host "  TIME'S UP! Revoke the link now:" -ForegroundColor Red
Write-Host "  VS Code → PORTS panel → right-click 4173 → Stop Forwarding Port" -ForegroundColor Yellow
Write-Host ""
