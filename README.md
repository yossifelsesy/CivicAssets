# Civic Assets

Project 19 · Fixed asset management for a public institution

[Project report](FixedAsset_Report.pdf) · [Setup and demonstration](START_HERE.txt) · [ER diagram](ER_Diagram.pdf) · [Database schema](Database_Schema.pdf) · [Sample export](Example_Employee_Report.pdf)

The application tracks asset purchases, employee assignments, maintenance costs and retirement. It includes five reports, permissions, CSV exchange, deletion history and database recovery.

## Run on Windows

Use Windows x64, ASP.NET Core Runtime 8 and a local SQL Server instance. Follow [START_HERE.txt](START_HERE.txt). Use Windows_Fixed/1_INSTALL.cmd only for a fresh demonstration database. Launch with Windows_Fixed/2_START.cmd and open http://127.0.0.1:5188.

## Source

The [ASP.NET Core project](Source/FixedAssets.csproj) targets .NET 8. The [SQL scripts](Source/Database) and [sample asset file](Source/Samples/Assets.csv) accompany the browser interface. Use the .NET 8 SDK to rebuild from source.
