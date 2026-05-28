@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  19_ingest_waf.bat  -  Ingest WAFv2 Web ACLs and IP Sets
REM
REM  NOTE: CloudFront-scoped WAF is a global resource that must
REM        be queried from us-east-1 regardless of the active
REM        region. The CLOUDFRONT scope query always targets
REM        us-east-1; the REGIONAL scope uses AWS_DEFAULT_REGION.
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\waf

echo [WAF] Profile: %AWS_PROFILE%

REM -- Regional Web ACLs -------------------------------------------------------
echo [WAF] Fetching regional Web ACLs...
aws wafv2 list-web-acls %PROF% --scope REGIONAL --query "WebACLs[*].{name:Name,id:Id,arn:ARN,description:Description}" --output json > %OUT%\web_acls_regional.json
echo [WAF] Saved: %OUT%\web_acls_regional.json

echo [WAF] Fetching regional Web ACL details...
python -c "import json,sys; [print(a['name']+'|'+a['id']) for a in json.load(open(sys.argv[1])) if a.get('id')]" %OUT%\web_acls_regional.json > %TEMP%\_waf_regional_acls.txt
for /f "usebackq tokens=1,2 delims=|" %%N in ("%TEMP%\_waf_regional_acls.txt") do (
    echo   [WAF] ACL: %%N
    aws wafv2 get-web-acl %PROF% --name "%%N" --scope REGIONAL --id "%%O" --output json > "%OUT%\acl_%%O_regional_detail.json" 2>nul
)

REM -- CloudFront Web ACLs (always us-east-1) ----------------------------------
echo [WAF] Fetching CloudFront Web ACLs ^(us-east-1^)...
aws wafv2 list-web-acls %PROF% --scope CLOUDFRONT --region us-east-1 --query "WebACLs[*].{name:Name,id:Id,arn:ARN,description:Description}" --output json > %OUT%\web_acls_cloudfront.json 2>nul
echo [WAF] Saved: %OUT%\web_acls_cloudfront.json

python -c "import json,sys; [print(a['name']+'|'+a['id']) for a in json.load(open(sys.argv[1])) if a.get('id')]" %OUT%\web_acls_cloudfront.json > %TEMP%\_waf_cf_acls.txt 2>nul
for /f "usebackq tokens=1,2 delims=|" %%N in ("%TEMP%\_waf_cf_acls.txt") do (
    echo   [WAF] CloudFront ACL: %%N
    aws wafv2 get-web-acl %PROF% --name "%%N" --scope CLOUDFRONT --id "%%O" --region us-east-1 --output json > "%OUT%\acl_%%O_cloudfront_detail.json" 2>nul
)

REM -- Regional IP Sets --------------------------------------------------------
echo [WAF] Fetching regional IP sets...
aws wafv2 list-ip-sets %PROF% --scope REGIONAL --query "IPSets[*].{name:Name,id:Id,arn:ARN,description:Description}" --output json > %OUT%\ip_sets_regional.json
echo [WAF] Saved: %OUT%\ip_sets_regional.json

echo [WAF] Fetching regional IP set details...
python -c "import json,sys; [print(s['name']+'|'+s['id']) for s in json.load(open(sys.argv[1])) if s.get('id')]" %OUT%\ip_sets_regional.json > %TEMP%\_waf_ip_sets.txt
for /f "usebackq tokens=1,2 delims=|" %%N in ("%TEMP%\_waf_ip_sets.txt") do (
    echo   [WAF] IP set: %%N
    aws wafv2 get-ip-set %PROF% --name "%%N" --scope REGIONAL --id "%%O" --output json > "%OUT%\ipset_%%O_regional_detail.json" 2>nul
)

echo.
echo [WAF] Done. Review files in %OUT%\
endlocal
exit /b 0
