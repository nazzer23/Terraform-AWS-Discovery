@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  17_generate_report.bat  -  Generate HTML + CSV reconciliation
REM                               report from all imported profiles.
REM
REM  Usage:
REM    17_generate_report.bat               <- all profiles under imported/
REM    17_generate_report.bat prod staging  <- specific profiles only
REM ============================================================

echo [RPT] Generating reconciliation report...
python generate_report.py %*
if errorlevel 1 (
    echo [RPT] Report generation failed.
    exit /b 1
)
echo [RPT] Open report\report.html in a browser to review.
exit /b 0
