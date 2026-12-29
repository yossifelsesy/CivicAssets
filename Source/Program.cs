using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.Identity;
using Microsoft.VisualBasic.FileIO;
using System.Data;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Globalization;

CultureInfo.DefaultThreadCurrentCulture = CultureInfo.InvariantCulture;
var builder = WebApplication.CreateBuilder(args);
builder.Services.ConfigureHttpJsonOptions(o => o.SerializerOptions.DictionaryKeyPolicy = null);
var app = builder.Build();
const string db = "FixedAssetManagementDB";
var config = new SqlConnectionStringBuilder(builder.Configuration.GetConnectionString("Assets"))
{
    InitialCatalog = db,
    Pooling = false,
    ConnectTimeout = 30
};
SqlConnection Open(bool master = false)
{
    var conn = new SqlConnection(new SqlConnectionStringBuilder(config.ConnectionString) { InitialCatalog = master ? "master" : db }.ConnectionString);
    try { conn.Open(); return conn; }
    catch { conn.Dispose(); throw; }
}
// Select a local SQL engine before serving any requests.
IEnumerable<string> LocalServers()
{
    if (!OperatingSystem.IsWindows()) yield break;
    using var local = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(
        @"SOFTWARE\Microsoft\Microsoft SQL Server Local DB\Installed Versions");
    if (local?.SubKeyCount > 0) yield return @"(localdb)\MSSQLLocalDB";
    using var engines = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(
        @"SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL");
    foreach (var name in engines?.GetValueNames() ?? Array.Empty<string>())
        yield return name == "MSSQLSERVER" ? "." : @".\" + name;
}
string SelectServer()
{
    var servers = LocalServers().ToArray();
    if (servers.Length == 1 && !args.Contains("--choose")) return servers[0];
    if (servers.Length == 0)
        Console.WriteLine("No SQL engine detected. Install SQL Server Express LocalDB or enter your local SQL Server name. SSMS alone is not a database engine.");
    for (int i = 0; i < servers.Length; i++) Console.WriteLine($"{i+1}. {servers[i]}");
    Console.Write("Choose a number or enter a local instance name (blank cancels): ");
    var choice = Console.ReadLine()?.Trim() ?? "";
    if (int.TryParse(choice, out var n) && n > 0 && n <= servers.Length) return servers[n-1];
    return choice;
}
bool Prepare()
{
    if (config.DataSource == "Auto" || args.Contains("--choose"))
        config.DataSource = SelectServer();
    if (string.IsNullOrWhiteSpace(config.DataSource)) return false;
    Console.WriteLine($"Connecting to {config.DataSource} using Windows authentication...");
    using var setup = Open(true);
    var existing = Query(setup, "SELECT DB_ID(@p0) AS id", db)[0]["id"] != null;
    if (!existing)
    {
        var directory = new[] { Path.Combine(AppContext.BaseDirectory, "..", "Source", "Database"),
            Path.Combine(app.Environment.ContentRootPath, "Database") }.FirstOrDefault(Directory.Exists)
            ?? throw new InvalidOperationException("Extract the entire project including Source/Database.");
        var scripts = Enumerable.Range(1, 6).Select(i =>
            Directory.GetFiles(directory, $"{i:00}_*.sql").Single()).ToArray();
        Console.Write($"No {db} on {config.DataSource}. Type CREATE to set up the sample database here: ");
        if (!string.Equals(Console.ReadLine()?.Trim(), "CREATE", StringComparison.OrdinalIgnoreCase))
            return false;
        // Claim a new database before running any scripts. A concurrent creation fails safely.
        if (config.DataSource.StartsWith(@"(localdb)\", StringComparison.OrdinalIgnoreCase))
        {
            var root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (string.IsNullOrEmpty(root)) throw new InvalidOperationException("Local application data folder unavailable.");
            var dir = Path.Combine(root, "CivicAssets", "Data", Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var prefix = Path.Combine(dir, db).Replace("'", "''");
            Execute(setup, $@"CREATE DATABASE [FixedAssetManagementDB]
                ON (NAME=N'FixedAssetManagementDB', FILENAME=N'{prefix}.mdf')
                LOG ON (NAME=N'FixedAssetManagementDB_log', FILENAME=N'{prefix}_log.ldf')");
        }
        else Execute(setup, "CREATE DATABASE [FixedAssetManagementDB]");
        foreach (var file in scripts)
        {
            Console.WriteLine(Path.GetFileName(file));
            foreach (var batch in Regex.Split(File.ReadAllText(file), @"(?im)^\s*GO\s*$"))
                if (!string.IsNullOrWhiteSpace(batch)) Execute(setup, batch);
        }
    }
    else Console.WriteLine("Existing database found. Setup scripts skipped.");
    using var check = Open();
    Query(check,"SELECT TOP 1 UserID FROM dbo.APP_USER");
    var count = Query(check,"SELECT COUNT(*) AS total FROM dbo.vw_AssetInventory")[0]["total"];
    Console.WriteLine($"Connected. Inventory records: {count}");
    return true;
}
try
{
    if (!Prepare()) { Console.WriteLine("Setup cancelled."); Environment.ExitCode = 1; return; }
}
catch (Exception e)
{
    Console.Error.WriteLine($"Database startup failed on {config.DataSource}: {e.Message}");
    Console.Error.WriteLine("Check the SQL service, permissions and selected instance. Run Windows_Fixed/server.cmd to choose another server. Existing databases are never reinstalled.");
    Environment.ExitCode = 1;
    return;
}
if (args.Contains("--install-db")) return;
var tables = new Dictionary<string, string>
{
    ["ASSET"] = "AssetID TagNumber AssetName PurchaseDate PurchasePrice Status CategoryID SupplierID LocationID",
    ["ASSIGNMENT"] = "AssignmentID AssetID EmployeeID AssignDate ReturnDate",
    ["MAINTENANCE"] = "MaintenanceID AssetID MaintDate Problem Cost",
    ["EMPLOYEE"] = "EmployeeID FirstName LastName Title DepartmentID",
    ["LOCATION"] = "LocationID Building Floor RoomNo DepartmentID",
    ["DEPARTMENT"] = "DepartmentID DepartmentName Phone",
    ["SUPPLIER"] = "SupplierID SupplierName Phone",
    ["CATEGORY"] = "CategoryID CategoryName UsefulLifeYears",
    ["APP_USER"] = "UserID Username EmployeeID CanRead CanInsert CanUpdate CanDelete",
    ["DELETED_ASSET_RECORDS"] = "DeletedID TagNumber AssetName DeletedDate DeletedBy AssetID PurchaseDate PurchasePrice Status CategoryID SupplierID LocationID"
};
var hasher = new PasswordHasher<string>();
var sessions = new Dictionary<string, (int id, string hash, DateTime until)>();
var gate = new object();
var setupKey = Convert.ToHexString(RandomNumberGenerator.GetBytes(6));
Console.WriteLine("First Admin setup code (only needed before the first account exists): " + setupKey);
var attempts = new Queue<DateTime>();
app.Use(async (ctx, next) =>
{
    if (ctx.Request.Host.Host is not ("localhost" or "127.0.0.1")) { ctx.Response.StatusCode = 400; return; }
    ctx.Response.Headers.CacheControl = "no-store";
    ctx.Response.Headers["X-Frame-Options"] = "DENY";
    ctx.Response.Headers["Content-Security-Policy"] = "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'";
    await next();
});
app.UseDefaultFiles(); app.UseStaticFiles();
app.MapPost("/api", (HttpContext h, Dictionary<string, string> input) =>
{
    if (h.Request.Headers["X-Register"] != "local") return Results.BadRequest();
    lock (gate)
    {
        try { return Results.Json(Handle(h, input)); }
        catch (SqlException e)
        {
            var message = e.Number switch
            {
                2601 or 2627 => "Duplicate value or asset already assigned.",
                547 => "Check linked records, dates, prices and required values.",
                >= 51000 and < 52000 => e.Message,
                _ => $"SQL Server error {e.Number}. Check the console and database connection."
            };
            Console.Error.WriteLine(e.Message); return Results.Json(new { error = message }, statusCode: 400);
        }
        catch (Exception e)
        {
            Console.Error.WriteLine(e.Message);
            return Results.Json(new { error = e is InvalidOperationException ? e.Message : "Invalid data or operation. Check the console." }, statusCode: 400);
        }
    }
});
// Let Windows select an unused loopback port if the usual one is occupied.
var busy = false;
using (var probe = new System.Net.Sockets.TcpListener(System.Net.IPAddress.Loopback, 5188))
{
    try { probe.Start(); }
    catch (System.Net.Sockets.SocketException) { busy = true; }
}
app.Urls.Clear();
app.Urls.Add(busy ? "http://127.0.0.1:0" : "http://127.0.0.1:5188");
app.Start();
var address = app.Urls.First();
Console.WriteLine($"Open {address} in your browser. Keep this window open. Ctrl+C stops the server.");
if (!Console.IsInputRedirected)
{
    try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(address) { UseShellExecute = true }); }
    catch (Exception) { Console.WriteLine("Open the address above manually."); }
}
app.WaitForShutdown();

object Handle(HttpContext h, Dictionary<string, string> data)
{
    string V(string k) => (data.GetValueOrDefault(k) ?? "").Trim();
    var op = V("op"); var token = h.Request.Cookies["fa_session"] ?? "";
    var now = DateTime.UtcNow;
    foreach (var k in sessions.Where(s => s.Value.until <= now).Select(s => s.Key).ToArray()) sessions.Remove(k);
    if (op == "logout") { sessions.Remove(token); h.Response.Cookies.Delete("fa_session"); return new { ok = true }; }
    using var c = Open();
    var empty = Query(c, "SELECT TOP 1 UserID FROM dbo.APP_USER").Count == 0;
    if (op == "state") return new { empty, signed = sessions.ContainsKey(token) };
    var pass = data.GetValueOrDefault("password") ?? "";
    string Hash()
    {
        Require(pass.Length is >= 10 and <= 128, "Use 10 to 128 password characters.");
        return hasher.HashPassword("", pass);
    }
    if (op == "login")
    {
        while (attempts.Count > 0 && attempts.Peek() < now.AddMinutes(-1)) attempts.Dequeue();
        Require(attempts.Count < 10, "Too many attempts. Wait one minute."); attempts.Enqueue(now);
        if (empty)
        {
            Require(V("code") == setupKey && V("username") == "Admin", "Enter Admin and the code in the server console.");
            Execute(c, @"INSERT dbo.APP_USER(Username,PasswordHash,CanRead,CanInsert,CanUpdate,CanDelete,EmployeeID)
              VALUES ('Admin',@p0,1,1,1,1,@p1)", Hash(), int.Parse(V("EmployeeID")));
        }
        var row = Query(c, "SELECT * FROM dbo.APP_USER WHERE Username=@p0", V("username")).FirstOrDefault();
        Require(row != null && pass.Length <= 128 && hasher.VerifyHashedPassword("", (string)row["PasswordHash"]!, pass) != PasswordVerificationResult.Failed, "Check username and password.");
        var key = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
        sessions.Remove(token); sessions[key] = ((int)row!["UserID"]!, (string)row["PasswordHash"]!, now.AddHours(2));
        h.Response.Cookies.Append("fa_session", key, new CookieOptions { HttpOnly = true, SameSite = SameSiteMode.Strict, Path = "/" });
        attempts.Clear(); return new { ok = true };
    }
    Require(sessions.TryGetValue(token, out var session), "Sign in again.");
    var user = Query(c, "SELECT * FROM dbo.APP_USER WHERE UserID=@p0", session.id).SingleOrDefault();
    Require(user != null && (string)user["PasswordHash"]! == session.hash, "Sign in again.");
    var name = (string)user!["Username"]!;
    var admin = name == "Admin";
    bool Can(string verb) => admin || (bool)user["Can" + verb]!;
    if (op == "info") return new { name, admin, read = Can("Read"), insert = Can("Insert"), update = Can("Update"), delete = Can("Delete"), tables = tables.Where(p => admin || p.Key != "APP_USER").ToDictionary() };
    if (op is "backup" or "restore" or "backups")
    {
        Require(admin, "Admin only."); c.Close(); using var master = Open(true);
        var defaultFolder = Query(master, "SELECT CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS nvarchar(4000)) AS folder")[0]["folder"] as string;
        var localDb = master.DataSource.StartsWith(@"(localdb)\", StringComparison.OrdinalIgnoreCase);
        var folder = defaultFolder;
        if (localDb)
        {
            var root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            Require(!string.IsNullOrWhiteSpace(root), "LocalDB backup folder unavailable. Check your Windows user profile.");
            folder = Path.Combine(root, "CivicAssets", "Backups");
        }
        if (string.IsNullOrWhiteSpace(folder))
            throw new InvalidOperationException("SQL Server did not report a default backup folder. Check the selected server and its backup configuration.");
        bool InFolder(string path, string? directory) =>
            !string.IsNullOrWhiteSpace(directory) &&
            string.Equals(Path.GetDirectoryName(path), Path.TrimEndingDirectorySeparator(directory), StringComparison.OrdinalIgnoreCase);
        string Backup()
        {
            if (localDb)
            {
                try { Directory.CreateDirectory(folder); }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
                {
                    Console.Error.WriteLine(ex);
                    throw new InvalidOperationException($"Cannot create the LocalDB backup folder at {folder}. Check write access and disk space.", ex);
                }
            }
            var path = Path.Combine(folder, "FixedAssets_" + DateTime.UtcNow.ToString("yyyyMMdd_HHmmss_fffffff") + ".bak");
            Execute(master, "BACKUP DATABASE [FixedAssetManagementDB] TO DISK=@p0 WITH COPY_ONLY,CHECKSUM", path);
            Execute(master, "RESTORE VERIFYONLY FROM DISK=@p0 WITH CHECKSUM", path); return path;
        }
        if (op == "backup") return new { file = Backup() };
        var backups = Query(master, @"SELECT DISTINCT m.physical_device_name AS FileName FROM msdb.dbo.backupset b JOIN msdb.dbo.backupmediafamily m ON b.media_set_id=m.media_set_id WHERE b.database_name=@p0 AND b.type='D' AND b.is_copy_only=1", db)
            .Select(x => x["FileName"]).OfType<string>()
            .Where(p => (InFolder(p, folder) || InFolder(p, defaultFolder)) &&
                Regex.IsMatch(Path.GetFileName(p), @"^FixedAssets_[0-9_]+\.bak$") && (!localDb || File.Exists(p)))
            .OrderDescending().ToArray();
        if (op == "backups") return backups.Select(Path.GetFileName);
        var target = backups.SingleOrDefault(p => Path.GetFileName(p) == V("file"));
        Require(target != null && V("confirm") == "RESTORE", "Select a known backup and confirm.");
        Execute(master, "RESTORE VERIFYONLY FROM DISK=@p0 WITH CHECKSUM", target!);
        var safety = Backup();
        try
        {
            Execute(master, @"ALTER DATABASE [FixedAssetManagementDB] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
                RESTORE DATABASE [FixedAssetManagementDB] FROM DISK=@p0 WITH REPLACE,RECOVERY,CHECKSUM;", target!);
        }
        finally { sessions.Clear(); Execute(master, "ALTER DATABASE [FixedAssetManagementDB] SET MULTI_USER"); }
        return new { file = safety };
    }
    Require(Can("Read"), "Read permission required.");
    if (op == "report")
    {
        object? Filter(string k) => V(k) == "" ? null : V(k);
        return V("report") switch
        {
            "Inventory" => Query(c, "SELECT TagNumber,AssetName,PurchaseDate,PurchasePrice,Status,CategoryName,SupplierName,DepartmentName,Building,Floor,RoomNo FROM dbo.vw_AssetInventory ORDER BY AssetID"),
            "Departments" => Query(c, "SELECT * FROM dbo.vw_DepartmentAssetSummary"),
            "Maintenance" => Query(c, "SELECT * FROM dbo.vw_MaintenanceSummary"),
            "Asset search" => Query(c, "EXEC dbo.usp_SearchAssets @p0,@p1,@p2", Filter("AssetName"), Filter("TagNumber"), Filter("Status")),
            "Employee history" => Query(c, "EXEC dbo.usp_SearchEmployeeAssignments @p0,@p1", Filter("FirstName"), Filter("LastName")),
            _ => throw new InvalidOperationException("Unknown report.")
        };
    }
    var table = V("table");
    Require(tables.ContainsKey(table) && (admin || table != "APP_USER"), "Access denied.");
    var cols = tables[table].Split(' '); var pk = cols[0]; var fields = cols.Skip(1).ToList();
    if (op == "list") return Query(c, $"SELECT {string.Join(',', cols)} FROM dbo.[{table}] ORDER BY {pk} DESC");
    Require(table != "DELETED_ASSET_RECORDS", "Archive is read only.");
    Require(op is "insert" or "update" or "delete" or "import", "Unknown operation.");
    Require(Can(op == "delete" ? "Delete" : op == "update" ? "Update" : "Insert"), "Permission denied.");
    int id = op is "delete" or "update" ? int.Parse(V(pk)) : 0;
    if (table == "APP_USER")
    {
        Require(id != session.id, "The Admin account is protected.");
        if (op != "delete")
        {
            Require(Regex.IsMatch(V("Username"), @"^[A-Za-z0-9._-]{2,50}$") && !V("Username").Equals("Admin", StringComparison.OrdinalIgnoreCase), "Choose another username.");
            Require(V("CanRead") == "1" || new[] { "CanInsert", "CanUpdate", "CanDelete" }.All(k => V(k) == "0"), "Grant read access before editing rights.");
            if (pass != "" || op == "insert") { fields.Add("PasswordHash"); data["PasswordHash"] = Hash(); }
        }
    }
    if (op == "delete")
    {
        if (table == "ASSET") Execute(c, "EXEC sys.sp_set_session_context @key=N'AppUsername',@value=@p0; EXEC dbo.usp_DeleteAsset @p1", name, id);
        else Execute(c, $"DELETE FROM dbo.[{table}] WHERE {pk}=@p0; IF @@ROWCOUNT=0 THROW 51011,'Record missing.',1;", id);
        return new { ok = true };
    }
    void Save(string[] values, SqlTransaction? tx)
    {
        Require(values.Length == fields.Count, "Column count mismatch.");
        var pars = fields.Select((_, i) => "@p" + i).ToArray();
        var args = values.Select((v, i) => ConvertValue(fields[i], v.Trim())).ToList();
        var sql = $"INSERT dbo.[{table}] ({string.Join(',', fields)}) VALUES ({string.Join(',', pars)})";
        if (op == "update")
        {
            sql = $"UPDATE dbo.[{table}] SET {string.Join(',', fields.Select((f, i) => f + "=" + pars[i]))} WHERE {pk}=@p{args.Count}; IF @@ROWCOUNT=0 THROW 51011,'Record missing.',1;";
            args.Add(id);
        }
        if (table == "MAINTENANCE")
        {
            // Hold the selected asset's purchase date stable until the service row is saved.
            var asset = pars[fields.IndexOf("AssetID")];
            var date = pars[fields.IndexOf("MaintDate")];
            sql = $@"SET XACT_ABORT ON;
                BEGIN TRANSACTION;
                IF EXISTS (SELECT 1 FROM dbo.ASSET WITH (HOLDLOCK)
                           WHERE AssetID = {asset} AND PurchaseDate > {date})
                    THROW 51025, 'Maintenance date cannot be before the asset purchase date.', 1;
                {sql}
                COMMIT TRANSACTION;";
        }
        using var cmd = Command(c, sql, args.ToArray()); cmd.Transaction = tx; cmd.ExecuteNonQuery();
    }
    if (op == "import")
    {
        Require(table == "ASSET" && V("csv").Length <= 1000000, "Only asset CSV files up to 1 MB.");
        using var csv = new TextFieldParser(new StringReader(V("csv").TrimStart('\uFEFF')));
        csv.SetDelimiters(","); csv.HasFieldsEnclosedInQuotes = true;
        Require(csv.ReadFields()?.SequenceEqual(fields) == true, "Use the asset template header.");
        using var tx = c.BeginTransaction(); int count = 0;
        while (!csv.EndOfData) { Require(++count <= 1000, "Maximum 1000 records."); Save(csv.ReadFields()!, tx); }
        Require(count > 0, "CSV is empty."); tx.Commit(); return new { count };
    }
    Save(fields.Select(V).ToArray(), null); return new { ok = true };
}
static object? ConvertValue(string f, string v)
{
    if (f == "ReturnDate" && v == "") return null;
    Require(v.Length > 0 && v.Length <= 500, "Check " + f);
    if (f.EndsWith("Date")) return DateTime.ParseExact(v, "yyyy-MM-dd", CultureInfo.InvariantCulture);
    if (f.EndsWith("ID") || f is "Floor" or "UsefulLifeYears") return int.Parse(v);
    if (f is "PurchasePrice" or "Cost") return decimal.Parse(v, NumberStyles.AllowDecimalPoint | NumberStyles.AllowLeadingSign);
    if (f.StartsWith("Can")) return v == "1";
    return v;
}
static void Require(bool ok, string message) { if (!ok) throw new InvalidOperationException(message); }
static SqlCommand Command(SqlConnection c, string sql, params object?[] values)
{
    var cmd = new SqlCommand(sql, c) { CommandTimeout = 180 };
    for (int i = 0; i < values.Length; i++) cmd.Parameters.AddWithValue("@p" + i, values[i] ?? DBNull.Value);
    return cmd;
}
static void Execute(SqlConnection c, string sql, params object?[] values)
{
    using var cmd = Command(c, sql, values); cmd.ExecuteNonQuery();
}
static List<Dictionary<string, object?>> Query(SqlConnection c, string sql, params object?[] values)
{
    using var cmd = Command(c, sql, values); using var reader = cmd.ExecuteReader();
    var rows = new List<Dictionary<string, object?>>();
    while (reader.Read())
    {
        var row = new Dictionary<string, object?>();
        for (int i = 0; i < reader.FieldCount; i++)
        {
            var val = reader.GetValue(i); row[reader.GetName(i)] = val switch
            {
                DBNull => null,
                DateTime d => d.ToString(reader.GetName(i) == "DeletedDate" ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"),
                _ => val
            };
        }
        rows.Add(row);
    }
    return rows;
}

