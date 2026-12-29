-- Exactly 3 DML triggers: FOR (AFTER) and INSTEAD OF; all three operations covered.
-- Run AFTER 03 and 04.
USE FixedAssetManagementDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- Trigger 1: assignment lifecycle. Works for multi-row statements.
CREATE OR ALTER TRIGGER dbo.tr_Assignment_SyncAssetStatus
ON dbo.ASSIGNMENT
FOR INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1 FROM inserted i
        JOIN dbo.ASSET a ON a.AssetID=i.AssetID
        WHERE i.AssignDate<a.PurchaseDate
    )
        THROW 51020, 'Assignment date cannot be before the asset purchase date.', 1;

    IF EXISTS (
        SELECT 1 FROM inserted i
        JOIN dbo.ASSET a ON a.AssetID=i.AssetID
        WHERE i.ReturnDate IS NULL AND a.Status NOT IN ('Available','Assigned')
    )
        THROW 51021, 'Only available assets may be newly assigned.', 1;

    ;WITH AffectedAssets AS (
        SELECT AssetID FROM inserted
        UNION
        SELECT AssetID FROM deleted
    )
    UPDATE a
    SET Status=CASE WHEN EXISTS (
                        SELECT 1 FROM dbo.ASSIGNMENT x
                        WHERE x.AssetID=a.AssetID AND x.ReturnDate IS NULL
                    ) THEN 'Assigned' ELSE 'Available' END
    FROM dbo.ASSET a
    JOIN AffectedAssets f ON f.AssetID=a.AssetID
    WHERE (a.Status<>'Assigned' AND EXISTS (
              SELECT 1 FROM dbo.ASSIGNMENT x
              WHERE x.AssetID=a.AssetID AND x.ReturnDate IS NULL))
       OR (a.Status='Assigned' AND NOT EXISTS (
              SELECT 1 FROM dbo.ASSIGNMENT x
              WHERE x.AssetID=a.AssetID AND x.ReturnDate IS NULL));
END;
GO

-- Trigger 2: prevent inconsistent status changes and invalid purchase-date changes.
CREATE OR ALTER TRIGGER dbo.tr_Asset_Validate
ON dbo.ASSET
FOR INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1 FROM inserted i
        WHERE (i.Status='Assigned' AND NOT EXISTS (
                   SELECT 1 FROM dbo.ASSIGNMENT x
                   WHERE x.AssetID=i.AssetID AND x.ReturnDate IS NULL))
           OR (i.Status<>'Assigned' AND EXISTS (
                   SELECT 1 FROM dbo.ASSIGNMENT x
                   WHERE x.AssetID=i.AssetID AND x.ReturnDate IS NULL))
    )
        THROW 51022, 'Assigned status must match an active assignment. Assign or return the asset via ASSIGNMENT.', 1;

    IF EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.ASSIGNMENT x ON x.AssetID=i.AssetID
        WHERE x.AssignDate<i.PurchaseDate
    ) OR EXISTS (
        SELECT 1 FROM inserted i JOIN dbo.MAINTENANCE m ON m.AssetID=i.AssetID
        WHERE m.MaintDate<i.PurchaseDate
    )
        THROW 51023, 'Purchase date cannot be after existing assignments or maintenance.', 1;
END;
GO

-- Trigger 3: archive an asset snapshot before physical deletion.
-- Never cascade-delete assignment or maintenance history. Use Retired instead.
CREATE OR ALTER TRIGGER dbo.tr_Asset_ArchiveDelete
ON dbo.ASSET
INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM deleted d JOIN dbo.ASSIGNMENT x ON x.AssetID=d.AssetID)
       OR EXISTS (SELECT 1 FROM deleted d JOIN dbo.MAINTENANCE m ON m.AssetID=d.AssetID)
        THROW 51024, 'Cannot delete an asset with assignment/maintenance history. Retire it instead.', 1;

    DECLARE @Actor NVARCHAR(50)=
        COALESCE(NULLIF(CONVERT(NVARCHAR(50),SESSION_CONTEXT(N'AppUsername')),N''),
                 LEFT(ORIGINAL_LOGIN(),50));

    INSERT dbo.DELETED_ASSET_RECORDS
        (AssetID,TagNumber,AssetName,DeletedDate,DeletedBy,
         PurchaseDate,PurchasePrice,Status,CategoryID,SupplierID,LocationID)
    SELECT AssetID,TagNumber,AssetName,GETDATE(),@Actor,
           PurchaseDate,PurchasePrice,Status,CategoryID,SupplierID,LocationID
    FROM deleted;

    DELETE a
    FROM dbo.ASSET a
    JOIN deleted d ON d.AssetID=a.AssetID;
END;
GO
