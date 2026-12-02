param(
 [string]$Psql = 'F:\psql\bin\psql.exe',
 [string]$DbHost = 'localhost',
 [int]$Port = 5432,
 [string]$Database = 'mimiciv',
 [string]$DbUser = 'postgres'
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Psql)) { throw "找不到 psql：$Psql" }
$env:PGCLIENTENCODING = 'UTF8'
$env:PGCONNECT_TIMEOUT = '5'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
# 密码不写入脚本；默认由 psql 在本机终端提示输入，输入不回显。
& $Psql -X -h $DbHost -p $Port -U $DbUser -d $Database -v ON_ERROR_STOP=1 -f (Join-Path $PSScriptRoot 'RUN_ALL.psql')
if ($LASTEXITCODE -ne 0) { throw "SQL执行失败，psql退出码：$LASTEXITCODE" }
