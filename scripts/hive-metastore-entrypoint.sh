#!/bin/bash
set -euo pipefail

hadoop fs -mkdir -p /tmp
hadoop fs -mkdir -p /user/hive/warehouse
hadoop fs -chmod g+w /tmp
hadoop fs -chmod g+w /user/hive/warehouse

# Initialize schema only when it is missing
if ! schematool -dbType postgres -info >/tmp/hive-schema.info 2>&1; then
  schematool -dbType postgres -initSchema
fi

exec /opt/hive/bin/hive --service metastore
