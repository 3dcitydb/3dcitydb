/*****************************************************************
 * CONTENT: PL/SQL Package CITYDB_UTIL
 *
 * Utility methods for working with the 3DCityDB
 *****************************************************************/
 
-- Package declaration
CREATE OR REPLACE PACKAGE citydb_util
AUTHID DEFINER
AS
  FUNCTION citydb_version RETURN version_tab;
  FUNCTION db_metadata RETURN db_info_tab;
  FUNCTION database_size RETURN NUMBER;
  FUNCTION table_sizes RETURN table_size_tab;
  FUNCTION get_seq_values (p_seq_name IN VARCHAR2, p_seq_count IN INTEGER) RETURN number_tab;
END citydb_util;
/

-- Package body definition
CREATE OR REPLACE PACKAGE BODY citydb_util
AS

  /*****************************************************************
  * Function CITYDB_VERSION
  *
  * Return value:
  *   - version_tab => 3DCityDB version as table with columns
  *       version, major_version, minor_version, minor_revision
  ******************************************************************/
  FUNCTION citydb_version
  RETURN version_tab
  IS
  BEGIN
    RETURN version_tab(version(
      '@versionString@',
      @majorVersion@,
      @minorVersion@,
      @minorRevision@
    ));
  END citydb_version;

  /*****************************************************************
  * Function DB_METADATA
  *
  * Return value:
  *   - db_info_tab => 3DCityDB metadata information as table with columns
  *       srid, srs_name
  *       coord_ref_sys_name, coord_ref_sys_kind, wktext
  ******************************************************************/
  FUNCTION db_metadata
  RETURN db_info_tab
  IS
    v_metadata db_info_tab;
  BEGIN
    SELECT
      db_info(
        d.srid,
        d.srs_name,
        crs.coord_ref_sys_name,
        crs.coord_ref_sys_kind,
        crs.wktext
      )
    BULK COLLECT INTO v_metadata
    FROM
      database_srs d,
      TABLE(citydb_srs.get_coord_ref_sys_info(d.srid)) crs
    FETCH FIRST 1 ROWS ONLY;
    
    RETURN v_metadata;
  END db_metadata;

  /*****************************************************************
  * Function DATABASE_SIZE
  *
  * Return value:
  *   - NUMBER => Total size in bytes of all segments owned by the
  *       package owner.
  ******************************************************************/
  FUNCTION database_size
  RETURN NUMBER
  IS
    v_size NUMBER;
  BEGIN
    SELECT NVL(SUM(bytes), 0) INTO v_size FROM user_segments;
    RETURN v_size;
  END database_size;

  /*****************************************************************
  * Function TABLE_SIZES
  *
  * Return value:
  *   - table_size_tab => Total size in bytes of each table of the package
  *       owner's schema as table with columns table_name, size_bytes.
  *       The size includes the indexes, LOBs and spatial index tables.
  ******************************************************************/
  FUNCTION table_sizes
  RETURN table_size_tab
  IS
    v_sizes table_size_tab;
  BEGIN
    WITH segment_owner AS (
      SELECT table_name AS segment_name, table_name FROM user_tables
      UNION
      SELECT index_name, table_name FROM user_indexes
      UNION
      SELECT segment_name, table_name FROM user_lobs
    ),
    spatial_index AS (
      SELECT m.sdo_index_table, i.table_name
      FROM user_sdo_index_metadata m
      JOIN user_indexes i ON i.index_name = m.sdo_index_name
    )
    SELECT
      table_size(
        lower(t.table_name),
        NVL(SUM(s.bytes), 0)
      )
    BULK COLLECT INTO v_sizes
    FROM
      user_tables t
      LEFT JOIN (
        SELECT COALESCE(x.table_name, o.table_name) AS table_name, s.bytes
        FROM user_segments s
        JOIN segment_owner o ON o.segment_name = s.segment_name
        LEFT JOIN spatial_index x ON x.sdo_index_table = o.table_name
      ) s ON s.table_name = t.table_name
    WHERE
      t.table_name NOT IN (SELECT sdo_index_table FROM user_sdo_index_metadata)
    GROUP BY
      t.table_name;

    RETURN v_sizes;
  END table_sizes;

  /*****************************************************************
  * Function GET_SEQ_VALUES
  *
  * Parameters:
  *   - p_seq_name => Name of the sequence (unqualified, resolved in the package owner's schema)
  *   - p_seq_count => Number of values to be queried from the sequence
  *
  * Return value:
  *   - number_tab => List of sequence values from given sequence
  ******************************************************************/
  FUNCTION get_seq_values (
    p_seq_name IN VARCHAR2,
    p_seq_count IN INTEGER
  )
  RETURN number_tab
  IS
    v_seq_name VARCHAR2(128);
    v_values number_tab;
  BEGIN
    IF p_seq_count IS NULL OR p_seq_count < 1 THEN
      RETURN number_tab();
    END IF;
  
    v_seq_name := DBMS_ASSERT.simple_sql_name(upper(p_seq_name));
    
    EXECUTE IMMEDIATE
      'SELECT ' || v_seq_name || '.NEXTVAL ' ||
      'FROM dual ' ||
      'CONNECT BY LEVEL <= :1'
    BULK COLLECT INTO v_values
    USING p_seq_count;
    
    RETURN v_values;
  END get_seq_values;

END citydb_util;
/