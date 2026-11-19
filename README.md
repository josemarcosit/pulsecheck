# smoketesting
A PowerShell Script for Smoke Testing

## How to execute
```prompt
# Check PowerShell version
$PSVersionTable.PSVersion

# Execute monitoring
pwsh -File .\PowerShellSmoke.ps1

# Open dashboard
Start-Process .\dashboard\index.html
```

# Dashboard
![Schema](images/monitoring.png)

## Example: targets.txt
```prompt
https://www.windows93.net
https://www.asciimation.co.nz
https://dos.zone
https://telehack.com
https://t.ly 
https://is.gd
https://geekprank.com 
```


## Example output
```prompt
==========================================
       INFRASTRUCTURE MONITORING
                VERSION 6.0
==========================================

[INFO] Dashboard generated: .\dashboard\index.html                                                 

==========================================
              MONITORING SUMMARY
==========================================
Execution ID:       edf99f1c-b5be-4c69-a2c2-044c1d90332f
Total Endpoints:    7
Successful:         5
Failed:             2
Success Rate:       71.43%
Slow Endpoints:     0
SSL Issues:         1
Execution Time:     7.67 seconds

Database:           .\database\monitoring.db
HTTP Report:        .\reports\latest-results.csv
SSL Report:         .\reports\ssl-results.csv
JSON Report:        .\reports\latest-results.json
==========================================
```
