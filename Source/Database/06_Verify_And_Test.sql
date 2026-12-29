-- Run after installation. Test changes are rolled back; identity gaps may remain.
USE FixedAssetManagementDB;
GO
SELECT COUNT(*) AS DepartmentCount FROM dbo.DEPARTMENT;
SELECT COUNT(*) AS CategoryCount FROM dbo.CATEGORY;
SELECT COUNT(*) AS SupplierCount FROM dbo.SUPPLIER;
SELECT COUNT(*) AS EmployeeCount FROM dbo.EMPLOYEE;
SELECT COUNT(*) AS LocationCount FROM dbo.LOCATION;
SELECT COUNT(*) AS AssetCount FROM dbo.ASSET;
SELECT COUNT(*) AS AssignmentCount FROM dbo.ASSIGNMENT;
SELECT COUNT(*) AS MaintenanceCount FROM dbo.MAINTENANCE;
SELECT COUNT(*) AS AppUserCount FROM dbo.APP_USER;
SELECT COUNT(*) AS ArchivedCount FROM dbo.DELETED_ASSET_RECORDS;

SELECT name AS TriggerName, OBJECT_NAME(parent_id) AS TableName, is_instead_of_trigger, is_disabled
FROM sys.triggers WHERE parent_class=1
ORDER BY TriggerName;
SELECT name AS IndexName,OBJECT_NAME(object_id) AS TableName,is_unique,filter_definition
FROM sys.indexes
WHERE name LIKE 'IX[_]%' OR name='UX_Assignment_OneOpenPerAsset'
ORDER BY TableName,IndexName;

-- Five reports (expected output on the demo database).
SELECT * FROM dbo.vw_AssetInventory ORDER BY AssetID;
SELECT * FROM dbo.vw_DepartmentAssetSummary ORDER BY AssetCount DESC,DepartmentName;
SELECT * FROM dbo.vw_MaintenanceSummary ORDER BY TotalMaintenanceCost DESC,AssetID;
EXEC dbo.usp_SearchAssets @AssetName=N'Laptop';
EXEC dbo.usp_SearchEmployeeAssignments @FirstName=N'Ali';
GO

SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @CategoryID INT=(SELECT MIN(CategoryID) FROM dbo.CATEGORY);
    DECLARE @SupplierID INT=(SELECT MIN(SupplierID) FROM dbo.SUPPLIER);
    DECLARE @LocationID INT=(SELECT MIN(LocationID) FROM dbo.LOCATION);
    DECLARE @EmployeeID INT=(SELECT MIN(EmployeeID) FROM dbo.EMPLOYEE);
    DECLARE @TestTag VARCHAR(40)='TEST-'+REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','');
    DECLARE @DeleteTag VARCHAR(40)='TEST-'+REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','');
    DECLARE @AssetID INT,@AssignmentID INT,@DeleteAssetID INT;
    DECLARE @Today DATE=CONVERT(DATE,GETDATE());

    INSERT dbo.ASSET(TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,CategoryID,SupplierID,LocationID)
    VALUES(@TestTag,N'Test Assignment Asset',@Today,100,'Available',@CategoryID,@SupplierID,@LocationID);
    SET @AssetID=CONVERT(INT,SCOPE_IDENTITY());

    INSERT dbo.ASSIGNMENT(AssetID,EmployeeID,AssignDate)
    VALUES(@AssetID,@EmployeeID,@Today);
    SET @AssignmentID=CONVERT(INT,SCOPE_IDENTITY());
    IF NOT EXISTS (SELECT 1 FROM dbo.ASSET WHERE AssetID=@AssetID AND Status='Assigned')
        THROW 51030, 'Assignment trigger test failed.', 1;
    PRINT 'PASS: INSERT assignment changes asset status to Assigned.';

    UPDATE dbo.ASSIGNMENT SET ReturnDate=@Today WHERE AssignmentID=@AssignmentID;
    IF NOT EXISTS (SELECT 1 FROM dbo.ASSET WHERE AssetID=@AssetID AND Status='Available')
        THROW 51031, 'Return trigger test failed.', 1;
    PRINT 'PASS: UPDATE assignment changes asset status to Available.';

    -- Separate asset without history, so its deletion is allowed.
    INSERT dbo.ASSET(TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,CategoryID,SupplierID,LocationID)
    VALUES(@DeleteTag,N'Test Archive Asset',@Today,100,'Available',@CategoryID,@SupplierID,@LocationID);
    SET @DeleteAssetID=CONVERT(INT,SCOPE_IDENTITY());
    EXEC dbo.usp_DeleteAsset @AssetID=@DeleteAssetID;
    IF EXISTS(SELECT 1 FROM dbo.ASSET WHERE AssetID=@DeleteAssetID)
       OR NOT EXISTS(SELECT 1 FROM dbo.DELETED_ASSET_RECORDS
                     WHERE AssetID=@DeleteAssetID AND TagNumber=@DeleteTag AND PurchasePrice=100)
        THROW 51032, 'Archive trigger test failed.', 1;
    PRINT 'PASS: DELETE archives the complete asset snapshot.';

    ROLLBACK TRANSACTION;
    PRINT 'PASS: all positive tests completed; test records rolled back.';
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- Negative tests on existing demo rows; always rollback any attempted changes.
-- If a trigger is missing, fail the test instead of committing the change.
DECLARE @AssignedAssetID INT=(SELECT MIN(AssetID) FROM dbo.ASSIGNMENT WHERE ReturnDate IS NULL);
IF @AssignedAssetID IS NOT NULL
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;
        UPDATE dbo.ASSET SET Status='Available' WHERE AssetID=@AssignedAssetID;
        ROLLBACK TRANSACTION;
        THROW 51033, 'Status protection failed: invalid update was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        IF ERROR_NUMBER()<>51022 THROW;
        PRINT 'PASS: asset trigger rejected a direct invalid status change.';
    END CATCH;
END
ELSE
    PRINT 'SKIPPED: no active assignment available to test status protection.';
GO
DECLARE @AssetWithHistory INT=(SELECT MIN(AssetID) FROM dbo.ASSIGNMENT);
IF @AssetWithHistory IS NOT NULL
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;
        DELETE dbo.ASSET WHERE AssetID=@AssetWithHistory;
        ROLLBACK TRANSACTION;
        THROW 51034, 'History protection failed: linked asset deletion was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        IF ERROR_NUMBER()<>51024 THROW;
        PRINT 'PASS: archive trigger rejected deletion of an asset with history.';
    END CATCH;
END
ELSE
    PRINT 'SKIPPED: no assignment history available for deletion protection test.';
GO
