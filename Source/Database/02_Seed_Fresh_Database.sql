-- ONLY for a new empty database. Run BEFORE installing triggers.
-- IDs are resolved from actual rows, not hard-coded.
USE FixedAssetManagementDB;
GO
SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.DEPARTMENT)
 OR EXISTS (SELECT 1 FROM dbo.CATEGORY)
 OR EXISTS (SELECT 1 FROM dbo.SUPPLIER)
 OR EXISTS (SELECT 1 FROM dbo.EMPLOYEE)
 OR EXISTS (SELECT 1 FROM dbo.LOCATION)
 OR EXISTS (SELECT 1 FROM dbo.ASSET)
 OR EXISTS (SELECT 1 FROM dbo.ASSIGNMENT)
 OR EXISTS (SELECT 1 FROM dbo.MAINTENANCE)
 OR EXISTS (SELECT 1 FROM dbo.APP_USER)
 OR EXISTS (SELECT 1 FROM dbo.DELETED_ASSET_RECORDS)
    THROW 51001, 'Seed script needs empty tables. Do not run on the existing database.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT dbo.DEPARTMENT (DepartmentName, Phone) VALUES
        (N'Computer Engineering','03802531001'),
        (N'Electrical Engineering','03802531002'),
        (N'Accounting','03802531003'),
        (N'Administration','03802531004'),
        (N'Information Technology','03802531005');

    INSERT dbo.CATEGORY (CategoryName, UsefulLifeYears) VALUES
        (N'Computers',5),(N'Furniture',10),(N'Printers',5),
        (N'Laboratory Equipment',15),(N'Vehicles',20);

    INSERT dbo.SUPPLIER (SupplierName, Phone) VALUES
        (N'Dell Technologies','02120001001'),(N'HP','02120001002'),
        (N'Siemens','02120001003'),(N'IKEA','02120001004'),(N'Ford','02120001005');

    INSERT dbo.EMPLOYEE (FirstName, LastName, Title, DepartmentID)
    SELECT v.FirstName, v.LastName, v.Title, d.DepartmentID
    FROM (VALUES
        (N'Ali', N'Yilmaz', N'Engineer', N'Computer Engineering'),
        (N'Mehmet', N'Kaya', N'Technician', N'Electrical Engineering'),
        (N'Ayse', N'Demir', N'Accountant', N'Accounting'),
        (N'Zeynep', N'Celik', N'Manager', N'Administration'),
        (N'Ahmet', N'Aydin', N'IT Specialist', N'Information Technology')
    ) v(FirstName,LastName,Title,DepartmentName)
    JOIN dbo.DEPARTMENT d ON d.DepartmentName=v.DepartmentName;

    INSERT dbo.LOCATION (Building, Floor, RoomNo, DepartmentID)
    SELECT v.Building, v.Floor, v.RoomNo, d.DepartmentID
    FROM (VALUES
        (N'Engineering Building',1,'E101',N'Computer Engineering'),
        (N'Engineering Building',2,'E205',N'Electrical Engineering'),
        (N'Administration Building',1,'A103',N'Accounting'),
        (N'Administration Building',2,'A204',N'Administration'),
        (N'IT Building',1,'IT105',N'Information Technology'),
        (N'Engineering Building',3,'E301',N'Computer Engineering')
    ) v(Building,Floor,RoomNo,DepartmentName)
    JOIN dbo.DEPARTMENT d ON d.DepartmentName=v.DepartmentName;

    INSERT dbo.ASSET
        (TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,CategoryID,SupplierID,LocationID)
    SELECT v.TagNumber,v.AssetName,CONVERT(date,v.PurchaseDate,112),v.PurchasePrice,v.Status,
           c.CategoryID,s.SupplierID,l.LocationID
    FROM (VALUES
        ('PC-001',N'Dell Laptop','20240115',25000,'Assigned',N'Computers',N'Dell Technologies','E101'),
        ('PC-002',N'HP Desktop','20230610',18000,'Available',N'Computers',N'HP','IT105'),
        ('FR-001',N'Office Chair','20230320',3500,'Available',N'Furniture',N'IKEA','A103'),
        ('PR-001',N'HP LaserJet','20240512',12000,'Maintenance',N'Printers',N'HP','A204'),
        ('LB-001',N'Siemens Oscilloscope','20220901',45000,'Available',N'Laboratory Equipment',N'Siemens','E205'),
        ('PC-003',N'Dell Desktop','20241110',22000,'Assigned',N'Computers',N'Dell Technologies','E301'),
        ('FR-002',N'Office Desk','20230715',6500,'Available',N'Furniture',N'IKEA','A204'),
        ('PR-002',N'HP Office Printer','20210218',9000,'Retired',N'Printers',N'HP','A103'),
        ('LB-002',N'Siemens Measurement Device','20250120',35000,'Maintenance',N'Laboratory Equipment',N'Siemens','E205'),
        ('PC-004',N'HP Laptop','20250612',28000,'Assigned',N'Computers',N'HP','IT105')
    ) v(TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,CategoryName,SupplierName,RoomNo)
    JOIN dbo.CATEGORY c ON c.CategoryName=v.CategoryName
    JOIN dbo.SUPPLIER s ON s.SupplierName=v.SupplierName
    JOIN dbo.LOCATION l ON l.RoomNo=v.RoomNo;

    INSERT dbo.MAINTENANCE (AssetID,MaintDate,Problem,Cost)
    SELECT a.AssetID, CONVERT(date,v.MaintDate,112),v.Problem,v.Cost
    FROM (VALUES
        ('PR-001','20261220',N'Paper jam',1200),
        ('LB-002','20261222',N'Sensor failure',3500),
        ('PC-001','20250815',N'Battery replacement',2500),
        ('PC-002','20251010',N'Software update',0),
        ('PC-003','20260312',N'Power supply failure',1800)
    ) v(TagNumber,MaintDate,Problem,Cost)
    JOIN dbo.ASSET a ON a.TagNumber=v.TagNumber;

    INSERT dbo.ASSIGNMENT (AssetID,EmployeeID,AssignDate,ReturnDate)
    SELECT a.AssetID,e.EmployeeID,CONVERT(date,v.AssignDate,112),CONVERT(date,v.ReturnDate,112)
    FROM (VALUES
        ('PC-001',N'Ali',N'Yilmaz','20260915',NULL),
        ('PC-003',N'Ali',N'Yilmaz','20261001',NULL),
        ('PC-004',N'Ahmet',N'Aydin','20261110',NULL),
        ('PC-002',N'Ahmet',N'Aydin','20251101','20260115'),
        ('FR-001',N'Ayse',N'Demir','20250910','20260220'),
        ('FR-002',N'Zeynep',N'Celik','20251001','20260315')
    ) v(TagNumber,FirstName,LastName,AssignDate,ReturnDate)
    JOIN dbo.ASSET a ON a.TagNumber=v.TagNumber
    JOIN dbo.EMPLOYEE e ON e.FirstName=v.FirstName AND e.LastName=v.LastName;

    -- APP_USER: created by backend after hashing passwords securely.
    -- DELETED_ASSET_RECORDS: populated only by the delete trigger.
    IF (SELECT COUNT(*) FROM dbo.ASSET) <> 10 OR
       (SELECT COUNT(*) FROM dbo.ASSIGNMENT) <> 6 OR
       (SELECT COUNT(*) FROM dbo.MAINTENANCE) <> 5
        THROW 51002, 'Unexpected seed count.', 1;

    COMMIT TRANSACTION;
    PRINT 'Demo data inserted.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
