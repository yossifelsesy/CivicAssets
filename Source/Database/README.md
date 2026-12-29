# Fixed Asset Management System — Project 19
## SQL Server database handoff

### Read this first — installation and handoff

This package contains the database implementation based on the existing 10-table design and the sample data prepared for the project. Choose the appropriate installation path below.

**If you already have the project's database:**

1. Open SQL Server Management Studio (SSMS) and connect to your SQL Server instance.
2. Back up the existing database first (Databases > FixedAssetManagementDB > Tasks > Back Up).
3. Open and execute `00_Check_Current_Database.sql`. Verify that all ten tables are present and that the final two result sets are empty. Resolve any errors or inconsistencies before continuing.
4. Execute scripts 03, 04 and 05 in order, one at a time. Check that each script completes successfully before moving on. **Do not execute scripts 01 or 02 on your existing database.**
5. Execute script 06 to verify the reports and test the triggers. The script rolls back its test changes, but gaps may remain in IDENTITY values. This is expected.
6. Share this ZIP package with your teammate after the verification succeeds. Do not share personal data or passwords.

**If your teammate is setting up a new database:**

1. Execute scripts 01 and 02 in order, once, on a new database.
2. Execute scripts 03, 04 and 05, then run script 06 to verify the installation.
3. Connect the application to FixedAssetManagementDB. Do not assume fixed numeric identifiers such as CategoryID=2; retrieve the actual IDs from the database.

If SSMS reports an error, stop and review the error message before proceeding. Do not delete or recreate existing tables. Scripts 03–05 are designed to be rerun after errors are resolved, using consistent names for indexes, views, procedures and triggers. They are not a substitute for a backup.

### Scope and decisions

- The package is a **database-only implementation** for SQL Server. It does not contain the frontend or a deployed backend.
- No live SQL Server was available for execution during preparation. Verify using 06 in SSMS before submission. Script 00 can help detect differences in the existing schema.
- The fresh schema matches the negotiated logical design. Phone values are fictional demo values; the first department's demo number was replaced with a consistent placeholder. The existing database is not changed by this seed script unless it is deliberately run on empty tables.
- In the fresh schema PurchaseDate must be supplied explicitly; it is not silently generated as today. The existing database's defaults are not overwritten by the migration.
- We extended DELETED_ASSET_RECORDS with PurchaseDate, PurchasePrice, Status, CategoryID, SupplierID, LocationID. All new deleted asset snapshots retain all source fields. The new archive fields are nullable only to preserve compatibility with any prior archive records. Update the ER/schema documentation to show the added fields. The archive has no foreign keys.
- Physical asset deletion is allowed only when no assignment or maintenance record references that asset. Retire assets with history instead. This intentionally protects historical records; no cascade deletion of history.
- One active assignment per asset, enforced by a filtered unique index. The assignment trigger sets Status to Assigned when active and Available when the last active assignment is returned/removed. Use Maintenance/Retired when the asset is not assigned. Do not set Assigned manually; use ASSIGNMENT.
- The assignment trigger validates dates relative to purchase; the asset trigger rejects purchase-date changes conflicting with prior assignment/maintenance. New maintenance entries should also be checked by the backend (MaintDate cannot precede PurchaseDate).
- No APP_USER account or password is seeded. The backend developer must choose a password hashing scheme supported by their own framework, bootstrap Admin securely, and enforce permissions on every endpoint.

### Files

| File | Purpose |
|---|---|
| 00_Check_Current_Database.sql | Read-only current schema and consistency check |
| 01_Create_Fresh_Database.sql | 10-table schema for a fresh installation |
| 02_Seed_Fresh_Database.sql | Demo records for 8 tables, resolves foreign keys from actual names |
| 03_Indexes_And_Archive.sql | Indexes, archive snapshot columns |
| 04_Reports_And_Procedures.sql | 3 views, 2 parameterized report procedures, delete procedure |
| 05_Triggers.sql | 3 DML triggers |
| 06_Verify_And_Test.sql | Counts, object verification, report output, rolled-back trigger tests |

### Backend integration contract

Database: `FixedAssetManagementDB`. All tables and database objects use the dbo schema.
Use parameterized SQL calls with the database driver (no SQL built by concatenating user input). Configure a least-privileged service account through the normal SQL Server/admin workflow; do not share admin credentials. A local dev connection may use Windows integrated authentication; the exact connection string depends on the teammate's driver and SQL Server instance.

#### Five reports

| # | SQL source | UI fields |
|---|---|---|
| 1 | SELECT * FROM dbo.vw_AssetInventory | Full inventory including category, supplier, location, department |
| 2 | SELECT * FROM dbo.vw_DepartmentAssetSummary | Department, asset count, total purchase value, status counts |
| 3 | SELECT * FROM dbo.vw_MaintenanceSummary | Asset, maintenance count, total maintenance cost, last date |
| 4 | EXEC dbo.usp_SearchAssets | Asset name, tag and/or status filters |
| 5 | EXEC dbo.usp_SearchEmployeeAssignments | Employee first/last name filters; assignment history |

Examples in SSMS:

```sql
SELECT * FROM dbo.vw_AssetInventory ORDER BY AssetID;
SELECT * FROM dbo.vw_DepartmentAssetSummary ORDER BY AssetCount DESC;
SELECT * FROM dbo.vw_MaintenanceSummary ORDER BY TotalMaintenanceCost DESC;
EXEC dbo.usp_SearchAssets @AssetName=N'Laptop', @Status='Assigned';
EXEC dbo.usp_SearchEmployeeAssignments @FirstName=N'Ali', @LastName=N'Yilmaz';
```

Pass NULL when a text field is unused. Search procedures use substring matches. For the demo dataset before extra changes: 5 departments, 5 categories, 5 suppliers, 5 employees, 6 locations, 10 assets, 6 assignments (3 active), 5 maintenance records; total purchase value 204000.00, total maintenance cost 9000.00.

#### Assignment flow and delete flow

- Insert new ASSET with Status Available/Maintenance/Retired, as appropriate. To make it Assigned, INSERT an active ASSIGNMENT with ReturnDate NULL. For returns, UPDATE the assignment's ReturnDate. The triggers synchronize status automatically.
- Use the application's authenticated principal, not a value supplied by a browser, as the actor. On the **same physical SQL connection** as the delete request, set the session context:

```sql
-- SSMS illustration only; backend binds the username as a parameter.
EXEC sys.sp_set_session_context @key=N'AppUsername', @value=N'Admin';
EXEC dbo.usp_DeleteAsset @AssetID=123; -- replace 123 with a verified, authorized ID
EXEC sys.sp_set_session_context @key=N'AppUsername', @value=NULL;
```

Always clear/reinitialize this context in connection cleanup (including errors). If a direct SSMS operation does not set it, the archive records ORIGINAL_LOGIN() truncated to fit. The session context is audit metadata, not authorization. For an asset with history, show the database message and offer retirement instead. Never delete its history just to bypass the guard.

#### Users & permissions

`APP_USER` columns: UserID, Username, PasswordHash, CanRead, CanInsert, CanUpdate, CanDelete, EmployeeID.
- Use your framework's adaptive password hashing such as its recommended Argon2id/bcrypt/PBKDF2 implementation; use the encoded salted hash string, not plaintext and not a raw unsalted SHA hash.
- Secure bootstrap: insert the Admin record from a trusted server-side initialization path, with a valid linked employee and all four permission bits set to 1. No preconfigured password is included.
- Admin alone can manage application users and their permission bits. Enforce these privileges server-side for every request, not only by hiding buttons. Derive the logged-in user's identity on the server.
- No ordinary application user should be able to update/delete archive records or issue arbitrary SQL. SQL Server service permissions and the application permissions are separate.
- SQL Server filtered index requires the standard session settings: ANSI_NULLS, ANSI_PADDING, ANSI_WARNINGS, ARITHABORT, CONCAT_NULL_YIELDS_NULL, QUOTED_IDENTIFIER ON and NUMERIC_ROUNDABORT OFF for modifying data. Set/verify these in the backend driver's initialization.

#### Remaining application-level features from the assignment

- Display the five report sources in a grid, with text-box parameters for reports 4 and 5.
- Export the **currently displayed report** to at least one required format: PDF, DOC or XLS/XLSX; implement export in the app and test it.
- Import and export CSV/TXT/XLS data for the scenario. Import must validate headers, field types, dates, identities, status and foreign keys, use parameterized inserts and a transaction, and actually persist records into a table (not just show a grid). A practical CSV schema is ASSET columns without AssetID; resolve category/supplier/location by validated IDs or unique human-readable keys. Insert unassigned assets according to the trigger rules. Display row validation errors.
- Admin-only Backup and Restore buttons. Execute backup under controlled server permissions to an allowed server-side directory; use a unique file per backup. Restore mode must require explicit confirmation, block other writes during restore, validate the backup, and handle active connections. Test restore in a separate database first, not by overwriting the only production copy. Use safe server configuration and never construct arbitrary filesystem paths from visitor input.
- Document ER diagram, final relational schema including archive fields, tables, trigger and procedure source, screenshots of all five reports, authorization, import/export, backup/restore and demo steps. Submit project source according to instructor's instructions.

### Requirements coverage

| Instructor requirement | Status |
|---|---|
| SQL Server, at least 4 tables | 10-table scripts provided; existing database already created |
| Keys, types, auto increments, constraints, defaults | Included |
| Appropriate indexes | Included in 03 |
| At least 3 triggers with FOR and INSTEAD OF and at least 2 operations | 3 triggers in 05; INSERT, UPDATE, DELETE |
| 5 report sources, at least 2 stored procedures with parameters | 3 views + 2 procedures in 04 |
| Delete archive | Full asset snapshot in 03/05; delete procedure in 04 |
| Application report screens/export, CRUD, auth, import/export, backup/restore | Backend/frontend teammate must implement |
| Verification and documentation | Script 06 provided; run on live SQL Server and gather screenshots |

