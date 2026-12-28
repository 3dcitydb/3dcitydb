# Changelog

## [Unreleased]

## [5.2.1] - 2026-12-27

### Changed
- **Breaking**: `citydb_pkg.terminate_feature` with `schema_name` requires the `metadata` argument, so that untyped
  metadata literals are no longer taken as schema name.
- `citydb_pkg.set_current_schema` no longer changes the `search_path` for the current transaction if it already
  matches, so that query plans can be reused.

### Fixed
- Fixed functions taking a schema name running on the current schema when the schema name is `NULL`. They now raise
  an error.
- Fixed `citydb_pkg.delete_property` also deleting the parent of a property with the same name, such as `core:area`, if
  the property is not a feature reference.
- Fixed the schema mapping of `QualifiedArea` and `QualifiedVolume` lacking the joins of their properties, so that
  filters on `core:area` and `core:volume` did not find the stored values.
- Fixed the schema mapping of `CityObjectGroup` lacking `maxOccurs` for the deprecated `geometry` property.

## [5.2.0] - 2026-12-09

### Added
- Added `minOccurs` and `maxOccurs` multiplicity attributes to properties in the JSON schema mapping.
  `minOccurs` defaults to `0`; omitting `maxOccurs` denotes an unbounded maximum.
- Added extended statistics on `property(name, namespace_id)`.

### Changed
- **Breaking**: `citydb_pkg.terminate_feature` always terminates contained subfeatures, so every feature below a
  terminated feature is terminated itself. The `cascade` parameter was removed.
- `citydb_pkg.delete_feature` terminates contained subfeatures that are kept because other features still contain
  them, if all these features are terminated.
- The 3DCityDB upgrade runs in a single transaction, so a failed upgrade leaves the database unchanged.
- PostgreSQL 15 and PostGIS 3.3 are now the minimum supported versions. The setup and upgrade scripts check the
  PostgreSQL version.

### Fixed
- Fixed `GenericThematicSurface` not being treated as a top-level feature and updated the corresponding metadata in the
  `objectclass` table.
- Fixed the schema mapping of `AbstractObject` defining `codeSpace` as child of `objectId` instead of `identifier`.
- Fixed `citydb_pkg.terminate_feature` overwriting the termination date of already terminated features.
- Fixed 2D spatial predicates failing on solids and multi-solids.
- Fixed `citydb_pkg.delete_property` scanning the entire `property` table when deleting many nested properties.
- Fixed `citydb_pkg.terminate_feature` scanning the entire `property` table when terminating many features.
- Fixed `citydb_pkg.delete_feature` and `citydb_pkg.delete_property` deleting addresses that other features still
  reference, which also removed the address properties of these features.
- The upgrade now also applies schema changes of earlier releases that were missing from previous upgrade scripts,
  including the `envelope` type of the `feature_changelog` table, which could make the changelog trigger fail.

## [5.1.4] - 2026-08-25

### Changed
- Optimized envelope computation in `citydb_pkg.get_feature_envelope` for features with many child features by
  avoiding repeated geometry collection.
- Added cycle protection to envelope, delete, and terminate functions.

### Fixed
- Fixed incorrect envelope computation for implicit geometries in `citydb_pkg.get_implicit_geometry_envelope`.

## [5.1.3] - 2026-03-06

### Fixed
- Fixed failing `citydb_pkg.delete_address` functions caused by calls to non-existing functions. [#272](https://github.com/3dcitydb/3dcitydb/pull/272)

## [5.1.2] - 2026-02-25

### Added
- Added a read-update (RU) mode to the `grant-access` script, bridging read-only (RO) and read-write (RW). RU allows
  adding and terminating features but not deleting them, supporting feature history without physically removing
  features from the database. [#264](https://github.com/3dcitydb/3dcitydb/issues/264)

## [5.1.1] - 2025-12-06

### Fixed
- Resolved a regression where delete scripts did not return the `id` when deleting nested features.
- Fixed the changelog trigger on `feature` to prevent recursive execution.
- Updated the `id` column of the `feature_changelog` table to automatically generate values using
  `feature_changelog_seq`.
- Added a `NOT NULL` constraint on the `transaction_date` column of the `feature_changelog` table.

## [5.1.0] - 2025-08-24

### Added
- Introduced the `relationType` attribute in the JSON schema mapping of feature properties. The attribute can take the
  values `relates` and `contains`, reflecting the value stored in the `val_relation_type` column of the
  `property` table.
- Added an `lod` attribute to the JSON schema mapping of the `ImplicitGeometryProperty` data type.
- Added an index on the `theme` column of the `appearance` table to improve query performance.
- Added new database functions `get_current_schema`, `set_current_schema`, and `schema_exists` to manage the
  active 3DCityDB schema.
- Added a new `db_properties` function that lists database properties relevant for the 3DCityDB as name-value pairs.
- Added shell and SQL scripts to upgrade an existing 3DCityDB instance to the latest minor or patch version.

### Changed
- Added a `NOT NULL` constraint on the `datatype_id` column of the `property` table to require a data type for each
  property.
- Changed the geometry type of the column `val_implicitgeom_refpoint` in the `property` table from `GEOMETRYZ`
  to `POINTZ`.
- Replaced all `NUMERIC` columns used as boolean flags with `INTEGER` to reduce storage overhead.
- Updated the behavior of database functions that take a `schema_name` parameter. The schema is now consistently
  set by temporarily changing the `search_path` for the scope of the current transaction. If `schema_name` is
  omitted, the function operates on the current 3DCityDB schema in the `search_path`. [#260](https://github.com/3dcitydb/3dcitydb/pull/260)
- Removed database functions for setting and dropping foreign keys.

### Fixed
- Fixed issues that prevented the `get_feature_envelope` function from working correctly. [#258](https://github.com/3dcitydb/3dcitydb/issues/258)
- Fixed delete scripts to correctly remove parent attributes of feature properties that share the same attribute name
  when the referenced features are deleted. This primarily affects the attributes `grp:groupMember` and
  `core:relatedTo`. [#261](https://github.com/3dcitydb/3dcitydb/pull/261)
- Fixed issues in the Docker scripts, such as removing the `postgis_raster` extension and using the correct 3DCityDB
  version number.

## [5.0.0] - 2025-03-17

This is the initial release of the 3D City Database v5, a major revision of the previous v4 release, featuring a
completely redesigned, significantly simplified, and streamlined database schema. This release is not backward
compatible, and legacy 3DCityDB v4 tools cannot be used with it. Refer to
the [user manual](https://3dcitydb.github.io/3dcitydb-mkdocs/) for complete documentation.

## [Before 5.0.0]
The changelog of previous 3D City Database releases before version 5.0 is available
[here](https://github.com/3dcitydb/3dcitydb/tree/3dcitydb-v4/CHANGES.md).

[Unreleased]: https://github.com/3dcitydb/3dcitydb/compare/v5.2.1..HEAD
[5.2.1]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.2.1
[5.2.0]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.2.0
[5.1.4]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.1.4
[5.1.3]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.1.3
[5.1.2]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.1.2
[5.1.1]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.1.1
[5.1.0]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.1.0
[5.0.0]: https://github.com/3dcitydb/3dcitydb/releases/tag/v5.0.0
[Before 5.0.0]: https://github.com/3dcitydb/3dcitydb/tree/3dcitydb-v4/CHANGES.md