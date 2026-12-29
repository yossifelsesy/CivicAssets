@echo off
set "instance="
echo Type your local SQL Server name exactly as in SSMS.
echo Examples: .\SQLEXPRESS  or  localhost  or  (localdb)\MSSQLLocalDB
set /p "instance=Server [press Enter for .\SQLEXPRESS]: "
if not defined instance set "instance=.\SQLEXPRESS"
set "ConnectionStrings__Assets=Server=!instance!;Initial Catalog=FixedAssetManagementDB;Integrated Security=True;Encrypt=True;TrustServerCertificate=True"
