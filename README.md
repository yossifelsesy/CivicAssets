# Civic Assets

Project 19 · Fixed asset management for a public institution

[Project report](FixedAsset_Report.pdf) · [Setup and demonstration](START_HERE.txt) · [ER diagram](ER_Diagram.pdf) · [Database schema](Database_Schema.pdf) · [Sample export](Example_Employee_Report.pdf)

The application tracks asset purchases, employee assignments, maintenance costs and retirement. It includes five reports, permissions, CSV exchange, deletion history and database recovery.

## Start on a Windows x64 computer

1. Choose **Code → Download ZIP** and extract the complete folder. Keep `Source` and `Windows_Fixed` together.
2. Check that the PC has the [ASP.NET Core 8 Runtime for Windows x64](https://dotnet.microsoft.com/en-us/download/dotnet/8.0) and a local SQL Server engine. [SQL Server Express LocalDB](https://learn.microsoft.com/en-us/sql/database-engine/configure-windows/sql-server-express-localdb) is recommended. SSMS alone is insufficient. No development tools are needed.
3. Double-click **START.cmd**. If prompted, select your SQL instance. If the demo database is missing, check the instance name and type **CREATE** once. This runs the included SQL scripts and requires database creation rights.
4. Keep the console open. Use the browser tab that opens or copy the address displayed in the console. The app selects another port if 5188 is occupied.
5. On a new installation, register **Admin** with the setup code printed in the console, employee ID **1** and a password of your choice (10–128 characters). The dashboard should show **10 assets** with a combined value of **204,000**.

For future sessions, run **START.cmd** and use the same instance and account. Each installation keeps its own data. No shared credentials or database files are included. Existing databases skip setup. To select a different local SQL instance, run **Windows_Fixed/server.cmd**. See [START_HERE.txt](START_HERE.txt) for the demonstration sequence.

## Verification

A clean SQL Server 2019 LocalDB instance on Windows was used to verify cancellation, schema creation, seeded inventory, Admin registration, repeat login and startup with port 5188 occupied. The Windows executable requires the runtimes above. It is not a native macOS or Linux build.

## Source

The [ASP.NET Core project](Source/FixedAssets.csproj) targets .NET 8. The [SQL scripts](Source/Database) and [sample asset file](Source/Samples/Assets.csv) accompany the browser interface. Use the .NET 8 SDK to rebuild from source.

