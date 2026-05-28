@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  00_setup.bat  -  Pre-flight checks and workspace setup
REM ============================================================
setlocal EnableDelayedExpansion

echo [SETUP] Checking prerequisites...

where aws >nul 2>&1
if errorlevel 1 ( echo [ERROR] AWS CLI not found. Install from https://aws.amazon.com/cli/ & exit /b 1 )

where terraform >nul 2>&1
if errorlevel 1 ( echo [ERROR] Terraform not found. Install from https://www.terraform.io/downloads & exit /b 1 )

where python >nul 2>&1
if errorlevel 1 ( echo [ERROR] Python not found. Install from https://www.python.org/downloads/ & exit /b 1 )

echo [OK] AWS CLI version:
aws --version

echo [OK] Terraform version:
terraform version

REM -- Profile selection -------------------------------------------------------
if "%AWS_PROFILE%"=="" (
    echo.
    set /p AWS_PROFILE="[SETUP] Enter AWS profile name (leave blank for 'default'): "
    if "!AWS_PROFILE!"=="" set AWS_PROFILE=default
)
echo [INFO] Using AWS profile: %AWS_PROFILE%
set AWS_PROFILE=%AWS_PROFILE%

REM -- Region selection --------------------------------------------------------
if "%AWS_DEFAULT_REGION%"=="" (
    echo.
    set /p AWS_DEFAULT_REGION="[SETUP] Enter AWS region (leave blank for 'us-east-1'): "
    if "!AWS_DEFAULT_REGION!"=="" set AWS_DEFAULT_REGION=us-east-1
)
echo [INFO] Using region: %AWS_DEFAULT_REGION%
set AWS_DEFAULT_REGION=%AWS_DEFAULT_REGION%

REM -- Confirm AWS identity ----------------------------------------------------
echo.
echo [SETUP] Current AWS identity:
aws sts get-caller-identity --profile %AWS_PROFILE%
if errorlevel 1 ( echo [ERROR] Profile '%AWS_PROFILE%' not found or credentials invalid. & exit /b 1 )

REM -- Clean and recreate profile-scoped output directories -------------------
set IBASE=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%
set GBASE=generated\%AWS_PROFILE%\%AWS_DEFAULT_REGION%

echo.
echo [SETUP] Cleaning previous run data for profile '%AWS_PROFILE%' / region '%AWS_DEFAULT_REGION%'...
if exist "%IBASE%" ( rd /s /q "%IBASE%" )
if exist "%GBASE%" ( rd /s /q "%GBASE%" )

echo [SETUP] Creating output directories...
mkdir "%IBASE%\vpc"
mkdir "%IBASE%\ec2"
mkdir "%IBASE%\s3"
mkdir "%IBASE%\iam"
mkdir "%IBASE%\rds"
mkdir "%IBASE%\lambda"
mkdir "%IBASE%\sg"
mkdir "%IBASE%\eks"
mkdir "%IBASE%\cloudfront"
mkdir "%IBASE%\route53"
mkdir "%IBASE%\messaging"
mkdir "%IBASE%\secrets"
mkdir "%IBASE%\kms"
mkdir "%IBASE%\backup"
mkdir "%IBASE%\acm"
mkdir "%IBASE%\waf"
mkdir "%IBASE%\elasticache"
mkdir "%IBASE%\cloudwatch"
mkdir "%GBASE%"

echo.
echo [SETUP] Workspace ready.
echo   Imported : %IBASE%\
echo   Generated: %GBASE%\
endlocal
exit /b 0
