@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  16_ingest_backup.bat  -  Ingest AWS Backup vaults, plans,
REM                             selections, and EBS DLM lifecycle
REM                             policies
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\backup

echo [BAK] Profile: %AWS_PROFILE%

REM -- AWS Backup ---------------------------------------------------------------
echo [BAK] Fetching backup vaults...
aws backup list-backup-vaults %PROF% --output json > %OUT%\vaults.json
echo [BAK] Saved: %OUT%\vaults.json

echo [BAK] Fetching backup plans...
aws backup list-backup-plans %PROF% --output json > %OUT%\plans.json
echo [BAK] Saved: %OUT%\plans.json

aws backup list-backup-plans %PROF% --output json > %TEMP%\_bak_plans_raw.json
python -c "import json,sys; [print(p['BackupPlanId']+'|'+p.get('BackupPlanName','unknown')) for p in json.load(open(sys.argv[1])).get('BackupPlansList',[])]" %TEMP%\_bak_plans_raw.json > %TEMP%\_bak_plan_ids.txt

for /f "usebackq tokens=1,2 delims=|" %%P in ("%TEMP%\_bak_plan_ids.txt") do (
    set PLAN_ID=%%P
    set PLAN_NAME=%%Q
    echo   [BAK] Plan: !PLAN_NAME!
    aws backup get-backup-plan %PROF% --backup-plan-id "!PLAN_ID!" --output json > "%OUT%\plan_!PLAN_ID!_detail.json" 2>nul
    aws backup list-backup-selections %PROF% --backup-plan-id "!PLAN_ID!" --output json > "%OUT%\plan_!PLAN_ID!_selections.json" 2>nul

    REM Fetch each selection detail
    aws backup list-backup-selections %PROF% --backup-plan-id "!PLAN_ID!" --output json > %TEMP%\_bak_sel_raw.json 2>nul
    python -c "import json,sys; [print(s['SelectionId']+'|'+s.get('SelectionName','unknown')) for s in json.load(open(sys.argv[1])).get('BackupSelectionsList',[])]" %TEMP%\_bak_sel_raw.json > %TEMP%\_bak_sel_ids.txt 2>nul

    for /f "usebackq tokens=1,2 delims=|" %%S in ("%TEMP%\_bak_sel_ids.txt") do (
        set SEL_ID=%%S
        aws backup get-backup-selection %PROF% --backup-plan-id "!PLAN_ID!" --selection-id "!SEL_ID!" --output json > "%OUT%\plan_!PLAN_ID!_selection_!SEL_ID!_detail.json" 2>nul
    )
)

echo [BAK] Fetching backup jobs (last 100)...
aws backup list-backup-jobs %PROF% --output json > %OUT%\recent_jobs.json 2>nul
echo [BAK] Saved: %OUT%\recent_jobs.json

REM -- EBS DLM Lifecycle Policies -----------------------------------------------
echo [DLM] Fetching DLM lifecycle policies...
aws dlm get-lifecycle-policies %PROF% --output json > %OUT%\dlm_policies.json 2>nul
echo [DLM] Saved: %OUT%\dlm_policies.json

aws dlm get-lifecycle-policies %PROF% --output json > %TEMP%\_dlm_raw.json 2>nul
python -c "import json,sys; [print(p['PolicyId']) for p in json.load(open(sys.argv[1])).get('Policies',[])]" %TEMP%\_dlm_raw.json > %TEMP%\_dlm_ids.txt 2>nul

for /f "usebackq tokens=*" %%D in ("%TEMP%\_dlm_ids.txt") do (
    set DLM_ID=%%D
    echo   [DLM] Policy: !DLM_ID!
    aws dlm get-lifecycle-policy %PROF% --policy-id "!DLM_ID!" --output json > "%OUT%\dlm_!DLM_ID!_detail.json" 2>nul
)

echo.
echo [BAK] Done. Review files in %OUT%\
endlocal
exit /b 0
