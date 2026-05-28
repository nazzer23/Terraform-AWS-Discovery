@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  08_generate_imports.bat  -  Generate Terraform resource files
REM                               and import blocks from ingested JSON.
REM ============================================================
setlocal EnableDelayedExpansion

where python >nul 2>&1
if errorlevel 1 ( echo [ERROR] Python not found - required for generation. & exit /b 1 )

if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1

echo [GEN] Profile : %AWS_PROFILE%
echo [GEN] Region  : %AWS_DEFAULT_REGION%
echo [GEN] Running generator...

python generate_resources.py %AWS_PROFILE% %AWS_DEFAULT_REGION%
if errorlevel 1 ( echo [ERROR] Generation failed. & exit /b 1 )

endlocal
exit /b 0
