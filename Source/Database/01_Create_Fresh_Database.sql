-- ONLY for a fresh teammate installation, not for the user's existing database.
-- No DROP statements. If tables exist, nothing is created in the subsequent transaction.
USE master;
GO
IF DB_ID(N'FixedAssetManagementDB') IS NULL
    EXEC(N'CREATE DATABASE FixedAssetManagementDB');
GO
USE FixedAssetManagementDB;
GO
SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped = 0)
    THROW 51000, 'Database already contains tables. Use the existing-database path instead.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    CREATE TABLE dbo.DEPARTMENT (
        DepartmentID INT IDENTITY(1,1) PRIMARY KEY,
        DepartmentName NVARCHAR(50) NOT NULL UNIQUE,
        Phone VARCHAR(20) NOT NULL
    );
    CREATE TABLE dbo.CATEGORY (
        CategoryID INT IDENTITY(1,1) PRIMARY KEY,
        CategoryName NVARCHAR(50) NOT NULL UNIQUE,
        UsefulLifeYears TINYINT NOT NULL,
        CONSTRAINT CK_UsefulLifeYears CHECK (UsefulLifeYears > 0)
    );
    CREATE TABLE dbo.SUPPLIER (
        SupplierID INT IDENTITY(1,1) PRIMARY KEY,
        SupplierName NVARCHAR(100) NOT NULL,
        Phone VARCHAR(20) NOT NULL
    );
    CREATE TABLE dbo.EMPLOYEE (
        EmployeeID INT IDENTITY(1,1) PRIMARY KEY,
        FirstName NVARCHAR(50) NOT NULL,
        LastName NVARCHAR(50) NOT NULL,
        Title NVARCHAR(50) NOT NULL,
        DepartmentID INT NOT NULL REFERENCES dbo.DEPARTMENT(DepartmentID)
    );
    CREATE TABLE dbo.LOCATION (
        LocationID INT IDENTITY(1,1) PRIMARY KEY,
        Building NVARCHAR(150) NOT NULL,
        Floor INT NOT NULL,
        RoomNo VARCHAR(20) NOT NULL,
        DepartmentID INT NOT NULL REFERENCES dbo.DEPARTMENT(DepartmentID)
    );
    CREATE TABLE dbo.ASSET (
        AssetID INT IDENTITY(1,1) PRIMARY KEY,
        TagNumber VARCHAR(40) NOT NULL UNIQUE,
        AssetName NVARCHAR(100) NOT NULL,
        PurchaseDate DATE NOT NULL,
        PurchasePrice DECIMAL(18,2) NOT NULL CHECK (PurchasePrice > 0),
        Status VARCHAR(20) NOT NULL DEFAULT 'Available'
            CHECK (Status IN ('Available','Assigned','Maintenance','Retired')),
        CategoryID INT NOT NULL REFERENCES dbo.CATEGORY(CategoryID),
        SupplierID INT NOT NULL REFERENCES dbo.SUPPLIER(SupplierID),
        LocationID INT NOT NULL REFERENCES dbo.LOCATION(LocationID)
    );
    CREATE TABLE dbo.ASSIGNMENT (
        AssignmentID INT IDENTITY(1,1) PRIMARY KEY,
        AssetID INT NOT NULL REFERENCES dbo.ASSET(AssetID),
        EmployeeID INT NOT NULL REFERENCES dbo.EMPLOYEE(EmployeeID),
        AssignDate DATE NOT NULL DEFAULT GETDATE(),
        ReturnDate DATE NULL,
        CONSTRAINT CK_Assignment_Dates CHECK (ReturnDate >= AssignDate)
    );
    CREATE TABLE dbo.MAINTENANCE (
        MaintenanceID INT IDENTITY(1,1) PRIMARY KEY,
        AssetID INT NOT NULL REFERENCES dbo.ASSET(AssetID),
        MaintDate DATE NOT NULL DEFAULT GETDATE(),
        Problem NVARCHAR(500) NOT NULL,
        Cost DECIMAL(18,2) NOT NULL DEFAULT 0 CHECK (Cost >= 0)
    );
    CREATE TABLE dbo.APP_USER (
        UserID INT IDENTITY(1,1) PRIMARY KEY,
        Username NVARCHAR(50) NOT NULL UNIQUE,
        PasswordHash NVARCHAR(255) NOT NULL,
        CanRead BIT NOT NULL DEFAULT 0,
        CanInsert BIT NOT NULL DEFAULT 0,
        CanUpdate BIT NOT NULL DEFAULT 0,
        CanDelete BIT NOT NULL DEFAULT 0,
        EmployeeID INT NOT NULL REFERENCES dbo.EMPLOYEE(EmployeeID)
    );
    CREATE TABLE dbo.DELETED_ASSET_RECORDS (
        DeletedID INT IDENTITY(1,1) PRIMARY KEY,
        AssetID INT NOT NULL,
        TagNumber VARCHAR(40) NOT NULL,
        AssetName NVARCHAR(100) NOT NULL,
        DeletedDate DATETIME NOT NULL DEFAULT GETDATE(),
        DeletedBy NVARCHAR(50) NOT NULL
    );

    COMMIT TRANSACTION;
    PRINT 'Ten tables created.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
