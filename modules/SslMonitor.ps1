
# SslMonitor.ps1

function Test-SslCertificate {

    param(
        [Parameter(Mandatory)]
        [string]$Url,

        [int]$WarningDays = 30,

        [int]$CriticalDays = 7,

        [int]$TimeoutSeconds = 5
    )

    $Uri = $null

    if (-not [Uri]::TryCreate(
        $Url,
        [UriKind]::Absolute,
        [ref]$Uri
    )) {
        throw "Invalid URL: $Url"
    }

    if ($Uri.Scheme -ne "https") {
        return [PSCustomObject]@{
            Host              = $Uri.Host
            ExpirationDate    = $null
            DaysRemaining     = $null
            CertificateStatus = "NOT_APPLICABLE"
            ErrorMessage      = "HTTPS is not enabled."
        }
    }

    $TcpClient = $null
    $SslStream = $null
    $Certificate = $null

    try {

        # Establish TCP connection
        $TcpClient = [System.Net.Sockets.TcpClient]::new()

        $ConnectTask = $TcpClient.ConnectAsync(
            $Uri.Host,
            $Uri.Port
        )

        if (-not $ConnectTask.Wait($TimeoutSeconds * 1000)) {
            throw "TCP connection timeout."
        }

        # Propagate asynchronous connection errors
        $ConnectTask.GetAwaiter().GetResult()

        # Use native SSL validation. A PowerShell script-block callback can be
        # invoked outside an active Runspace and must not be used here.
        $SslStream = [System.Net.Security.SslStream]::new(
            $TcpClient.GetStream(),
            $false,
            $null
        )

        # Configure TLS authentication
        $AuthOptions = [System.Net.Security.SslClientAuthenticationOptions]::new()
        $AuthOptions.TargetHost = $Uri.Host

        $AuthTask = $SslStream.AuthenticateAsClientAsync($AuthOptions)

        if (-not $AuthTask.Wait($TimeoutSeconds * 1000)) {
            throw "TLS handshake timeout."
        }

        # Propagate TLS authentication errors
        $AuthTask.GetAwaiter().GetResult()

        # Retrieve remote certificate
        if ($null -eq $SslStream.RemoteCertificate) {
            throw "Remote server did not provide a certificate."
        }

        $Certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
            $SslStream.RemoteCertificate
        )

        $ExpirationDate = $Certificate.NotAfter
        $DaysRemaining = [math]::Floor(
            ($ExpirationDate - (Get-Date)).TotalDays
        )

        # Determine certificate health
        $CertificateStatus = if ($DaysRemaining -lt 0) {
            "EXPIRED"
        }
        elseif ($DaysRemaining -le $CriticalDays) {
            "CRITICAL"
        }
        elseif ($DaysRemaining -le $WarningDays) {
            "WARNING"
        }
        else {
            "HEALTHY"
        }

        # Collect validation errors
        $ErrorMessage = $null

        [PSCustomObject]@{
            Host              = $Uri.Host
            ExpirationDate    = $ExpirationDate.ToString("yyyy-MM-dd HH:mm:ss")
            DaysRemaining     = $DaysRemaining
            CertificateStatus = $CertificateStatus
            ErrorMessage      = $ErrorMessage
        }
    }
    catch {

        $ExceptionMessage = $_.Exception.GetBaseException().Message

        $CertificateStatus = if (
            $ExceptionMessage -match "certificate|chain|SSL|TLS|authentication"
        ) {
            "VALIDATION_ERROR"
        }
        else {
            "ERROR"
        }

        [PSCustomObject]@{
            Host              = $Uri.Host
            ExpirationDate    = $null
            DaysRemaining     = $null
            CertificateStatus = $CertificateStatus
            ErrorMessage      = $ExceptionMessage
        }
    }
    finally {

        if ($null -ne $Certificate) {
            $Certificate.Dispose()
        }

        if ($null -ne $SslStream) {
            $SslStream.Dispose()
        }

        if ($null -ne $TcpClient) {
            $TcpClient.Dispose()
        }
    }
}
