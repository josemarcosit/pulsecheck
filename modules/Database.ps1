
# Database.ps1

# Initialize the SQLite database
function Initialize-MonitoringDatabase {

    param(
        [Parameter(Mandatory)]
        [string]$DatabasePath
    )

    $DatabaseDirectory = Split-Path $DatabasePath -Parent

    if (-not (Test-Path $DatabaseDirectory)) {
        New-Item -Path $DatabaseDirectory -ItemType Directory -Force |
            Out-Null
    }

    if (-not (Get-Module -ListAvailable -Name PSSQLite)) {
        throw "PSSQLite module is not installed."
    }

    Import-Module PSSQLite -ErrorAction Stop

    $Schema = @"
CREATE TABLE IF NOT EXISTS MonitoringResults (
    Id INTEGER PRIMARY KEY AUTOINCREMENT,
    ExecutionId TEXT NOT NULL,
    Timestamp TEXT NOT NULL,
    URL TEXT NOT NULL,
    StatusCode INTEGER,
    ResponseTimeMs REAL,
    Result TEXT NOT NULL,
    ErrorMessage TEXT
);

CREATE TABLE IF NOT EXISTS SslResults (
    Id INTEGER PRIMARY KEY AUTOINCREMENT,
    ExecutionId TEXT NOT NULL,
    Timestamp TEXT NOT NULL,
    Host TEXT NOT NULL,
    ExpirationDate TEXT,
    DaysRemaining INTEGER,
    CertificateStatus TEXT,
    ErrorMessage TEXT
);

CREATE INDEX IF NOT EXISTS idx_monitoring_url
ON MonitoringResults(URL);

CREATE INDEX IF NOT EXISTS idx_monitoring_execution
ON MonitoringResults(ExecutionId);

CREATE INDEX IF NOT EXISTS idx_ssl_host
ON SslResults(Host);
"@

    Invoke-SqliteQuery `
        -DataSource $DatabasePath `
        -Query $Schema |
        Out-Null
}

# Save HTTP monitoring results
function Save-MonitoringResults {

    param(
        [string]$DatabasePath,
        [array]$Results
    )

    $Query = @"
INSERT INTO MonitoringResults
(ExecutionId, Timestamp, URL, StatusCode, ResponseTimeMs, Result, ErrorMessage)
VALUES
(@ExecutionId, @Timestamp, @URL, @StatusCode, @ResponseTimeMs, @Result, @ErrorMessage);
"@

    foreach ($Item in $Results) {

        $Parameters = @{
            ExecutionId    = $Item.ExecutionId
            Timestamp      = $Item.Timestamp
            URL            = $Item.URL
            StatusCode     = $Item.StatusCode
            ResponseTimeMs = $Item.ResponseTimeMs
            Result         = $Item.Result
            ErrorMessage   = $Item.ErrorMessage
        }

        Invoke-SqliteQuery `
            -DataSource $DatabasePath `
            -Query $Query `
            -SqlParameters $Parameters |
            Out-Null
    }
}

# Save SSL monitoring results
function Save-SslResults {

    param(
        [string]$DatabasePath,
        [array]$Results
    )

    $Query = @"
INSERT INTO SslResults
(ExecutionId, Timestamp, Host, ExpirationDate, DaysRemaining, CertificateStatus, ErrorMessage)
VALUES
(@ExecutionId, @Timestamp, @Host, @ExpirationDate, @DaysRemaining, @CertificateStatus, @ErrorMessage);
"@

    foreach ($Item in $Results) {

        $Parameters = @{
            ExecutionId       = $Item.ExecutionId
            Timestamp         = $Item.Timestamp
            Host              = $Item.Host
            ExpirationDate    = $Item.ExpirationDate
            DaysRemaining     = $Item.DaysRemaining
            CertificateStatus = $Item.CertificateStatus
            ErrorMessage      = $Item.ErrorMessage
        }

        Invoke-SqliteQuery `
            -DataSource $DatabasePath `
            -Query $Query `
            -SqlParameters $Parameters |
            Out-Null
    }
}

# Retrieve historical endpoint availability
function Get-MonitoringHistory {

    param(
        [string]$DatabasePath
    )

    $Query = @"
SELECT
    URL,
    COUNT(*) AS TotalChecks,
    SUM(CASE WHEN Result = 'SUCCESS' THEN 1 ELSE 0 END) AS SuccessfulChecks,
    ROUND(
        100.0 * SUM(CASE WHEN Result = 'SUCCESS' THEN 1 ELSE 0 END)
        / COUNT(*), 2
    ) AS UptimePercentage,
    ROUND(AVG(ResponseTimeMs), 2) AS AverageLatency
FROM MonitoringResults
GROUP BY URL
ORDER BY URL;
"@

    Invoke-SqliteQuery `
        -DataSource $DatabasePath `
        -Query $Query
}
