@echo off
cd /d "%~dp0\.."
REM ============================================================
REM  05_ingest_rds.bat  -  Ingest RDS Instances, Clusters,
REM                         Subnet Groups, Parameter Groups,
REM                         Option Groups, Snapshots
REM ============================================================
setlocal EnableDelayedExpansion

if "%AWS_DEFAULT_REGION%"=="" set AWS_DEFAULT_REGION=us-east-1
if "%AWS_PROFILE%"=="" set AWS_PROFILE=default
set PROF=--profile %AWS_PROFILE%
set OUT=imported\%AWS_PROFILE%\%AWS_DEFAULT_REGION%\rds

echo [RDS] Profile: %AWS_PROFILE%

echo [RDS] Fetching DB Instances...
aws rds describe-db-instances %PROF% --query "DBInstances[*].{id:DBInstanceIdentifier,class:DBInstanceClass,engine:Engine,engineVersion:EngineVersion,status:DBInstanceStatus,endpoint:Endpoint.Address,port:Endpoint.Port,vpc:DBSubnetGroup.VpcId,multiAZ:MultiAZ,storage:AllocatedStorage,encrypted:StorageEncrypted}" --output json > %OUT%\instances.json
echo [RDS] Saved: %OUT%\instances.json

echo [RDS] Fetching Aurora Clusters...
aws rds describe-db-clusters %PROF% --query "DBClusters[*].{id:DBClusterIdentifier,engine:Engine,engineVersion:EngineVersion,status:Status,endpoint:Endpoint,port:Port,members:DBClusterMembers[*].DBInstanceIdentifier}" --output json > %OUT%\clusters.json
echo [RDS] Saved: %OUT%\clusters.json

echo [RDS] Fetching DB Subnet Groups...
aws rds describe-db-subnet-groups %PROF% --query "DBSubnetGroups[*].{name:DBSubnetGroupName,description:DBSubnetGroupDescription,vpc:VpcId,subnets:Subnets[*].SubnetIdentifier}" --output json > %OUT%\subnet_groups.json
echo [RDS] Saved: %OUT%\subnet_groups.json

REM -- Filter out default parameter groups using Python to avoid backtick/! escaping issues in batch
echo [RDS] Fetching DB Parameter Groups (custom)...
aws rds describe-db-parameter-groups %PROF% --output json > %TEMP%\_rds_pg_raw.json
python -c "import json,sys; data=json.load(open(sys.argv[1])); result=[g for g in data['DBParameterGroups'] if not g['DBParameterGroupName'].startswith('default')]; print(json.dumps(result, indent=2))" %TEMP%\_rds_pg_raw.json > %OUT%\parameter_groups.json
echo [RDS] Saved: %OUT%\parameter_groups.json

REM -- Filter out default/AWS-managed option groups using Python for the same reason
echo [RDS] Fetching DB Option Groups (custom)...
aws rds describe-option-groups %PROF% --output json > %TEMP%\_rds_og_raw.json
python -c "import json,sys; data=json.load(open(sys.argv[1])); result=[g for g in data['OptionGroupsList'] if not g['OptionGroupName'].startswith('default:')]; print(json.dumps(result, indent=2))" %TEMP%\_rds_og_raw.json > %OUT%\option_groups.json
echo [RDS] Saved: %OUT%\option_groups.json

echo [RDS] Fetching DB Snapshots (manual)...
aws rds describe-db-snapshots %PROF% --snapshot-type manual --query "DBSnapshots[*].{id:DBSnapshotIdentifier,instance:DBInstanceIdentifier,engine:Engine,status:Status,created:SnapshotCreateTime}" --output json > %OUT%\snapshots.json
echo [RDS] Saved: %OUT%\snapshots.json

echo [RDS] Fetching RDS Proxy resources...
aws rds describe-db-proxies %PROF% --query "DBProxies[*].{name:DBProxyName,arn:DBProxyArn,status:Status,endpoint:Endpoint,vpc:VpcId}" --output json > %OUT%\proxies.json 2>nul
echo [RDS] Saved: %OUT%\proxies.json

echo.
echo [RDS] Done. Review files in %OUT%\
endlocal
exit /b 0
