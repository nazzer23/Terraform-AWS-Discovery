@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  21_ingest_cloudwatch.bat  -  Ingest CloudWatch metric alarms
REM                                and CloudWatch Logs log groups
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\cloudwatch

echo [CW] Profile: %AWS_PROFILE%

echo [CW] Fetching CloudWatch metric alarms...
aws cloudwatch describe-alarms %PROF% --alarm-types MetricAlarm --query "MetricAlarms[*].{name:AlarmName,description:AlarmDescription,metric:MetricName,namespace:Namespace,statistic:Statistic,period:Period,threshold:Threshold,comparison:ComparisonOperator,evaluation_periods:EvaluationPeriods,actions_enabled:ActionsEnabled,alarm_actions:AlarmActions,ok_actions:OKActions,dimensions:Dimensions}" --output json > %OUT%\alarms.json
echo [CW] Saved: %OUT%\alarms.json

echo [CW] Fetching CloudWatch Logs log groups...
aws logs describe-log-groups %PROF% --query "logGroups[*].{name:logGroupName,retention:retentionInDays,kms_key:kmsKeyId}" --output json > %OUT%\log_groups.json
echo [CW] Saved: %OUT%\log_groups.json

echo.
echo [CW] Done. Review files in %OUT%\
endlocal
exit /b 0
