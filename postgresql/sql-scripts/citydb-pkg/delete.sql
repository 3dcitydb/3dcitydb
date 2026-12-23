/******************************************************************
* truncates all data tables
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.cleanup_schema() RETURNS SETOF void AS
$body$
DECLARE
  rec RECORD;
  schema_name TEXT;
BEGIN
  schema_name := citydb_pkg.get_current_schema();

  FOR rec IN
    SELECT table_name FROM information_schema.tables WHERE table_schema = schema_name
      AND table_name <> 'ade'
      AND table_name <> 'datatype'
      AND table_name <> 'database_srs'
      AND table_name <> 'codelist'
      AND table_name <> 'codelist_entry'
      AND table_name <> 'namespace'
      AND table_name <> 'objectclass'
  LOOP
    EXECUTE format('TRUNCATE TABLE %I.%I CASCADE', schema_name, rec.table_name);
  END LOOP;

  FOR rec IN
    SELECT sequence_name FROM information_schema.sequences WHERE sequence_schema = schema_name
      AND sequence_name <> 'ade_seq'
  LOOP
    EXECUTE format('ALTER SEQUENCE %I.%I RESTART', schema_name, rec.sequence_name);
  END LOOP;
END;
$body$
LANGUAGE plpgsql;

/******************************************************************
* truncates all data tables in the given schema
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.cleanup_schema(schema_name TEXT) RETURNS SETOF void AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  PERFORM citydb_pkg.cleanup_schema();
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from FEATURE table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_feature(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
  candidate_ids bigint[] := '{}';
  feature_property_ids bigint[] := '{}';
BEGIN
  PERFORM
    citydb_pkg.delete_property_row(array_agg(p.id))
  FROM
    property p,
    unnest($1) AS a(a_id)
  WHERE
    p.feature_id = a.a_id;

  SELECT
    array_agg(p.val_feature_id),
    array_agg(p.id)
  INTO
    candidate_ids,
    feature_property_ids
  FROM
    property p,
    unnest($1) AS a(a_id)
  WHERE
    p.val_feature_id = a.a_id;

  WITH delete_objects AS (
    DELETE FROM
      feature f
    USING
      unnest($1) AS a(a_id)
    WHERE
      f.id = a.a_id
    RETURNING
      id
  )
  SELECT
    array_agg(id)
  INTO
    deleted_ids
  FROM
    delete_objects;

  PERFORM citydb_pkg.delete_property(feature_property_ids);

  RETURN QUERY
    SELECT unnest(deleted_ids)
    UNION
    SELECT unnest(candidate_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from FEATURE table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_feature(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_feature($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from FEATURE table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_feature(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_feature(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from FEATURE table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_feature(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_feature(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete single row from PROPERTY table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property_row(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
  feature_ids bigint[] := '{}';
  geometry_ids bigint[] := '{}';
  implicit_geometry_ids bigint[] := '{}';
  appearance_ids bigint[] := '{}';
  address_ids bigint[] := '{}';
  orphan_feature_ids bigint[];
  kept_feature_ids bigint[];
BEGIN
  WITH property_ids AS (
    DELETE FROM
      property p
    USING
      unnest($1) AS a(a_id)
    WHERE
      p.id = a.a_id
    RETURNING
      p.id,
      p.val_feature_id,
      p.val_relation_type,
      p.val_geometry_id,
      p.val_implicitgeom_id,
      p.val_appearance_id,
      p.val_address_id
  )
  SELECT
    array_agg(id),
    array_agg(val_feature_id) FILTER (WHERE val_relation_type = 1),
    array_agg(val_geometry_id),
    array_agg(val_implicitgeom_id),
    array_agg(val_appearance_id),
    array_agg(val_address_id)
  INTO
    deleted_ids,
    feature_ids,
    geometry_ids,
    implicit_geometry_ids,
    appearance_ids,
    address_ids
  FROM
    property_ids;

  IF -1 = ALL(feature_ids) IS NOT NULL THEN
    SELECT
      array_agg(a.a_id) FILTER (WHERE NOT a.is_contained),
      array_agg(a.a_id) FILTER (WHERE a.is_contained)
    INTO
      orphan_feature_ids,
      kept_feature_ids
    FROM (
      SELECT
        c.a_id,
        EXISTS (
          SELECT 1
          FROM property p
          WHERE p.val_feature_id = c.a_id
            AND p.val_relation_type = 1
        ) AS is_contained
      FROM
        (SELECT DISTINCT unnest(feature_ids) AS a_id) c
    ) a;

    IF orphan_feature_ids IS NOT NULL THEN
      PERFORM citydb_pkg.delete_feature(orphan_feature_ids);
    END IF;

    -- a feature below a terminated feature is terminated itself, so subfeatures that are only kept
    -- because terminated features still contain them are terminated
    IF kept_feature_ids IS NOT NULL THEN
      PERFORM
        citydb_pkg.terminate_feature(array_agg(f.id))
      FROM
        unnest(kept_feature_ids) AS a(a_id)
      JOIN
        feature f
        ON f.id = a.a_id AND f.termination_date IS NULL
      WHERE NOT EXISTS (
        SELECT 1
        FROM property p
        JOIN feature pf ON pf.id = p.feature_id
        WHERE p.val_feature_id = a.a_id
          AND p.val_relation_type = 1
          AND pf.termination_date IS NULL
      )
      HAVING
        count(*) > 0;
    END IF;
  END IF;

  IF -1 = ALL(geometry_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_geometry_data(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(geometry_ids) AS a_id) a;
  END IF;

  IF -1 = ALL(implicit_geometry_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_implicit_geometry(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(implicit_geometry_ids) AS a_id) a
    LEFT JOIN
      property p
      ON p.val_implicitgeom_id = a.a_id
    WHERE p.val_implicitgeom_id IS NULL;
  END IF;

  IF -1 = ALL(appearance_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_appearance(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(appearance_ids) AS a_id) a;
  END IF;

  IF -1 = ALL(address_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_address(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(address_ids) AS a_id) a
    LEFT JOIN
      property p
      ON p.val_address_id = a.a_id
    WHERE p.val_address_id IS NULL;
  END IF;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from PROPERTY table based on an id array with cycle tracking
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property_internal(
  pid_array BIGINT[],
  visited_ids BIGINT[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  cascade_delete_ids bigint[] := '{}';
  property_ids bigint[] := '{}';
  current_ids bigint[];
BEGIN
  current_ids := visited_ids || pid_array;

  -- only for feature references, whose val_feature_id is already null if the feature was deleted
  -- parents are looked up by index per property to avoid scanning the property table
  WITH parent_refs AS (
    SELECT
      c.id, citydb_pkg.delete_property_internal(ARRAY[p.id], current_ids)
    FROM
      property c
    INNER JOIN unnest($1) AS a(a_id) ON c.id = a.a_id AND c.val_relation_type IS NOT NULL
    CROSS JOIN LATERAL (
      SELECT
        p.id
      FROM
        property p
      WHERE
        p.id = c.parent_id
        AND p.name IS NOT DISTINCT FROM c.name
        AND p.namespace_id IS NOT DISTINCT FROM c.namespace_id
        AND NOT (p.id = ANY(current_ids))
      OFFSET 0
    ) p
  )
  SELECT
    array_agg(id)
  INTO
    cascade_delete_ids
  FROM
    parent_refs;

  WITH RECURSIVE child_refs AS (
    SELECT
      p.id
    FROM
      property p,
      unnest($1) AS a(a_id)
    WHERE
      p.id = a.a_id
    UNION
    SELECT
      p.id
    FROM
      child_refs c
    CROSS JOIN LATERAL (
      SELECT
        p.id
      FROM
        property p
      WHERE
        p.parent_id = c.id
      OFFSET 0
    ) p
  )
  SELECT
    array_agg(id)
  INTO
    property_ids
  FROM
    child_refs;

  RETURN QUERY
    SELECT citydb_pkg.delete_property_row(property_ids)
    INTERSECT
    SELECT unnest($1)
    UNION
    SELECT unnest(cascade_delete_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from PROPERTY table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
BEGIN
  RETURN QUERY
    SELECT citydb_pkg.delete_property_internal($1, '{}'::bigint[]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from PROPERTY table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_property($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from PROPERTY table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_property(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from PROPERTY table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_property(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_property(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from GEOMETRY_DATA table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_geometry_data(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
BEGIN
  WITH delete_objects AS (
    DELETE FROM
      geometry_data t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id
  )
  SELECT
    array_agg(id)
  INTO
    deleted_ids
  FROM
    delete_objects;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from GEOMETRY_DATA table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_geometry_data(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_geometry_data($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from GEOMETRY_DATA table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_geometry_data(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_geometry_data(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from GEOMETRY_DATA table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_geometry_data(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_geometry_data(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from IMPLICIT_GEOMETRY table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_implicit_geometry(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
  relative_geometry_ids bigint[] := '{}';
BEGIN
  PERFORM
    citydb_pkg.delete_appearance(array_agg(t.id))
  FROM
    appearance t,
    unnest($1) AS a(a_id)
  WHERE
    t.implicit_geometry_id = a.a_id;

  WITH delete_objects AS (
    DELETE FROM
      implicit_geometry t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id,
      relative_geometry_id
  )
  SELECT
    array_agg(id),
    array_agg(relative_geometry_id)
  INTO
    deleted_ids,
    relative_geometry_ids
  FROM
    delete_objects;

  IF -1 = ALL(relative_geometry_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_geometry_data(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(relative_geometry_ids) AS a_id) a;
  END IF;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from IMPLICIT_GEOMETRY table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_implicit_geometry(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_implicit_geometry($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from IMPLICIT_GEOMETRY table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_implicit_geometry(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_implicit_geometry(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from IMPLICIT_GEOMETRY table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_implicit_geometry(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_implicit_geometry(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from APPEARANCE table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_appearance(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
  surface_data_ids bigint[] := '{}';
BEGIN
  WITH surface_data_refs AS (
    DELETE FROM
      appear_to_surface_data t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.appearance_id = a.a_id
    RETURNING
      t.surface_data_id
  )
  SELECT
    array_agg(surface_data_id)
  INTO
    surface_data_ids
  FROM
    surface_data_refs;

  IF -1 = ALL(surface_data_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_surface_data(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(surface_data_ids) AS a_id) a
    LEFT JOIN
      appear_to_surface_data atsd
      ON atsd.surface_data_id  = a.a_id
    WHERE atsd.surface_data_id IS NULL;
  END IF;

  WITH delete_objects AS (
    DELETE FROM
      appearance t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id
  )
  SELECT
    array_agg(id)
  INTO
    deleted_ids
  FROM
    delete_objects;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from APPEARANCE table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_appearance(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_appearance($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from APPEARANCE table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_appearance(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_appearance(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from APPEARANCE table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_appearance(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_appearance(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from SURFACE_DATA table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_surface_data(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
  tex_image_ids bigint[] := '{}';
BEGIN
  WITH delete_objects AS (
    DELETE FROM
      surface_data t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id,
      tex_image_id
  )
  SELECT
    array_agg(id),
    array_agg(tex_image_id)
  INTO
    deleted_ids,
    tex_image_ids
  FROM
    delete_objects;

  IF -1 = ALL(tex_image_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.delete_tex_image(array_agg(a.a_id))
    FROM
      (SELECT DISTINCT unnest(tex_image_ids) AS a_id) a
    LEFT JOIN
      surface_data sd
      ON sd.tex_image_id = a.a_id
    WHERE sd.tex_image_id IS NULL;
  END IF;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from SURFACE_DATA table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_surface_data(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_surface_data($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from SURFACE_DATA table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_surface_data(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_surface_data(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from SURFACE_DATA table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_surface_data(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_surface_data(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from TEX_IMAGE table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_tex_image(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
BEGIN
  WITH delete_objects AS (
    DELETE FROM
      tex_image t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id
  )
  SELECT
    array_agg(id)
  INTO
    deleted_ids
  FROM
    delete_objects;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from TEX_IMAGE table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_tex_image(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_tex_image($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from TEX_IMAGE table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_tex_image(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_tex_image(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from TEX_IMAGE table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_tex_image(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_tex_image(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from ADDRESS table based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_address(pid_array bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  deleted_ids bigint[] := '{}';
BEGIN
  WITH delete_objects AS (
    DELETE FROM
      address t
    USING
      unnest($1) AS a(a_id)
    WHERE
      t.id = a.a_id
    RETURNING
      id
  )
  SELECT
    array_agg(id)
  INTO
    deleted_ids
  FROM
    delete_objects;

  RETURN QUERY
    SELECT unnest(deleted_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from ADDRESS table based on an id array and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_address(pid_array bigint[], schema_name TEXT) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.delete_address($1);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from ADDRESS table based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_address(pid bigint) RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.delete_address(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* delete from ADDRESS table based on an id and schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.delete_address(pid bigint, schema_name TEXT) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.delete_address(ARRAY[pid]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* terminate feature and its contained subfeatures based on an id
* array with cycle tracking
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.terminate_feature_internal(
  pid_array bigint[],
  metadata JSONB,
  visited_ids bigint[]) RETURNS SETOF BIGINT AS
$body$
DECLARE
  terminated_ids bigint[] := '{}';
  child_feature_ids bigint[] := '{}';
  current_ids bigint[];
BEGIN
  current_ids := visited_ids || pid_array;

  WITH terminated_objects AS (
    UPDATE
      feature f
    SET
      termination_date = COALESCE((metadata->>'termination_date')::timestamp with time zone, now()),
      last_modification_date = COALESCE((metadata->>'last_modification_date')::timestamp with time zone, now()),
      reason_for_update = COALESCE(metadata->>'reason_for_update', f.reason_for_update),
      updating_person = COALESCE(metadata->>'updating_person', USER),
      lineage = COALESCE(metadata->>'lineage', f.lineage)
    FROM
      unnest($1) AS a(a_id)
    WHERE
      f.id = a.a_id
      AND f.termination_date IS NULL
    RETURNING
      f.id
  )
  SELECT
    array_agg(id)
  INTO
    terminated_ids
  FROM
    terminated_objects;

  SELECT
    array_agg(val_feature_id)
  INTO
    child_feature_ids
  FROM
    unnest(terminated_ids) AS a(a_id)
  CROSS JOIN LATERAL (
    SELECT
      p.val_feature_id
    FROM
      property p
    WHERE
      p.feature_id = a.a_id
      AND p.val_relation_type = 1
    OFFSET 0
  ) p
  WHERE
    NOT (p.val_feature_id = ANY(current_ids));

  IF -1 = ALL(child_feature_ids) IS NOT NULL THEN
    PERFORM
      citydb_pkg.terminate_feature_internal(array_agg(a.a_id), metadata, current_ids)
    FROM
      (SELECT DISTINCT unnest(child_feature_ids) AS a_id) a
    WHERE NOT EXISTS
    (
      SELECT
        1
      FROM
        property p
      INNER JOIN
        feature f
        ON f.id = p.feature_id
      WHERE p.val_feature_id = a.a_id AND f.termination_date IS NULL AND p.val_relation_type = 1
    );
  END IF;

  RETURN QUERY
    SELECT unnest(terminated_ids);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* terminate feature based on an id array
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.terminate_feature(pid_array bigint[], metadata JSONB DEFAULT '{}') RETURNS SETOF BIGINT AS
$body$
BEGIN
  RETURN QUERY
    SELECT citydb_pkg.terminate_feature_internal($1, metadata, '{}'::bigint[]);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* terminate features based on an id array and schema name
* metadata has no default: with a default, a call with two arguments and the metadata as an untyped string literal
* would resolve to this function and take the metadata as schema name
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.terminate_feature(pid_array bigint[], schema_name TEXT, metadata JSONB) RETURNS SETOF BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN QUERY
    SELECT citydb_pkg.terminate_feature(pid_array, metadata);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* terminate a feature based on an id
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.terminate_feature(pid bigint, metadata JSONB DEFAULT '{}') RETURNS BIGINT AS
$body$
BEGIN
  RETURN citydb_pkg.terminate_feature(ARRAY[pid], metadata);
END;
$body$
LANGUAGE plpgsql STRICT;

/******************************************************************
* terminate a feature based on an id and schema name (metadata has no default, see above)
******************************************************************/
CREATE OR REPLACE FUNCTION citydb_pkg.terminate_feature(pid bigint, schema_name TEXT, metadata JSONB) RETURNS BIGINT AS
$body$
BEGIN
  PERFORM citydb_pkg.set_current_schema(schema_name);
  RETURN citydb_pkg.terminate_feature(ARRAY[pid], metadata);
END;
$body$
LANGUAGE plpgsql STRICT;