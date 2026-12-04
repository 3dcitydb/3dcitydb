-- dbms-cloud-sys-setup.sql
-- Run as SYS (sqlplus / as sysdba), starting in CDB$ROOT.
-- Performs all SYS-level setup for DBMS_CLOUD and Select AI.
--
-- Required SQL*Plus defines:
--   SSL_WALLET_DIR (e.g. /opt/oracle/oradata/wallets/ssl)
--   CLOUD_OWNER    (e.g. C##CLOUD$SERVICE)
--   PDB_NAME       (e.g. FREEPDB1)
--   DB_USER        (e.g. CITYDB)

WHENEVER SQLERROR EXIT FAILURE
WHENEVER OSERROR EXIT FAILURE

SET VERIFY OFF

-- ============================================================
-- Safety check: must be executed in CDB$ROOT as SYS
-- ============================================================
DECLARE
  v_con_name VARCHAR2(128);
BEGIN
  v_con_name := SYS_CONTEXT('USERENV','CON_NAME');
  IF v_con_name <> 'CDB$ROOT' THEN
    RAISE_APPLICATION_ERROR(
      -20001,
      'This script must be run in CDB$ROOT as SYS. Current container = ' || v_con_name
    );
  END IF;
END;
/

-- ============================================================
-- 1. Network ACL for CLOUD_OWNER and SSL_WALLET (CDB$ROOT)
-- ============================================================

-- Allow HTTPS (port 443) to all hosts
BEGIN
  DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE(
    host        => '*',
    lower_port  => 443,
    upper_port  => 443,
    ace         => xs$ace_type(
      privilege_list => xs$name_list('http', 'http_proxy'),
      principal_name => UPPER('&CLOUD_OWNER'),
      principal_type => xs_acl.ptype_db
    )
  );
END;
/

-- Set SSL_WALLET database property (required by DBMS_CLOUD / DBMS_CLOUD_AI)
-- Must be executed in CDB$ROOT (ALTER DATABASE PROPERTY is not allowed in PDBs)
ALTER DATABASE PROPERTY SET SSL_WALLET = '&SSL_WALLET_DIR';

-- ============================================================
-- 2. PDB-specific grants (switch to target PDB)
-- ============================================================

ALTER SESSION SET CONTAINER = &PDB_NAME;

-- Grant DBMS_CLOUD privileges to the application user
GRANT EXECUTE ON DBMS_CLOUD    TO &DB_USER;
GRANT EXECUTE ON DBMS_CLOUD_AI TO &DB_USER;

-- Allow HTTPS (port 443) to all hosts for the application user, so that
-- it can call the endpoint of any AI provider
BEGIN
  DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE(
    host        => '*',
    lower_port  => 443,
    upper_port  => 443,
    ace         => xs$ace_type(
      privilege_list => xs$name_list('http'),
      principal_name => UPPER('&DB_USER'),
      principal_type => xs_acl.ptype_db
    )
  );
END;
/

PROMPT DBMS_CLOUD grants to &DB_USER completed.

PROMPT SYS setup completed successfully.
