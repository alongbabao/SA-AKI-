param(
 [string]$Psql = 'F:\psql\bin\psql.exe',
 [string]$DbHost = 'localhost',
 [int]$Port = 5432,
 [string]$Database = 'mimiciv',
 [string]$DbUser = 'postgres'
)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new($false)
$OutputEncoding=[System.Text.UTF8Encoding]::new($false)
$env:PGCLIENTENCODING='UTF8'
$env:PGCONNECT_TIMEOUT='5'
if (-not(Test-Path -LiteralPath $Psql)){throw "找不到psql：$Psql"}
$resultDir=Join-Path $PSScriptRoot 'validation_results'
New-Item -ItemType Directory -Path $resultDir -Force | Out-Null
$arguments=@('-X','-h',$DbHost,'-p',"$Port",'-U',$DbUser,'-d',$Database,'-v','ON_ERROR_STOP=1','-f',(Join-Path $PSScriptRoot 'RUN_ALL.psql'))
$exports=@(
 @('flow.csv','SELECT * FROM pg_temp.csl_flow_report ORDER BY step'),
 @('outcomes.csv','SELECT * FROM pg_temp.csl_outcome_report ORDER BY item'),
 @('checks.csv','SELECT * FROM pg_temp.csl_check_report ORDER BY check_name')
)
foreach($export in $exports){
 $csvPath=(Join-Path $resultDir $export[0]).Replace('\','/').Replace("'","''")
 $arguments+=@('-c',("\copy ("+$export[1]+") TO '"+$csvPath+"' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8')"))
}
$arguments+=@('-f',(Join-Path $PSScriptRoot 'RUN_ALL_NAVICAT.sql'))
foreach($export in $exports){
 $csvPath=(Join-Path $resultDir ($export[0].Replace('.csv','_repeat.csv'))).Replace('\','/').Replace("'","''")
 $arguments+=@('-c',("\copy ("+$export[1]+") TO '"+$csvPath+"' WITH (FORMAT CSV, HEADER TRUE, ENCODING 'UTF8')"))
}
& $Psql @arguments 2>&1 | Tee-Object -FilePath (Join-Path $resultDir 'verification_run.log')
if($LASTEXITCODE -ne 0){throw "数据库验证失败，psql退出码：$LASTEXITCODE"}
foreach($export in $exports){
 $first=Join-Path $resultDir $export[0]
 $second=Join-Path $resultDir ($export[0].Replace('.csv','_repeat.csv'))
 if((Get-FileHash -LiteralPath $first -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $second -Algorithm SHA256).Hash){
  throw ("分步入口与合并入口输出不一致："+$export[0])
 }
}
Write-Output 'PASS: 分步入口与合并入口的流程、结局、核查汇总完全一致。'
