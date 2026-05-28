@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  18_ingest_acm.bat  -  Ingest ACM Certificates
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\acm

echo [ACM] Profile: %AWS_PROFILE%

echo [ACM] Fetching certificate list...
aws acm list-certificates %PROF% --query "CertificateSummaryList[*].{arn:CertificateArn,domain:DomainName,status:Status}" --output json > %OUT%\certificates.json
echo [ACM] Saved: %OUT%\certificates.json

echo [ACM] Fetching certificate details (per certificate)...
python -c "import json,sys; [print(c['arn']+'|'+c['arn'].split('/')[-1]) for c in json.load(open(sys.argv[1])) if c.get('arn')]" %OUT%\certificates.json > %TEMP%\_acm_list.txt
for /f "usebackq tokens=1,2 delims=|" %%A in ("%TEMP%\_acm_list.txt") do (
    echo   [ACM] Certificate: %%B
    aws acm describe-certificate %PROF% --certificate-arn "%%A" --output json > "%OUT%\cert_%%B_detail.json" 2>nul
)

echo.
echo [ACM] Done. Review files in %OUT%\
endlocal
exit /b 0
