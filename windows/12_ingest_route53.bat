@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  12_ingest_route53.bat  -  Ingest Route53 Hosted Zones,
REM                              Resource Record Sets,
REM                              Health Checks, Resolver Rules
REM  Note: Route53 is a global service - region is not used.
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\route53

echo [R53] Profile: %AWS_PROFILE%

echo [R53] Fetching hosted zones...
aws route53 list-hosted-zones %PROF% --output json > %OUT%\zones.json
echo [R53] Saved: %OUT%\zones.json

echo [R53] Fetching records per zone...
aws route53 list-hosted-zones %PROF% --output json > %TEMP%\_r53_zones_raw.json
python -c "import json,sys; [print(z['Id'].split('/')[-1]+'|'+z['Name'].rstrip('.')) for z in json.load(open(sys.argv[1]))['HostedZones']]" %TEMP%\_r53_zones_raw.json > %TEMP%\_r53_zone_ids.txt

for /f "usebackq tokens=1,2 delims=|" %%Z in ("%TEMP%\_r53_zone_ids.txt") do (
    set ZONE_ID=%%Z
    set ZONE_NAME=%%W
    echo   [R53] Zone: !ZONE_ID!
    aws route53 list-resource-record-sets %PROF% --hosted-zone-id "!ZONE_ID!" --output json > "%OUT%\zone_!ZONE_ID!_records.json" 2>nul
    aws route53 get-hosted-zone %PROF% --id "!ZONE_ID!" --output json > "%OUT%\zone_!ZONE_ID!_detail.json" 2>nul
)

echo [R53] Fetching health checks...
aws route53 list-health-checks %PROF% --output json > %OUT%\health_checks.json 2>nul
echo [R53] Saved: %OUT%\health_checks.json

echo [R53] Fetching Resolver rules...
aws route53resolver list-resolver-rules %PROF% --output json > %OUT%\resolver_rules.json 2>nul
echo [R53] Saved: %OUT%\resolver_rules.json

echo [R53] Fetching Resolver endpoints...
aws route53resolver list-resolver-endpoints %PROF% --output json > %OUT%\resolver_endpoints.json 2>nul
echo [R53] Saved: %OUT%\resolver_endpoints.json

echo.
echo [R53] Done. Review files in %OUT%\
endlocal
exit /b 0
