-- check PostgreSQL version
\echo 'Checking PostgreSQL version ...'
\ir ../util/check-postgresql-version.sql

-- check PostGIS version
\echo 'Checking PostGIS version ...'
\ir ../util/check-postgis-version.sql

-- run the entire upgrade in a single transaction so that a failure leaves the
-- database unchanged. upgrade scripts must therefore not contain statements that
-- cannot run inside a transaction block (e.g., VACUUM, CREATE INDEX CONCURRENTLY).
BEGIN;

-- check upgrade to 5.1.0
SELECT CASE
  WHEN :current_major = 5 AND :current_minor < 1 THEN 'upgrade-5.1.0.sql'
  ELSE '../util/do-nothing.sql'
END AS do_action
\gset
\ir :do_action

-- check upgrade to 5.1.1
SELECT CASE
  WHEN :current_major = 5 AND (:current_minor < 1 OR (:current_minor = 1 AND :current_revision < 1)) THEN 'upgrade-5.1.1.sql'
  ELSE '../util/do-nothing.sql'
END AS do_action
\gset
\ir :do_action

-- check upgrade to 5.2.0
SELECT CASE
  WHEN :current_major = 5 AND :current_minor <= 1 THEN 'upgrade-5.2.0.sql'
  ELSE '../util/do-nothing.sql'
END AS do_action
\gset
\ir :do_action

-- check upgrade to 5.2.1
SELECT CASE
  WHEN :current_major = 5 AND (:current_minor < 2 OR (:current_minor = 2 AND :current_revision < 1)) THEN 'upgrade-5.2.1.sql'
  ELSE '../util/do-nothing.sql'
END AS do_action
\gset
\ir :do_action

\echo 'Upgrading schema "citydb_pkg" ...'

DO $$
DECLARE
  proname text;
BEGIN
  FOR proname IN
    SELECT oid::regprocedure
    FROM pg_proc
    WHERE pronamespace = 'citydb_pkg'::regnamespace
  LOOP
    EXECUTE format('DROP ROUTINE %s', proname);
  END LOOP;
END
$$;

\ir ../citydb-pkg/util.sql
\ir ../citydb-pkg/srs.sql
\ir ../citydb-pkg/envelope.sql
\ir ../citydb-pkg/delete.sql
\ir ../citydb-pkg/schema-mapping.sql

COMMIT;

-- get the new version
SELECT version AS new_version FROM citydb_pkg.citydb_version()
\gset

\echo
\echo '3DCityDB instance successfully upgraded to version ':new_version'.'