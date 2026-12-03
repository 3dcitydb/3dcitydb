#!/usr/bin/env bash
# Install the DBMS_CLOUD family packages (including DBMS_CLOUD_AI) and grant
# them to the 3DCityDB user, so that Select AI can be used with own profiles
# This script is called from 3dcitydb-initdb.sh when ENABLE_DBMS_CLOUD=true
# ---------------------------------------------------------------------------

# Env vars (inherited from 3dcitydb-initdb.sh)
: "${ORACLE_PDB:=FREEPDB1}"
: "${DB_USER:=citydb}"

ORACLE_HOME=${ORACLE_HOME:-/opt/oracle/product/26ai/dbhomeFree}
CLOUD_ADMIN_DIR="$ORACLE_HOME/rdbms/admin"
CATCON_PL="$CLOUD_ADMIN_DIR/catcon.pl"

# The SSL wallet is kept below oradata, so that it is persisted together with the database
SSL_WALLET_DIR="${SSL_WALLET_DIR:-/opt/oracle/oradata/wallets/ssl}"
SSL_WALLET_PWD="${SSL_WALLET_PWD:-WalletPass123}"
CLOUD_OWNER="${CLOUD_OWNER:-C##CLOUD\$SERVICE}"

DBMS_CLOUD_CERTS_URL="${DBMS_CLOUD_CERTS_URL:-https://objectstorage.us-phoenix-1.oraclecloud.com/p/KB63IAuDCGhz_azOVQ07Qa_mxL3bGrFh1dtsltreRJPbmb-VwsH2aQ4Pur2ADBMA/n/adwcdemo/b/CERTS/o/dbc_certs.tar}"

# The DBMS_CLOUD installation scripts are not part of every base image (e.g., lite images)
if [ ! -f "$CATCON_PL" ] || [ ! -f "$CLOUD_ADMIN_DIR/dbms_cloud_install.sql" ]; then
  echo
  echo "[DBMS_CLOUD] The DBMS_CLOUD installation scripts are missing in $CLOUD_ADMIN_DIR."
  echo "[DBMS_CLOUD] ENABLE_DBMS_CLOUD is not supported for this base image (e.g., lite images)."
  return 1
fi

# --- Step 1: Create C##CLOUD$SERVICE schema (catclouduser.sql) ---------------
echo
echo "[DBMS_CLOUD] Running catclouduser.sql (create C##CLOUD\$SERVICE) ..."
"$ORACLE_HOME/perl/bin/perl" "$CATCON_PL" \
  -u "sys/${ORACLE_PWD} as sysdba" \
  --force_pdb_mode "READ WRITE" \
  -b catclouduser \
  -d "$CLOUD_ADMIN_DIR" \
  -l /tmp \
  catclouduser.sql
if [ $? -ne 0 ]; then
  echo "[DBMS_CLOUD] Failed to run catclouduser.sql."
  return 1
fi

# --- Step 2: Install DBMS_CLOUD package family (dbms_cloud_install.sql) ------
echo
echo "[DBMS_CLOUD] Running dbms_cloud_install.sql (install DBMS_CLOUD family) ..."
"$ORACLE_HOME/perl/bin/perl" "$CATCON_PL" \
  -u "sys/${ORACLE_PWD} as sysdba" \
  --force_pdb_mode "READ WRITE" \
  -b dbms_cloud_install \
  -d "$CLOUD_ADMIN_DIR" \
  -l /tmp \
  dbms_cloud_install.sql
if [ $? -ne 0 ]; then
  echo "[DBMS_CLOUD] Failed to run dbms_cloud_install.sql."
  return 1
fi

echo "[DBMS_CLOUD] catcon.pl completed."

# --- Step 3: SSL wallet / cert config ----------------------------------------
echo
echo "Ensuring SSL wallet exists at $SSL_WALLET_DIR ..."

mkdir -p "$SSL_WALLET_DIR"

if [ ! -f "$SSL_WALLET_DIR/ewallet.p12" ] && [ ! -f "$SSL_WALLET_DIR/cwallet.sso" ]; then
  ( cd "$SSL_WALLET_DIR" && orapki wallet create -wallet . -pwd "$SSL_WALLET_PWD" -auto_login )
  if [ $? -ne 0 ]; then
    echo "Failed to create SSL wallet at $SSL_WALLET_DIR."
    return 1
  fi
fi

# Download + unpack cert bundle (idempotent)
CERT_TMP="/tmp/dbc_certs"
mkdir -p "$CERT_TMP"

if [ ! -f "$CERT_TMP/.downloaded" ]; then
  echo "Downloading DBMS_CLOUD certificates bundle ..."
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$DBMS_CLOUD_CERTS_URL" -o /tmp/dbc_certs.tar
  elif command -v wget >/dev/null 2>&1; then
    wget -qO /tmp/dbc_certs.tar "$DBMS_CLOUD_CERTS_URL"
  else
    echo "Neither curl nor wget is available; cannot download certificates." >&2
    return 1
  fi
  if [ $? -ne 0 ] || ! tar -xf /tmp/dbc_certs.tar -C "$CERT_TMP"; then
    echo "Failed to download or unpack the DBMS_CLOUD certificates bundle." >&2
    return 1
  fi
  touch "$CERT_TMP/.downloaded"
fi

# Import certs (ignore duplicates)
echo "Importing trusted certificates into wallet ..."
shopt -s nullglob
for cert in "$CERT_TMP"/*.{cer,crt,pem} "$CERT_TMP"/*.der; do
  orapki wallet add -wallet "$SSL_WALLET_DIR" -trusted_cert -cert "$cert" -pwd "$SSL_WALLET_PWD" >/dev/null 2>&1 || true
done
shopt -u nullglob

echo "Wallet ready."

# --- Step 4: SYS setup (ACLs, privileges, PDB grants) -----------------------
echo
echo "[DBMS_CLOUD] Running SYS setup (ACLs, privileges) ..."

sqlplus -S -L / as sysdba <<SQL
WHENEVER SQLERROR EXIT FAILURE
WHENEVER OSERROR EXIT FAILURE

ALTER SESSION SET CONTAINER = CDB\$ROOT;

DEFINE SSL_WALLET_DIR='${SSL_WALLET_DIR}'
DEFINE CLOUD_OWNER='${CLOUD_OWNER}'
DEFINE PDB_NAME='${ORACLE_PDB}'
DEFINE DB_USER='${DB_USER}'

@/opt/oracle/3dcitydb-custom/dbms-cloud-sys-setup.sql
EXIT
SQL
if [ $? -ne 0 ]; then
  echo "[DBMS_CLOUD] SYS setup failed."
  return 1
fi

echo "[DBMS_CLOUD] SYS setup completed."

echo
echo "[DBMS_CLOUD] Setup completed. User '$DB_USER' can now use DBMS_CLOUD and DBMS_CLOUD_AI."
