# HttpMonitor.ps1

function Test-HttpEndpoint {

    param(
        [Parameter(Mandatory)]
        [string]$Url,

        [Parameter(Mandatory)]
        [string]$ExecutionId,

        [int]$TimeoutSeconds = 5,

        [int]$MaxRetries = 2,

        [double]$LatencyThresholdMs = 2000
    )

    $StatusCode = $null
    $ResponseTime = $null
    $ErrorMessage = $null
    $Result = "FAILED"
    $Attempts = 0
    $ParsedUri = $null

    if (
        -not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$ParsedUri) -or
        $ParsedUri.Scheme -notin @("http", "https")
    ) {
        $ErrorMessage = "Invalid HTTP or HTTPS URL."
    }
    else {
        for ($Attempt = 1; $Attempt -le ($MaxRetries + 1); $Attempt++) {
            $Attempts = $Attempt
            $Timer = [System.Diagnostics.Stopwatch]::StartNew()

            try {
                $Response = Invoke-WebRequest `
                    -Uri $Url `
                    -Method Get `
                    -TimeoutSec $TimeoutSeconds `
                    -ErrorAction Stop

                $Timer.Stop()
                $StatusCode = [int]$Response.StatusCode
                $ResponseTime = [math]::Round(
                    $Timer.Elapsed.TotalMilliseconds,
                    2
                )

                if ($StatusCode -ge 200 -and $StatusCode -lt 300) {
                    $Result = "SUCCESS"
                    $ErrorMessage = $null
                    break
                }

                $ErrorMessage = "Unexpected HTTP status: $StatusCode"
            }
            catch {
                $Timer.Stop()
                $ResponseTime = [math]::Round(
                    $Timer.Elapsed.TotalMilliseconds,
                    2
                )
                $ErrorMessage = $_.Exception.GetBaseException().Message

                if ($null -ne $_.Exception.Response) {
                    try {
                        $StatusCode = [int]$_.Exception.Response.StatusCode
                    }
                    catch {
                        $StatusCode = $null
                    }
                }
            }

            if ($Attempt -le $MaxRetries) {
                Start-Sleep -Seconds 1
            }
        }
    }

    $LatencyStatus = if (
        $null -ne $ResponseTime -and
        $ResponseTime -gt $LatencyThresholdMs
    ) {
        "SLOW"
    }
    else {
        "NORMAL"
    }

    [PSCustomObject]@{
        ExecutionId    = $ExecutionId
        Timestamp      = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        URL            = $Url
        StatusCode     = $StatusCode
        ResponseTimeMs = $ResponseTime
        Attempts       = $Attempts
        Result         = $Result
        LatencyStatus  = $LatencyStatus
        ErrorMessage   = $ErrorMessage
    }
}