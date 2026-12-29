-- Read-only. Run first on the database you already created.
USE FixedAssetManagementDB;
GO
SELECT DB_NAME() AS DatabaseName;
SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE,
       CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION, NUMERIC_SCALE, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'dbo'
ORDER BY TABLE_NAME, ORDINAL_POSITION;

SELECT c.name AS ConstraintName, OBJECT_NAME(c.parent_object_id) AS TableName,
       c.definition AS CheckDefinition
FROM sys.check_constraints AS c
ORDER BY TableName, ConstraintName;

SELECT fk.name AS ForeignKeyName,
       OBJECT_NAME(fk.parent_object_id) AS ChildTable,
       OBJECT_NAME(fk.referenced_object_id) AS ParentTable
FROM sys.foreign_keys AS fk
ORDER BY ChildTable;

-- The following two outputs must be empty before installing the triggers.
SELECT AssetID, COUNT(*) AS OpenAssignments
FROM dbo.ASSIGNMENT
WHERE ReturnDate IS NULL
GROUP BY AssetID
HAVING COUNT(*) > 1;

SELECT a.AssetID, a.AssetName, a.Status
FROM dbo.ASSET AS a
WHERE (a.Status = 'Assigned' AND NOT EXISTS
       (SELECT 1 FROM dbo.ASSIGNMENT AS x WHERE x.AssetID = a.AssetID AND x.ReturnDate IS NULL))
   OR (a.Status <> 'Assigned' AND EXISTS
       (SELECT 1 FROM dbo.ASSIGNMENT AS x WHERE x.AssetID = a.AssetID AND x.ReturnDate IS NULL));
GO
