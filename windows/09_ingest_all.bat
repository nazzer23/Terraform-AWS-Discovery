@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  09_ingest_all.bat  -  Run the full ingestion pipeline,
REM                         optionally across multiple profiles.
REM
REM  Usage:
REM    09_ingest_all.bat                         <- prompts for profile(s)
REM    09_ingest_all.bat prod                    <- single profile
REM    09_ingest_all.bat prod staging dev        <- multiple profiles
REM    set AWS_PROFILES=prod,staging,dev && 09_ingest_all.bat
REM
REM  PowerShell:
REM    $env:AWS_PROFILES="prod,staging,dev"; .\09_ingest_all.bat
REM ============================================================
setlocal EnableDelayedExpansion

REM --- Resolve profile list ---------------------------------------------------
REM Priority: 1) CLI args  2) AWS_PROFILES env var  3) prompt

set PROFILE_LIST=

if not "%~1"=="" (
    set PROFILE_LIST=%*
    goto :got_profiles
)

if not "%AWS_PROFILES%"=="" (
    set PROFILE_LIST=%AWS_PROFILES:,= %
    goto :got_profiles
)

echo.
set /p PROFILE_LIST="Enter AWS profile(s) space-separated (leave blank for 'default'): "
if "!PROFILE_LIST!"=="" set PROFILE_LIST=default

:got_profiles

REM --- Resolve region (once for all profiles) ---------------------------------
if "%AWS_DEFAULT_REGION%"=="" (
    echo.
    set /p AWS_DEFAULT_REGION="Enter AWS region (leave blank for 'us-east-1'): "
    if "!AWS_DEFAULT_REGION!"=="" set AWS_DEFAULT_REGION=us-east-1
)
echo [INFO] Region  : %AWS_DEFAULT_REGION%
echo [INFO] Profiles: %PROFILE_LIST%

REM --- Count profiles ---------------------------------------------------------
set TOTAL=0
set PASSED=0
set FAILED=0
set FAILED_LIST=

for %%P in (%PROFILE_LIST%) do set /a TOTAL+=1

REM --- Run pipeline for each profile ------------------------------------------
for %%P in (%PROFILE_LIST%) do call :run_profile %%P

REM --- Summary ----------------------------------------------------------------
echo.
echo ============================================================
echo  Ingestion summary
echo  Region  : !AWS_DEFAULT_REGION!
echo  Total   : !TOTAL!
echo  Passed  : !PASSED!
echo  Failed  : !FAILED!
if not "!FAILED_LIST!"=="" echo  Failed profiles:!FAILED_LIST!
echo ============================================================

REM --- Reconciliation report (runs regardless of partial failures) ------------
echo.
echo [RPT] Generating reconciliation report...
call "%~dp0\17_generate_report.bat"
echo [RPT] Report: report\report.html

if %FAILED% GTR 0 exit /b 1
endlocal
exit /b 0

REM ============================================================
REM  Subroutine - run the full pipeline for one profile
REM ============================================================
:run_profile
set AWS_PROFILE=%~1

echo.
echo ============================================================
echo  [%AWS_PROFILE%] Starting ingestion  (Region: %AWS_DEFAULT_REGION%)
echo ============================================================

call "%~dp0\00_setup.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at setup      & call :record_failure & goto :run_profile_end )

call "%~dp0\01_ingest_vpc.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at VPC        & call :record_failure & goto :run_profile_end )

call "%~dp0\02_ingest_ec2.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at EC2        & call :record_failure & goto :run_profile_end )

call "%~dp0\03_ingest_s3.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at S3         & call :record_failure & goto :run_profile_end )

call "%~dp0\04_ingest_iam.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at IAM        & call :record_failure & goto :run_profile_end )

call "%~dp0\05_ingest_rds.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at RDS        & call :record_failure & goto :run_profile_end )

call "%~dp0\06_ingest_lambda.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at Lambda     & call :record_failure & goto :run_profile_end )

call "%~dp0\07_ingest_sg.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at SG         & call :record_failure & goto :run_profile_end )

call "%~dp0\10_ingest_eks.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at EKS        & call :record_failure & goto :run_profile_end )

call "%~dp0\11_ingest_cloudfront.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at CloudFront & call :record_failure & goto :run_profile_end )

call "%~dp0\12_ingest_route53.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at Route53    & call :record_failure & goto :run_profile_end )

call "%~dp0\13_ingest_messaging.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at Messaging  & call :record_failure & goto :run_profile_end )

call "%~dp0\14_ingest_secrets.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at Secrets    & call :record_failure & goto :run_profile_end )

call "%~dp0\15_ingest_kms.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at KMS        & call :record_failure & goto :run_profile_end )

call "%~dp0\16_ingest_backup.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at Backup      & call :record_failure & goto :run_profile_end )

call "%~dp0\18_ingest_acm.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at ACM         & call :record_failure & goto :run_profile_end )

call "%~dp0\19_ingest_waf.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at WAF         & call :record_failure & goto :run_profile_end )

call "%~dp0\20_ingest_elasticache.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at ElastiCache & call :record_failure & goto :run_profile_end )

call "%~dp0\21_ingest_cloudwatch.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at CloudWatch  & call :record_failure & goto :run_profile_end )

call "%~dp0\08_generate_imports.bat"
if errorlevel 1 ( echo [!AWS_PROFILE!] FAILED at generate   & call :record_failure & goto :run_profile_end )

set /a PASSED+=1
echo.
echo [%AWS_PROFILE%] Done.
echo   Raw data : imported\!AWS_PROFILE!\!AWS_DEFAULT_REGION!\
echo   TF files : generated\!AWS_PROFILE!\!AWS_DEFAULT_REGION!\

:run_profile_end
goto :eof

:record_failure
set /a FAILED+=1
set FAILED_LIST=!FAILED_LIST! !AWS_PROFILE!
goto :eof
