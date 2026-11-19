
<#
.SYNOPSIS
    PowerShell Infrastructure Monitoring - Version 6.0

.DESCRIPTION
    Integrates HTTP monitoring, SSL certificate checks,
    SQLite persistence, email alerts and report generation.

.REQUIREMENTS
    PowerShell 7+
    PSSQLite module
#>

$ErrorActionPreference = "Stop"

# ==========================================
# PATHS AND CONFIGURATION
# ==========================================

$RootDirectory = $PSScriptRoot

$ConfigPath = Join-Path $RootDirectory "config.json"
$TargetPath = Join-Path $RootDirectory "targets.config"

$ModulesPath = Join-Path $RootDirectory "modules"

# ==========================================
# LOAD CONFIGURATION
# ==========================================

if (-not (Test-Path $ConfigPath)) {
    throw "Configuration file not found."
}

$Config = Get-Content $ConfigPath -Raw |
    ConvertFrom-Json

$DatabasePath = Join-Path `
    $RootDirectory `
    $Config.Database.Path

$ReportDirectory = Join-Path `
    $RootDirectory `
    $Config.Reports.Directory

New-Item -Path $ReportDirectory -ItemType Directory -Force |
    Out-Null

# ==========================================
# IMPORT MODULES
# ==========================================

. (Join-Path $ModulesPath "Database.ps1")
. (Join-Path $ModulesPath "HttpMonitor.ps1")
. (Join-Path $ModulesPath "SslMonitor.ps1")
. (Join-Path $ModulesPath "Notifications.ps1")

# ==========================================
# INITIALIZE MONITORING
# ==========================================

$StartTime = Get-Date
$ExecutionId = [guid]::NewGuid().ToString()

Write-Host "`n==========================================" -ForegroundColor Cyan
Write-Host "       INFRASTRUCTURE MONITORING"             -ForegroundColor Cyan
Write-Host "                VERSION 6.0"                  -ForegroundColor Cyan
Write-Host "==========================================`n" -ForegroundColor Cyan

Initialize-MonitoringDatabase -DatabasePath $DatabasePath

if (-not (Test-Path $TargetPath -PathType Leaf)) {
    throw "Target file not found."
}

$Targets = @(
    Get-Content $TargetPath |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.Trim() } |
        Select-Object -Unique
)

if ($Targets.Count -eq 0) {
    throw "No monitoring targets configured."
}

# ==========================================
# HTTP MONITORING
# ==========================================

$HttpResults = @(
    $Targets | ForEach-Object -Parallel {
        . (Join-Path $using:ModulesPath "HttpMonitor.ps1")

        Test-HttpEndpoint `
            -Url $_ `
            -ExecutionId $using:ExecutionId `
            -TimeoutSeconds $using:Config.Monitoring.RequestTimeout `
            -MaxRetries $using:Config.Monitoring.MaxRetries `
            -LatencyThresholdMs $using:Config.Monitoring.LatencyThreshold

    } -ThrottleLimit $Config.Monitoring.MaxConcurrency
)

# ==========================================
# SSL CERTIFICATE MONITORING
# ==========================================

$SslResults = @()

$HttpsTargets = @(
    $Targets |
        Where-Object { $_ -match "^https://" } |
        ForEach-Object {
            try {
                ([Uri]$_).GetLeftPart([System.UriPartial]::Authority)
            }
            catch {
                $null
            }
        } |
        Where-Object { $_ } |
        Select-Object -Unique
)

foreach ($Url in $HttpsTargets) {

    $SslResult = Test-SslCertificate `
        -Url $Url `
        -WarningDays $Config.Monitoring.SslWarningDays `
        -CriticalDays $Config.Monitoring.SslCriticalDays

    $SslResults += [PSCustomObject]@{
        ExecutionId       = $ExecutionId
        Timestamp         = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Host              = $SslResult.Host
        ExpirationDate    = $SslResult.ExpirationDate
        DaysRemaining     = $SslResult.DaysRemaining
        CertificateStatus = $SslResult.CertificateStatus
        ErrorMessage      = $SslResult.ErrorMessage
    }
}

# ==========================================
# DATABASE PERSISTENCE
# ==========================================

Save-MonitoringResults `
    -DatabasePath $DatabasePath `
    -Results $HttpResults

Save-SslResults `
    -DatabasePath $DatabasePath `
    -Results $SslResults

# ==========================================
# HISTORICAL METRICS
# ==========================================

$History = @(
    Get-MonitoringHistory -DatabasePath $DatabasePath
)

# ==========================================
# REPORT GENERATION
# ==========================================

$CsvPath = Join-Path $ReportDirectory "latest-results.csv"
$JsonPath = Join-Path $ReportDirectory "latest-results.json"
$SslCsvPath = Join-Path $ReportDirectory "ssl-results.csv"

if ($Config.Reports.CsvEnabled) {

    $HttpResults | Export-Csv `
        -Path $CsvPath `
        -NoTypeInformation `
        -Encoding utf8 `
        -Delimiter ";"

    $SslResults | Export-Csv `
        -Path $SslCsvPath `
        -NoTypeInformation `
        -Encoding utf8 `
        -Delimiter ";"
}

if ($Config.Reports.JsonEnabled) {

    $Report = [PSCustomObject]@{
        ExecutionId = $ExecutionId
        GeneratedAt = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        HttpResults = @($HttpResults)
        SslResults  = @($SslResults)
        History     = @($History)
    }

    ConvertTo-Json -InputObject $Report -Depth 8 |
        Set-Content -Path $JsonPath -Encoding utf8
}


# ==========================================
# HTML DASHBOARD GENERATION
# ==========================================

$DashboardDirectory = Join-Path $RootDirectory "dashboard"

New-Item -Path $DashboardDirectory -ItemType Directory -Force |
    Out-Null

$DashboardPath = Join-Path $DashboardDirectory "index.html"

$DashboardRows = foreach ($Item in $History) {

    [PSCustomObject]@{
        Endpoint       = $Item.URL
        TotalChecks    = $Item.TotalChecks
        Successful     = $Item.SuccessfulChecks
        Uptime         = "$($Item.UptimePercentage)%"
        AverageLatency = "$($Item.AverageLatency) ms"
    }
}

$HttpTable = $DashboardRows |
    ConvertTo-Html -Fragment

$SslRows = foreach ($Item in $SslResults) {
    [PSCustomObject]@{
        Host              = $Item.Host
        ExpirationDate    = $Item.ExpirationDate
        DaysRemaining     = $Item.DaysRemaining
        CertificateStatus = $Item.CertificateStatus
        ErrorMessage      = $Item.ErrorMessage
    }
}

$SslTable = if ($SslRows.Count -gt 0) {
    $SslRows | ConvertTo-Html -Fragment
}
else {
    "<p>No SSL monitoring results for this execution.</p>"
}

$DashboardHtml = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8"/>
    <title>Infrastructure Monitoring Dashboard</title>
    <style>
        body { font-family: Segoe UI, Arial, sans-serif; margin: 24px; }
        table { border-collapse: collapse; margin-bottom: 24px; }
        th, td { border: 1px solid #cccccc; padding: 6px 10px; text-align: left; }
        th { background: #f2f2f2; }
    </style>
</head>
<body>
    <h1>Infrastructure Monitoring Dashboard</h1>
    <p>Generated: $(Get-Date -Format "yyyy-MM-dd HH:mm:ss")</p>
    <p>Execution ID: $ExecutionId</p>

    <h2>HTTP Endpoint History</h2>
    $($HttpTable -join "`n")

    <h2>Latest SSL Monitoring Results</h2>
    $($SslTable -join "`n")
</body>
</html>
"@

$DashboardHtml | Set-Content -Path $DashboardPath -Encoding utf8

Write-Host "[INFO] Dashboard generated: $DashboardPath" `
    -ForegroundColor Cyan


# ==========================================
# ALERT EVALUATION
# ==========================================

$HttpFailures = @(
    $HttpResults | Where-Object { $_.Result -ne "SUCCESS" }
)

$SslWarnings = @(
    $SslResults |
        Where-Object {
            $_.CertificateStatus -in @(
                "WARNING",
                "CRITICAL",
                "EXPIRED",
                "VALIDATION_ERROR",
                "ERROR"
            )
        }
)

$AlertLines = @()

foreach ($Failure in $HttpFailures) {
    $AlertLines += "HTTP FAILURE: $($Failure.URL) - $($Failure.ErrorMessage)"
}

foreach ($Certificate in $SslWarnings) {
    $AlertLines += "SSL ALERT: $($Certificate.Host) - $($Certificate.CertificateStatus) - $($Certificate.DaysRemaining) days remaining"
}

if ($AlertLines.Count -gt 0 -and $Config.Notifications.Enabled) {

    try {

        Send-MonitoringAlert `
            -Subject "[ALERT] Infrastructure Monitoring - $($AlertLines.Count) issue(s)" `
            -Body ($AlertLines -join "`r`n") `
            -Configuration $Config.Notifications
    }
    catch {
        Write-Warning "Notification delivery failed: $($_.Exception.Message)"
    }
}

# ==========================================
# EXECUTION SUMMARY
# ==========================================

$Total = $HttpResults.Count

$Successful = @(
    $HttpResults | Where-Object { $_.Result -eq "SUCCESS" }
).Count

$Failed = $Total - $Successful

$SuccessRate = if ($Total -gt 0) {
    [math]::Round(($Successful / $Total) * 100, 2)
}
else {
    0
}

$Slow = @(
    $HttpResults | Where-Object { $_.LatencyStatus -eq "SLOW" }
).Count

$SslIssues = $SslWarnings.Count

$Duration = [math]::Round(
    ((Get-Date) - $StartTime).TotalSeconds, 2
)

Write-Host "`n==========================================" -ForegroundColor Cyan
Write-Host "              MONITORING SUMMARY" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

Write-Host "Execution ID:       $ExecutionId"
Write-Host "Total Endpoints:    $Total"
Write-Host "Successful:         $Successful" -ForegroundColor Green
Write-Host "Failed:             $Failed" -ForegroundColor Red
Write-Host "Success Rate:       $SuccessRate%"
Write-Host "Slow Endpoints:     $Slow" -ForegroundColor Yellow
Write-Host "SSL Issues:         $SslIssues" -ForegroundColor Yellow
Write-Host "Execution Time:     $Duration seconds"

Write-Host "`nDatabase:           $DatabasePath"
Write-Host "HTTP Report:        $CsvPath"
Write-Host "SSL Report:         $SslCsvPath"
Write-Host "JSON Report:        $JsonPath"

Write-Host "==========================================`n" -ForegroundColor Cyan

# Return non-zero when monitoring detects failures
if ($Failed -gt 0 -or $SslIssues -gt 0) {
    exit 1
}

exit 0
