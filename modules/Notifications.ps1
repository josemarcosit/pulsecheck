
# Notifications.ps1

function Send-MonitoringAlert {

    param(
        [Parameter(Mandatory)]
        [string]$Subject,

        [Parameter(Mandatory)]
        [string]$Body,

        [Parameter(Mandatory)]
        [PSCustomObject]$Configuration
    )

    if (-not $Configuration.Enabled) {
        Write-Host "[INFO] Email notifications are disabled."
        return
    }

    $Password = [Environment]::GetEnvironmentVariable(
        "MONITOR_SMTP_PASSWORD"
    )

    if ([string]::IsNullOrWhiteSpace($Password)) {
        throw "MONITOR_SMTP_PASSWORD environment variable is missing."
    }

    $MailMessage = [System.Net.Mail.MailMessage]::new()
    $SmtpClient = $null

    try {

        $MailMessage.From = $Configuration.From
        $MailMessage.To.Add($Configuration.To)
        $MailMessage.Subject = $Subject
        $MailMessage.Body = $Body
        $MailMessage.IsBodyHtml = $false

        $SmtpClient = [System.Net.Mail.SmtpClient]::new(
            $Configuration.SmtpServer,
            [int]$Configuration.SmtpPort
        )

        $SmtpClient.EnableSsl = [bool]$Configuration.UseSsl

        $SmtpClient.Credentials = [System.Net.NetworkCredential]::new(
            $Configuration.From,
            $Password
        )

        $SmtpClient.Send($MailMessage)

        Write-Host "[INFO] Alert notification sent." -ForegroundColor Cyan
    }
    finally {

        $MailMessage.Dispose()

        if ($null -ne $SmtpClient) {
            $SmtpClient.Dispose()
        }
    }
}
