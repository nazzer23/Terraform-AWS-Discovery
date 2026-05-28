@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  11_ingest_cloudfront.bat  -  Ingest CloudFront Distributions,
REM                                Origin Access Identities,
REM                                Cache Policies, Functions
REM  Note: CloudFront is a global service - region is not used.
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\cloudfront

echo [CF] Profile: %AWS_PROFILE%

echo [CF] Fetching distributions list...
aws cloudfront list-distributions %PROF% --output json > %OUT%\distributions_list.json
echo [CF] Saved: %OUT%\distributions_list.json

echo [CF] Fetching per-distribution full config...
aws cloudfront list-distributions %PROF% --output json > %TEMP%\_cf_raw.json
python -c "import json,sys; data=json.load(open(sys.argv[1])); items=data.get('DistributionList',{}).get('Items',[]); [print(d['Id']) for d in items]" %TEMP%\_cf_raw.json > %TEMP%\_cf_ids.txt

for /f "usebackq tokens=*" %%D in ("%TEMP%\_cf_ids.txt") do (
    set DIST=%%D
    echo   [CF] Distribution: !DIST!
    aws cloudfront get-distribution %PROF% --id "!DIST!" --output json > "%OUT%\dist_!DIST!_detail.json" 2>nul
    aws cloudfront get-distribution-config %PROF% --id "!DIST!" --output json > "%OUT%\dist_!DIST!_config.json" 2>nul
)

echo [CF] Fetching Origin Access Identities...
aws cloudfront list-cloud-front-origin-access-identities %PROF% --output json > %OUT%\origin_access_identities.json 2>nul
echo [CF] Saved: %OUT%\origin_access_identities.json

echo [CF] Fetching Cache Policies...
aws cloudfront list-cache-policies %PROF% --type custom --output json > %OUT%\cache_policies.json 2>nul
echo [CF] Saved: %OUT%\cache_policies.json

echo [CF] Fetching CloudFront Functions...
aws cloudfront list-functions %PROF% --output json > %OUT%\functions.json 2>nul
echo [CF] Saved: %OUT%\functions.json

echo.
echo [CF] Done. Review files in %OUT%\
endlocal
exit /b 0
