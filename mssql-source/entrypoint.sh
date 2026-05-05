#!/bin/bash
set -e

# Find sqlcmd binary (path differs between mssql-tools versions)
if [ -f "/opt/mssql-tools18/bin/sqlcmd" ]; then
    SQLCMD="/opt/mssql-tools18/bin/sqlcmd"
    SQLCMD_FLAGS="-C"   # trust server certificate (mssql-tools18 requires explicit trust)
elif [ -f "/opt/mssql-tools/bin/sqlcmd" ]; then
    SQLCMD="/opt/mssql-tools/bin/sqlcmd"
    SQLCMD_FLAGS=""
else
    echo "ERROR: sqlcmd not found"
    exit 1
fi

echo "[source] Starting SQL Server..."
/opt/mssql/bin/sqlservr &
SQL_PID=$!

# Wait for SQL Server to accept connections (max ~3 minutes)
READY=0
for i in $(seq 1 36); do
    echo "[source] Waiting for SQL Server... ($i/36)"
    if $SQLCMD -S localhost -U sa -P "${SA_PASSWORD}" -Q "SELECT 1" $SQLCMD_FLAGS -l 5 > /dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 5
done

if [ $READY -eq 0 ]; then
    echo "[source] ERROR: SQL Server did not start within timeout"
    kill $SQL_PID 2>/dev/null
    exit 1
fi

echo "[source] SQL Server ready. Running init script..."
$SQLCMD -S localhost -U sa -P "${SA_PASSWORD}" -i /init.sql $SQLCMD_FLAGS -l 60

echo "[source] Initialization complete."
wait $SQL_PID
