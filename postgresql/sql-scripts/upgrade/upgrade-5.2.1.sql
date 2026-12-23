SET client_min_messages TO NOTICE;

\echo 'Upgrading 3DCityDB schemas to version 5.2.1 ...'
\echo

DO $$
DECLARE
  schema_name text;
BEGIN
  FOR schema_name IN
    SELECT nspname FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relname = 'database_srs' AND c.relkind = 'r'
  LOOP
    EXECUTE format('set search_path to %I, citydb_pkg, public', schema_name);
    RAISE NOTICE 'Upgrading schema "%" ...', schema_name;

    RAISE NOTICE 'Updating table "datatype" ...';
    UPDATE datatype
    SET SCHEMA = '{"identifier":"core:QualifiedArea","description":"QualifiedArea is an application-dependent measure of the area of a space or of a thematic surface.","table":"property","value":{"property":0},"properties":[{"name":"area","namespace":"http://3dcitydb.org/3dcitydb/core/5.0","description":"Specifies the value of the QualifiedArea.","type":"core:Measure","minOccurs":1,"maxOccurs":1,"join":{"table":"property","fromColumn":"id","toColumn":"parent_id"}},{"name":"typeOfArea","namespace":"http://3dcitydb.org/3dcitydb/core/5.0","description":"Indicates the specific type of the QualifiedArea.","type":"core:Code","minOccurs":1,"maxOccurs":1,"join":{"table":"property","fromColumn":"id","toColumn":"parent_id"}}]}'
    WHERE ID = 20;

    UPDATE datatype
    SET SCHEMA = '{"identifier":"core:QualifiedVolume","description":"QualifiedVolume is an application-dependent measure of the volume of a space.","table":"property","value":{"property":0},"properties":[{"name":"volume","namespace":"http://3dcitydb.org/3dcitydb/core/5.0","description":"Specifies the value of the QualifiedVolume.","type":"core:Measure","minOccurs":1,"maxOccurs":1,"join":{"table":"property","fromColumn":"id","toColumn":"parent_id"}},{"name":"typeOfVolume","namespace":"http://3dcitydb.org/3dcitydb/core/5.0","description":"Indicates the specific type of the QualifiedVolume.","type":"core:Code","minOccurs":1,"maxOccurs":1,"join":{"table":"property","fromColumn":"id","toColumn":"parent_id"}}]}'
    WHERE ID = 21;
  END LOOP;
END
$$;
