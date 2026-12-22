param(
    [string]$Server = '.\SQLEXPRESS',
    [switch]$Recreate,
    [switch]$Test
)

$ErrorActionPreference = 'Stop'
$scripts = Join-Path $PSScriptRoot 'Database'

function New-RandomPassword {
    $bytes = New-Object byte[] 24
    $generator = [Security.Cryptography.RandomNumberGenerator]::Create()
    $generator.GetBytes($bytes)
    $generator.Dispose()
    'Aa1!' + [BitConverter]::ToString($bytes).Replace('-', '')
}

function Invoke-SqlFile($name) {
    $output = sqlcmd -S $Server -E -C -b -W -s '|' -f 65001 -i (Join-Path $scripts $name)
    if ($LASTEXITCODE -ne 0) { throw "$name failed:`n$($output -join "`n")" }
    $output
}

$exists = sqlcmd -S $Server -E -C -b -h -1 -W -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM sys.databases WHERE name = N'SRMS'"
if ($LASTEXITCODE -ne 0) { throw "Cannot connect to $Server. Pass your own server with -Server." }
if ([int]"$exists" -gt 0 -and -not $Recreate) {
    throw 'A database named SRMS already exists. Use -Recreate to delete it and create it again.'
}

$env:EncPassword = New-RandomPassword
$env:SignPassword = New-RandomPassword
try {
    if ($Test) {
        $results = foreach ($file in '02_Security_Tests.sql', '04_PartB_RoleRequest_Tests.sql', '05_RoleEdit_Tests.sql', '06_Inference_Session_Tests.sql') {
            Invoke-SqlFile '01_SRMS_Database.sql' | Out-Null
            Invoke-SqlFile $file | Where-Object { $_ -match '^\w+\|[^|]+\|(PASS|FAIL)\|' }
        }
        $failed = @($results | Where-Object { $_ -match '^\w+\|[^|]+\|FAIL' })
        $failed
        "$(@($results).Count - $failed.Count) of $(@($results).Count) tests passed"
    }

    Invoke-SqlFile '01_SRMS_Database.sql' | Select-Object -Last 1
    if ($Test -and $failed.Count -gt 0) { exit 1 }
}
finally {
    Remove-Item Env:EncPassword, Env:SignPassword
}
