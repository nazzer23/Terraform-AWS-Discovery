@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  13_ingest_messaging.bat  -  Ingest SNS Topics,
REM                               SQS Queues and their configs
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\messaging

echo [MSG] Profile: %AWS_PROFILE%

REM -- SNS -----------------------------------------------------------------------
echo [SNS] Fetching topics...
aws sns list-topics %PROF% --output json > %OUT%\sns_topics.json
echo [SNS] Saved: %OUT%\sns_topics.json

aws sns list-topics %PROF% --output json > %TEMP%\_sns_raw.json
python -c "import json,sys; [print(t['TopicArn']) for t in json.load(open(sys.argv[1])).get('Topics',[])]" %TEMP%\_sns_raw.json > %TEMP%\_sns_arns.txt

for /f "usebackq tokens=*" %%T in ("%TEMP%\_sns_arns.txt") do (
    set TOPIC=%%T
    set TNAME=%%~nxT
    echo   [SNS] Topic: !TOPIC!
    aws sns get-topic-attributes %PROF% --topic-arn "!TOPIC!" --output json > "%OUT%\sns_!TNAME!_attrs.json" 2>nul
    aws sns list-subscriptions-by-topic %PROF% --topic-arn "!TOPIC!" --output json > "%OUT%\sns_!TNAME!_subscriptions.json" 2>nul
    aws sns list-tags-for-resource %PROF% --resource-arn "!TOPIC!" --output json > "%OUT%\sns_!TNAME!_tags.json" 2>nul
)

REM -- SQS -----------------------------------------------------------------------
echo [SQS] Fetching queues...
aws sqs list-queues %PROF% --output json > %OUT%\sqs_queues.json
echo [SQS] Saved: %OUT%\sqs_queues.json

aws sqs list-queues %PROF% --output json > %TEMP%\_sqs_raw.json
python -c "import json,sys; [print(u) for u in json.load(open(sys.argv[1])).get('QueueUrls',[])]" %TEMP%\_sqs_raw.json > %TEMP%\_sqs_urls.txt

for /f "usebackq tokens=*" %%Q in ("%TEMP%\_sqs_urls.txt") do (
    set QURL=%%Q
    set QNAME=%%~nxQ
    echo   [SQS] Queue: !QNAME!
    aws sqs get-queue-attributes %PROF% --queue-url "!QURL!" --attribute-names All --output json > "%OUT%\sqs_!QNAME!_attrs.json" 2>nul
    aws sqs list-queue-tags %PROF% --queue-url "!QURL!" --output json > "%OUT%\sqs_!QNAME!_tags.json" 2>nul
)

echo.
echo [MSG] Done. Review files in %OUT%\
endlocal
exit /b 0
