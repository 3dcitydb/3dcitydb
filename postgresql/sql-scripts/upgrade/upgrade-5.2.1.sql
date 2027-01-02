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

    RAISE NOTICE 'Updating table "objectclass" ...';
    UPDATE objectclass
    SET SCHEMA = '{"identifier":"grp:CityObjectGroup","description":"A CityObjectGroup represents an application-specific aggregation of city objects according to some user-defined criteria. Examples for groups are the buildings in a specific region, the result of a query, or objects put together for visualization purposes. Each member of a group may be qualified by a role name, reflecting the role each city object plays in the context of the group.","table":"feature","properties":[{"name":"class","namespace":"http://3dcitydb.org/3dcitydb/cityobjectgroup/5.0","description":"Indicates the specific type of the CityObjectGroup.","type":"core:Code","maxOccurs":1},{"name":"function","namespace":"http://3dcitydb.org/3dcitydb/cityobjectgroup/5.0","description":"Specifies the intended purposes of the CityObjectGroup.","type":"core:Code"},{"name":"usage","namespace":"http://3dcitydb.org/3dcitydb/cityobjectgroup/5.0","description":"Specifies the actual usages of the CityObjectGroup.","type":"core:Code"},{"name":"groupMember","namespace":"http://3dcitydb.org/3dcitydb/cityobjectgroup/5.0","description":"Relates to the city objects that are part of the CityObjectGroup and indicates their role.","type":"grp:Role"},{"name":"parent","namespace":"http://3dcitydb.org/3dcitydb/cityobjectgroup/5.0","description":"Relates to a city object to which the CityObjectGroup belongs.","type":"core:FeatureProperty","target":"core:AbstractCityObject","relationType":"relates","maxOccurs":1},{"name":"geometry","namespace":"http://3dcitydb.org/3dcitydb/deprecated/5.0","description":"Relates to a 3D geometry that represents the CityObjectGroup. Deprecated since CityGML 3.0.","type":"core:GeometryProperty","target":"core:AbstractGeometry","maxOccurs":1}]}'
    WHERE ID = 1200;
  END LOOP;
END
$$;
