-- Existing AND fresh database path. Run after checking 00.
USE FixedAssetManagementDB;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;

IF EXISTS (SELECT AssetID FROM dbo.ASSIGNMENT WHERE ReturnDate IS NULL
           GROUP BY AssetID HAVING COUNT(*) > 1)
    THROW 51003, 'An asset has multiple active assignments. Resolve before installing.', 1;

IF EXISTS (SELECT 1 FROM dbo.ASSET a
           WHERE (a.Status='Assigned' AND NOT EXISTS
                 (SELECT 1 FROM dbo.ASSIGNMENT x WHERE x.AssetID=a.AssetID AND x.ReturnDate IS NULL))
              OR (a.Status<>'Assigned' AND EXISTS
                 (SELECT 1 FROM dbo.ASSIGNMENT x WHERE x.AssetID=a.AssetID AND x.ReturnDate IS NULL)))
    THROW 51004, 'Asset statuses do not match active assignments. Resolve before installing.', 1;

IF EXISTS (SELECT 1 FROM sys.foreign_keys
           WHERE parent_object_id=OBJECT_ID(N'dbo.DELETED_ASSET_RECORDS'))
    THROW 51005, 'Archive table should not have foreign keys. Remove those links before installing.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Extension to the original archive: snapshot every ASSET column.
    -- Nullable for compatibility with any historical rows created before this extension.
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','PurchaseDate') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD PurchaseDate DATE NULL;
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','PurchasePrice') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD PurchasePrice DECIMAL(18,2) NULL;
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','Status') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD Status VARCHAR(20) NULL;
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','CategoryID') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD CategoryID INT NULL;
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','SupplierID') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD SupplierID INT NULL;
    IF COL_LENGTH('dbo.DELETED_ASSET_RECORDS','LocationID') IS NULL
        ALTER TABLE dbo.DELETED_ASSET_RECORDS ADD LocationID INT NULL;

    -- Primary keys and UNIQUE tag/username already create indexes.
    -- Additional nonclustered indexes on frequent filter/join columns.
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.EMPLOYEE') AND name='IX_Employee_DepartmentID')
        CREATE INDEX IX_Employee_DepartmentID ON dbo.EMPLOYEE(DepartmentID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.LOCATION') AND name='IX_Location_DepartmentID')
        CREATE INDEX IX_Location_DepartmentID ON dbo.LOCATION(DepartmentID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSET') AND name='IX_Asset_CategoryID')
        CREATE INDEX IX_Asset_CategoryID ON dbo.ASSET(CategoryID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSET') AND name='IX_Asset_SupplierID')
        CREATE INDEX IX_Asset_SupplierID ON dbo.ASSET(SupplierID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSET') AND name='IX_Asset_LocationID')
        CREATE INDEX IX_Asset_LocationID ON dbo.ASSET(LocationID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSIGNMENT') AND name='IX_Assignment_EmployeeID')
        CREATE INDEX IX_Assignment_EmployeeID ON dbo.ASSIGNMENT(EmployeeID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSIGNMENT') AND name='IX_Assignment_AssetID')
        CREATE INDEX IX_Assignment_AssetID ON dbo.ASSIGNMENT(AssetID);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.ASSIGNMENT') AND name='UX_Assignment_OneOpenPerAsset')
        CREATE UNIQUE INDEX UX_Assignment_OneOpenPerAsset
            ON dbo.ASSIGNMENT(AssetID) WHERE ReturnDate IS NULL;
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.MAINTENANCE') AND name='IX_Maintenance_AssetDate')
        CREATE INDEX IX_Maintenance_AssetDate ON dbo.MAINTENANCE(AssetID,MaintDate);
    IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.DELETED_ASSET_RECORDS') AND name='IX_DeletedAsset_DeletedDate')
        CREATE INDEX IX_DeletedAsset_DeletedDate ON dbo.DELETED_ASSET_RECORDS(DeletedDate);

    COMMIT TRANSACTION;
    PRINT 'Indexes and archive extension installed.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
