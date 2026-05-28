@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  15_ingest_kms.bat  -  Ingest KMS customer-managed keys,
REM                          aliases and key policies
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\kms

echo [KMS] Profile: %AWS_PROFILE%

echo [KMS] Fetching KMS key list...
aws kms list-keys %PROF% --output json > %TEMP%\_kms_raw.json
python -c "import json,sys; [print(k['KeyId']) for k in json.load(open(sys.argv[1])).get('Keys',[])]" %TEMP%\_kms_raw.json > %TEMP%\_kms_ids.txt

echo [KMS] Fetching key details (customer-managed keys only)...
for /f "usebackq tokens=*" %%K in ("%TEMP%\_kms_ids.txt") do (
    set KID=%%K
    aws kms describe-key %PROF% --key-id "!KID!" --output json > %TEMP%\_kms_key_tmp.json 2>nul
    REM Only keep customer-managed keys (skip AWS-managed and AWS-owned)
    python -c "import json,sys; d=json.load(open(sys.argv[1])); m=d.get('KeyMetadata',{}); print('keep') if m.get('KeyManager')=='CUSTOMER' and m.get('KeyState')=='Enabled' else print('skip')" %TEMP%\_kms_key_tmp.json > %TEMP%\_kms_key_action.txt 2>nul
    set /p KMS_ACTION=< %TEMP%\_kms_key_action.txt
    if "!KMS_ACTION!"=="keep" (
        echo   [KMS] Key: !KID!
        copy %TEMP%\_kms_key_tmp.json "%OUT%\key_!KID!_detail.json" >nul
        aws kms get-key-policy %PROF% --key-id "!KID!" --policy-name default --output json > "%OUT%\key_!KID!_policy.json" 2>nul
        aws kms list-aliases %PROF% --key-id "!KID!" --output json > "%OUT%\key_!KID!_aliases.json" 2>nul
        aws kms list-resource-tags %PROF% --key-id "!KID!" --output json > "%OUT%\key_!KID!_tags.json" 2>nul
    )
)

echo.
echo [KMS] Done. Review files in %OUT%\
endlocal
exit /b 0
