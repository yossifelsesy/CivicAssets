-- 5 report sources: 3 views + 2 parameterized stored procedures.
USE FixedAssetManagementDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- Report 1: Full asset inventory.
CREATE OR ALTER VIEW dbo.vw_AssetInventory
AS
SELECT a.AssetID,a.TagNumber,a.AssetName,a.PurchaseDate,a.PurchasePrice,a.Status,
       c.CategoryID,c.CategoryName,s.SupplierID,s.SupplierName,
       l.LocationID,l.Building,l.Floor,l.RoomNo,d.DepartmentID,d.DepartmentName
FROM dbo.ASSET a
JOIN dbo.CATEGORY c ON c.CategoryID=a.CategoryID
JOIN dbo.SUPPLIER s ON s.SupplierID=a.SupplierID
JOIN dbo.LOCATION l ON l.LocationID=a.LocationID
JOIN dbo.DEPARTMENT d ON d.DepartmentID=l.DepartmentID;
GO

-- Report 2: Asset counts and total acquisition value by department.
-- LEFT JOIN includes departments with no assets.
CREATE OR ALTER VIEW dbo.vw_DepartmentAssetSummary
AS
SELECT d.DepartmentID,d.DepartmentName,
       COUNT(a.AssetID) AS AssetCount,
       COALESCE(SUM(a.PurchasePrice),0) AS TotalPurchaseValue,
       SUM(CASE WHEN a.Status='Available' THEN 1 ELSE 0 END) AS AvailableCount,
       SUM(CASE WHEN a.Status='Assigned' THEN 1 ELSE 0 END) AS AssignedCount,
       SUM(CASE WHEN a.Status='Maintenance' THEN 1 ELSE 0 END) AS MaintenanceCount,
       SUM(CASE WHEN a.Status='Retired' THEN 1 ELSE 0 END) AS RetiredCount
FROM dbo.DEPARTMENT d
LEFT JOIN dbo.LOCATION l ON l.DepartmentID=d.DepartmentID
LEFT JOIN dbo.ASSET a ON a.LocationID=l.LocationID
GROUP BY d.DepartmentID,d.DepartmentName;
GO

-- Report 3: Maintenance expenses per asset (includes assets without any maintenance).
CREATE OR ALTER VIEW dbo.vw_MaintenanceSummary
AS
SELECT a.AssetID,a.TagNumber,a.AssetName,
       COUNT(m.MaintenanceID) AS MaintenanceCount,
       COALESCE(SUM(m.Cost),0) AS TotalMaintenanceCost,
       MAX(m.MaintDate) AS LastMaintenanceDate
FROM dbo.ASSET a
LEFT JOIN dbo.MAINTENANCE m ON m.AssetID=a.AssetID
GROUP BY a.AssetID,a.TagNumber,a.AssetName;
GO

-- Report 4: Search inventory by asset name, tag, and/or status.
CREATE OR ALTER PROCEDURE dbo.usp_SearchAssets
    @AssetName NVARCHAR(100)=NULL,
    @TagNumber VARCHAR(40)=NULL,
    @Status VARCHAR(20)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT AssetID,TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,
           CategoryName,SupplierName,DepartmentName,Building,Floor,RoomNo
    FROM dbo.vw_AssetInventory
    WHERE (@AssetName IS NULL OR AssetName LIKE N'%'+@AssetName+N'%')
      AND (@TagNumber IS NULL OR TagNumber LIKE '%'+@TagNumber+'%')
      AND (@Status IS NULL OR Status=@Status)
    ORDER BY AssetName, AssetID;
END;
GO

-- Report 5: Employee search with assignment history.
CREATE OR ALTER PROCEDURE dbo.usp_SearchEmployeeAssignments
    @FirstName NVARCHAR(50)=NULL,
    @LastName NVARCHAR(50)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.EmployeeID,e.FirstName,e.LastName,e.Title,d.DepartmentName,
           x.AssignmentID,a.AssetID,a.TagNumber,a.AssetName,x.AssignDate,x.ReturnDate,
           CASE WHEN x.AssignmentID IS NULL THEN 'No assignment'
                WHEN x.ReturnDate IS NULL THEN 'Assigned'
                ELSE 'Returned' END AS AssignmentStatus
    FROM dbo.EMPLOYEE e
    JOIN dbo.DEPARTMENT d ON d.DepartmentID=e.DepartmentID
    LEFT JOIN dbo.ASSIGNMENT x ON x.EmployeeID=e.EmployeeID
    LEFT JOIN dbo.ASSET a ON a.AssetID=x.AssetID
    WHERE (@FirstName IS NULL OR e.FirstName LIKE N'%'+@FirstName+N'%')
      AND (@LastName IS NULL OR e.LastName LIKE N'%'+@LastName+N'%')
    ORDER BY e.FirstName,e.LastName,x.AssignDate DESC,x.AssignmentID;
END;
GO

-- Delete operation called by the backend. The trigger does archival and protects history.
-- Backend must set the trusted authenticated AppUsername in SESSION_CONTEXT first.
CREATE OR ALTER PROCEDURE dbo.usp_DeleteAsset
    @AssetID INT
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.ASSET WHERE AssetID=@AssetID;
    IF @@ROWCOUNT=0
        THROW 51010, 'Asset not found.', 1;
END;
GO
