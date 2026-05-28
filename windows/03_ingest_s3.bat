@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  03_ingest_s3.bat  -  Ingest S3 Buckets with config details
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\s3

echo [S3] Profile: %AWS_PROFILE%

echo [S3] Fetching bucket list...
aws s3api list-buckets %PROF% --query "Buckets[*].{name:Name,created:CreationDate}" --output json > %OUT%\buckets.json
echo [S3] Saved: %OUT%\buckets.json

REM -- Write bucket names one-per-line to a temp file (avoids tab-on-one-line issue)
aws s3api list-buckets %PROF% --output json > %TEMP%\_s3_raw.json
python -c "import json,sys; [print(b['Name']) for b in json.load(open(sys.argv[1]))['Buckets']]" %TEMP%\_s3_raw.json > %TEMP%\_s3_buckets.txt

echo [S3] Fetching per-bucket configuration (versioning, encryption, logging, policy)...
for /f "usebackq tokens=*" %%B in ("%TEMP%\_s3_buckets.txt") do (
    set BUCKET=%%B
    echo   [S3] Processing bucket: !BUCKET!

    aws s3api get-bucket-location          %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_location.json 2>nul
    aws s3api get-bucket-versioning        %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_versioning.json 2>nul
    aws s3api get-bucket-encryption        %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_encryption.json 2>nul
    aws s3api get-bucket-logging           %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_logging.json 2>nul
    aws s3api get-public-access-block      %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_public_access_block.json 2>nul
    aws s3api get-bucket-policy            %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_policy.json 2>nul
    aws s3api get-bucket-tagging           %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_tags.json 2>nul
    aws s3api get-bucket-lifecycle-configuration %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_lifecycle.json 2>nul
    aws s3api get-bucket-cors              %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_cors.json 2>nul
    aws s3api get-bucket-website           %PROF% --bucket !BUCKET! --output json > %OUT%\!BUCKET!_website.json 2>nul
)

echo.
echo [S3] Done. Review files in %OUT%\
endlocal
exit /b 0
