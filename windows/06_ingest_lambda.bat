@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  06_ingest_lambda.bat  -  Ingest Lambda Functions, Layers,
REM                            Event Source Mappings, Aliases
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\lambda

echo [LAMBDA] Profile: %AWS_PROFILE%

echo [LAMBDA] Fetching Functions...
aws lambda list-functions %PROF% --query "Functions[*].{name:FunctionName,arn:FunctionArn,runtime:Runtime,role:Role,handler:Handler,memory:MemorySize,timeout:Timeout,lastModified:LastModified}" --output json > %OUT%\functions.json
echo [LAMBDA] Saved: %OUT%\functions.json

REM -- Write function names one-per-line to a temp file (avoids tab-on-one-line issue)
echo [LAMBDA] Fetching per-function details (env vars, VPC, layers, concurrency)...
aws lambda list-functions %PROF% --output json > %TEMP%\_lambda_raw.json
python -c "import json,sys; [print(f['FunctionName']) for f in json.load(open(sys.argv[1]))['Functions']]" %TEMP%\_lambda_raw.json > %TEMP%\_lambda_list.txt

for /f "usebackq tokens=*" %%F in ("%TEMP%\_lambda_list.txt") do (
    set FN=%%F
    echo   [LAMBDA] Function: !FN!
    aws lambda get-function-configuration         %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_config.json" 2>nul
    aws lambda list-function-event-invoke-configs %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_invoke_config.json" 2>nul
    aws lambda list-event-source-mappings         %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_esm.json" 2>nul
    aws lambda list-aliases                       %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_aliases.json" 2>nul
    aws lambda get-function-concurrency           %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_concurrency.json" 2>nul
    aws lambda get-policy                         %PROF% --function-name "!FN!" --output json > "%OUT%\fn_!FN!_policy.json" 2>nul
)

echo [LAMBDA] Fetching Layers...
aws lambda list-layers %PROF% --query "Layers[*].{name:LayerName,arn:LayerArn,latestVersion:LatestMatchingVersion.LayerVersionArn,runtime:LatestMatchingVersion.CompatibleRuntimes}" --output json > %OUT%\layers.json
echo [LAMBDA] Saved: %OUT%\layers.json

echo.
echo [LAMBDA] Done. Review files in %OUT%\
endlocal
exit /b 0
