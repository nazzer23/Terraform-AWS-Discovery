@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  10_ingest_eks.bat  -  Ingest EKS Clusters, Node Groups,
REM                         Fargate Profiles, Add-ons
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\eks

echo [EKS] Profile: %AWS_PROFILE%

echo [EKS] Fetching cluster list...
aws eks list-clusters %PROF% --output json > %TEMP%\_eks_raw.json
python -c "import json,sys; [print(c) for c in json.load(open(sys.argv[1])).get('clusters',[])]" %TEMP%\_eks_raw.json > %TEMP%\_eks_clusters.txt

for /f "usebackq tokens=*" %%C in ("%TEMP%\_eks_clusters.txt") do (
    set CLUSTER=%%C
    echo   [EKS] Cluster: !CLUSTER!

    aws eks describe-cluster %PROF% --name "!CLUSTER!" --output json > "%OUT%\cluster_!CLUSTER!_detail.json" 2>nul

    aws eks list-nodegroups %PROF% --cluster-name "!CLUSTER!" --output json > %TEMP%\_eks_ng_raw.json 2>nul
    python -c "import json,sys; [print(n) for n in json.load(open(sys.argv[1])).get('nodegroups',[])]" %TEMP%\_eks_ng_raw.json > %TEMP%\_eks_ng_list.txt 2>nul

    for /f "usebackq tokens=*" %%N in ("%TEMP%\_eks_ng_list.txt") do (
        set NG=%%N
        echo     [EKS] Node group: !NG!
        aws eks describe-nodegroup %PROF% --cluster-name "!CLUSTER!" --nodegroup-name "!NG!" --output json > "%OUT%\nodegroup_!CLUSTER!_!NG!_detail.json" 2>nul
    )

    aws eks list-fargate-profiles %PROF% --cluster-name "!CLUSTER!" --output json > %TEMP%\_eks_fp_raw.json 2>nul
    python -c "import json,sys; [print(p) for p in json.load(open(sys.argv[1])).get('fargateProfileNames',[])]" %TEMP%\_eks_fp_raw.json > %TEMP%\_eks_fp_list.txt 2>nul

    for /f "usebackq tokens=*" %%F in ("%TEMP%\_eks_fp_list.txt") do (
        set FP=%%F
        aws eks describe-fargate-profile %PROF% --cluster-name "!CLUSTER!" --fargate-profile-name "!FP!" --output json > "%OUT%\fargate_!CLUSTER!_!FP!_detail.json" 2>nul
    )

    aws eks list-addons %PROF% --cluster-name "!CLUSTER!" --output json > %TEMP%\_eks_addon_raw.json 2>nul
    python -c "import json,sys; [print(a) for a in json.load(open(sys.argv[1])).get('addons',[])]" %TEMP%\_eks_addon_raw.json > %TEMP%\_eks_addon_list.txt 2>nul

    for /f "usebackq tokens=*" %%A in ("%TEMP%\_eks_addon_list.txt") do (
        set ADDON=%%A
        aws eks describe-addon %PROF% --cluster-name "!CLUSTER!" --addon-name "!ADDON!" --output json > "%OUT%\addon_!CLUSTER!_!ADDON!_detail.json" 2>nul
    )
)

echo.
echo [EKS] Done. Review files in %OUT%\
endlocal
exit /b 0
