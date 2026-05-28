@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  14_ingest_secrets.bat  -  Ingest Secrets Manager (metadata
REM                              only, NO secret values) and
REM                              SSM Parameter Store (metadata only)
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\secrets

echo [SEC] Profile: %AWS_PROFILE%

REM -- Secrets Manager (metadata ONLY - values are never fetched) ---------------
echo [SEC] Fetching Secrets Manager secrets (metadata only)...
aws secretsmanager list-secrets %PROF% --output json > %OUT%\secrets_manager.json
echo [SEC] Saved: %OUT%\secrets_manager.json

aws secretsmanager list-secrets %PROF% --output json > %TEMP%\_sm_raw.json
python -c "import json,sys; [print(s['ARN']+'|'+s['Name']) for s in json.load(open(sys.argv[1])).get('SecretList',[])]" %TEMP%\_sm_raw.json > %TEMP%\_sm_list.txt

for /f "usebackq tokens=1,2 delims=|" %%A in ("%TEMP%\_sm_list.txt") do (
    set SARN=%%A
    set SNAME=%%B
    echo   [SEC] Secret: !SNAME!
    aws secretsmanager describe-secret %PROF% --secret-id "!SARN!" --output json > "%OUT%\sm_!SNAME!_detail.json" 2>nul
    aws secretsmanager get-resource-policy %PROF% --secret-id "!SARN!" --output json > "%OUT%\sm_!SNAME!_policy.json" 2>nul
)

REM -- SSM Parameter Store (metadata ONLY - values are never fetched) -----------
echo [SSM] Fetching Parameter Store parameters (metadata only)...
aws ssm describe-parameters %PROF% --output json > %OUT%\ssm_parameters.json
echo [SSM] Saved: %OUT%\ssm_parameters.json

echo.
echo [SEC] Done. Review files in %OUT%\
echo [SEC] NOTE: Secret values and parameter values were intentionally NOT fetched.
endlocal
exit /b 0
