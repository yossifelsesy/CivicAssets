"use strict";
const $ = (s) => document.querySelector(s),
  root = $("#root"),
  modal = $("#modal");
const esc = (x) =>
  String(x ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ],
  );
const names = {
  Home: "Overview",
  ASSET: "Assets",
  ASSIGNMENT: "Assignments",
  MAINTENANCE: "Maintenance",
  EMPLOYEE: "Employees",
  LOCATION: "Locations",
  DEPARTMENT: "Departments",
  SUPPLIER: "Suppliers",
  CATEGORY: "Categories",
  DELETED_ASSET_RECORDS: "Deletion archive",
  APP_USER: "Users & access",
  Reports: "Reports",
  Backups: "Backup & restore",
};
const label = (s) => s.replace(/([a-z])([A-Z])/g, "$1 $2");
const options = (pairs, val) =>
  pairs
    .map(
      ([k, s]) =>
        '<option value="' +
        esc(k) +
        '" ' +
        (String(k) === String(val) ? "selected" : "") +
        ">" +
        esc(s) +
        "</option>",
    )
    .join("");
const logo = '<div class="logo"><b>◈</b> Civic Assets</div>';
const money = (x) =>
  Number(x).toLocaleString("en-US", { maximumFractionDigits: 2 });
let me,
  page,
  rows,
  shown,
  timeout,
  report = "Inventory";
const reports = {
  Inventory: [],
  Departments: [],
  Maintenance: [],
  "Asset search": ["AssetName", "TagNumber", "Status"],
  "Employee history": ["FirstName", "LastName"],
};
function toast(msg) {
  clearTimeout(timeout);
  $("#toast").textContent = msg;
  timeout = setTimeout(() => ($("#toast").textContent = ""), 6500);
}
function fail(e) {
  if (modal.open) $("#error").textContent = e.message;
  else toast(e.message);
}
window.onunhandledrejection = (e) => fail(e.reason);
async function api(op, fields = {}) {
  const r = await fetch("/api", {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Register": "local" },
    body: JSON.stringify({ ...fields, op }),
  });
  const x = await r.json();
  if (!r.ok) {
    if (x.error === "Sign in again.") location.reload();
    throw Error(x.error || "Request failed");
  }
  return x;
}
const button = (text, id, style = "") =>
  '<button type="button" class="' +
  style +
  '" id="' +
  id +
  '">' +
  text +
  "</button>";
const bind = (id, fn) => {
  const el = document.getElementById(id);
  if (el) el.onclick = fn;
};
async function start() {
  const state = await api("state");
  if (!state.signed) {
    root.innerHTML =
      '<div class="login"><section>' +
      logo +
      '<h1>Public property.<br><span>Clear records.</span></h1><div>INSTITUTIONAL ASSET REGISTER &nbsp; / &nbsp; 01</div></section><form id="login"><h1>' +
      (state.empty ? "Create Admin" : "Welcome back") +
      "</h1><p>" +
      (state.empty
        ? "Use the setup code from the server console. Link Admin to an existing employee."
        : "Sign in to the asset register.") +
      '</p><label>Username<input required name="username" autocomplete="username" ' +
      (state.empty ? 'value="Admin" readonly' : "") +
      "></label>" +
      (state.empty
        ? '<label>Setup code<input name="code" required></label><label>Employee ID<input type="number" name="EmployeeID" required value="1"></label>'
        : "") +
      '<label>Password<input name="password" required type="password" placeholder="At least 10 characters" minlength="10"></label><button class="primary">' +
      (state.empty ? "Create Admin" : "Sign in") +
      "</button></form></div>";
    $("#login").onsubmit = async (e) => {
      e.preventDefault();
      await api("login", Object.fromEntries(new FormData(e.target)));
      start();
    };
    return;
  }
  me = await api("info");
  let nav = logo;
  function group(title, keys) {
    nav +=
      "<small>" +
      title +
      "</small>" +
      keys.map((k) => button(names[k], "nav" + k)).join("");
  }
  if (me.read) {
    group("Workspace", ["Home", "ASSET", "ASSIGNMENT", "MAINTENANCE"]);
    group("Directory", [
      "EMPLOYEE",
      "DEPARTMENT",
      "LOCATION",
      "CATEGORY",
      "SUPPLIER",
    ]);
    group("Insights", ["Reports", "DELETED_ASSET_RECORDS"]);
    if (me.admin) group("Administration", ["APP_USER", "Backups"]);
  }
  root.innerHTML =
    "<aside>" +
    nav +
    '</aside><div class="content"><header><small>Public institution &nbsp; / &nbsp; Asset register</small><div class="actions">' +
    esc(me.name) +
    " " +
    button("Sign out", "exit") +
    '</div></header><div id="body"></div></div>';
  bind("exit", async () => {
    await api("logout");
    location.reload();
  });
  for (const k in names) bind("nav" + k, () => go(k));
  if (me.read) go("Home");
  else
    $("#body").textContent =
      "Your account has no data access. Please contact Admin.";
}
const list = (table) => api("list", { table });
async function go(k) {
  page = k;
  document
    .querySelectorAll("aside button")
    .forEach((b) => b.classList.toggle("on", b.id === "nav" + k));
  $("#body").innerHTML =
    '<div class="row"><h1>' +
    names[k] +
    '</h1><div class="actions" id="tools"></div></div><section id="panel"></section>';
  const p = $("#panel");
  if (k === "Home") {
    const a = await api("report", { report: "Inventory" }),
      d = await api("report", { report: "Departments" });
    const sum = a.reduce((v, r) => v + r.PurchasePrice, 0);
    const metrics = [
      ["Total assets", a.length],
      ["Purchase value", money(sum)],
      ["On assignment", a.filter((r) => r.Status === "Assigned").length],
      ["In maintenance", a.filter((r) => r.Status === "Maintenance").length],
    ];
    const bars = (items) =>
      items
        .map(
          ([l, v], i) =>
            '<div class="row">' +
            esc(l) +
            "<b>" +
            v +
            '</b></div><div class="track"><div style="background:' +
            ["#127e74", "#316cad", "#cd8738", "#8095a8"][i % 4] +
            ";width:" +
            (100 * v) / Math.max(1, a.length) +
            '%"></div></div>',
        )
        .join("");
    p.innerHTML =
      '<p>Current allocation and acquisition value across all locations</p><div class="grid metrics">' +
      metrics
        .map(
          ([l, v]) =>
            '<div class="card"><small>' +
            l +
            '</small><b class="metric">' +
            v +
            "</b></div>",
        )
        .join("") +
      '</div><div class="grid"><div class="card"><h2>Asset status</h2>' +
      bars(
        ["Available", "Assigned", "Maintenance", "Retired"].map((s) => [
          s,
          a.filter((r) => r.Status === s).length,
        ]),
      ) +
      '</div><div class="card"><h2>Assets by department</h2>' +
      bars(d.map((r) => [r.DepartmentName, r.AssetCount])) +
      '</div></div><div class="card"><div class="row"><h2>Inventory preview</h2>' +
      button("View assets", "all") +
      '</div><div class="scroll" id="out"></div></div>';
    bind("all", () => go("ASSET"));
    draw(
      a
        .slice(-5)
        .reverse()
        .map(({ TagNumber, AssetName, DepartmentName, RoomNo, Status }) => ({
          TagNumber,
          AssetName,
          DepartmentName,
          RoomNo,
          Status,
        })),
      false,
    );
    return;
  }
  if (k === "Backups") {
    const files = await api("backups");
    p.innerHTML =
      '<div class="card"><h2>Database backup</h2><p>LocalDB saves verified copies in %LOCALAPPDATA%\\CivicAssets\\Backups. Other SQL Server instances use their default backup folder.</p>' +
      button("Backup", "backup", "primary") +
      '</div><div class="card"><h2>Restore a saved copy</h2><p>This replaces the entire database, including users. All sessions will end. A safety backup runs first. Times are UTC.</p><label>Backup file<select id="file">' +
      options(files.map((f) => [f, f])) +
      "</select></label>" +
      button("Restore", "restore", "danger") +
      "</div>";
    bind("backup", async () => {
      const r = await api("backup");
      await go(k);
      toast("Verified: " + r.file);
    });
    bind("restore", async () => {
      const file = $("#file").value;
      if (
        file &&
        prompt("Overwrite the database with " + file + "? Type RESTORE") ===
          "RESTORE"
      ) {
        const r = await api("restore", { file, confirm: "RESTORE" });
        alert("Restored. Safety copy: " + r.file);
        location.reload();
      }
    });
    return;
  }
  if (k === "Reports") {
    p.innerHTML =
      '<div class="card"><div class="actions" id="tabs">' +
      Object.keys(reports)
        .map((s, i) =>
          button(s, "tab" + i, "tab " + (s === report ? "active" : "")),
        )
        .join("") +
      '</div><hr class="noprint" style="border:0;border-top:1px solid #dde6ed;margin:20px 0"><form id="filters">' +
      reports[report]
        .map((f) => "<label>" + label(f) + '<input name="' + f + '"></label>')
        .join("") +
      (reports[report].length
        ? '<button class="primary">Search</button>'
        : "") +
      '</form><br><h2 id="caption"></h2><div class="scroll" id="out"></div></div>';
    $("#tools").innerHTML = button("Print / Save PDF", "pdf", "primary");
    bind("pdf", () => window.print());
    Object.keys(reports).forEach((v, i) =>
      bind("tab" + i, () => {
        report = v;
        go(k);
      }),
    );
    const run = async () => {
      let values = Object.fromEntries(new FormData($("#filters")));
      let data = await api("report", { report, ...values });
      p.querySelector("#caption").textContent =
        report +
        "  /  " +
        data.length +
        " records  " +
        Object.values(values).join(" ");
      draw(data, false);
    };
    $("#filters").onsubmit = (e) => {
      e.preventDefault();
      run();
    };
    await run();
    return;
  }
  rows = await list(k);
  const asset = k === "ASSET";
  $("#tools").innerHTML =
    (asset
      ? button("Export CSV", "export") +
        (me.insert
          ? button("Import CSV", "import") +
            '<input hidden id="csv" type="file" accept=".csv">'
          : "")
      : "") +
    (me.insert && k !== "DELETED_ASSET_RECORDS"
      ? button("+ Add record", "add", "primary")
      : "");
  p.innerHTML =
    '<div class="card"><div class="row"><input id="query" placeholder="Filter records…" type="search"><small id="count"></small></div><div id="out" class="scroll"></div></div>';
  $("#query").oninput = () =>
    draw(
      rows.filter((r) =>
        Object.values(r)
          .join(" ")
          .toLowerCase()
          .includes($("#query").value.toLowerCase()),
      ),
      true,
    );
  bind("add", () => edit());
  bind("export", exportCsv);
  bind("import", () => $("#csv").click());
  if ($("#csv"))
    $("#csv").onchange = async (e) => {
      const file = e.target.files[0];
      e.target.value = "";
      if (file && confirm("Insert all rows from " + file.name + "?")) {
        let x = await api("import", { table: k, csv: await file.text() });
        await go(k);
        toast("Imported " + x.count + " assets");
      }
    };
  draw(rows, true);
}
function draw(data, editable) {
  shown = data;
  if ($("#count")) $("#count").textContent = data.length + " records";
  const out = $("#out");
  if (!data.length) {
    out.innerHTML = "<p>No records found.</p>";
    return;
  }
  const can =
    editable && page !== "DELETED_ASSET_RECORDS" && (me.update || me.delete);
  const keys = Object.keys(data[0]);
  out.innerHTML =
    "<table><thead><tr>" +
    (can ? "<th>Actions</th>" : "") +
    keys.map((k) => "<th>" + label(k) + "</th>").join("") +
    "</tr></thead><tbody>" +
    data
      .map(
        (r, i) =>
          "<tr>" +
          (can
            ? "<td>" +
              (page === "APP_USER" && r.Username === "Admin"
                ? "Protected"
                : (me.update ? button("Edit", "e" + i) : "") +
                  (me.delete ? button("Delete", "d" + i, "danger") : "")) +
              "</td>"
            : "") +
          keys
            .map(
              (k) =>
                "<td>" +
                (k === "Status"
                  ? '<span class="pill ' +
                    esc(r[k]) +
                    '">' +
                    esc(r[k]) +
                    "</span>"
                  : typeof r[k] === "boolean"
                    ? r[k]
                      ? "Yes"
                      : "No"
                    : esc(r[k] ?? "—")) +
                "</td>",
            )
            .join("") +
          "</tr>",
      )
      .join("") +
    "</tbody></table>";
  if (can)
    data.forEach((r, i) => {
      bind("e" + i, () => edit(r));
      bind("d" + i, async () => {
        if (
          confirm("Delete record #" + r[keys[0]] + " from " + names[page] + "?")
        ) {
          await api("delete", { table: page, [keys[0]]: String(r[keys[0]]) });
          await go(page);
          toast("Record deleted");
        }
      });
    });
}
function exportCsv() {
  const cols = me.tables.ASSET.split(" ").slice(1);
  const quote = (v) =>
    '"' +
    String(v)
      .replace(/^[=+@-]/, "'$&")
      .replaceAll('"', '""') +
    '"';
  const csv = [
    cols.join(","),
    ...shown.map((r) => cols.map((k) => quote(r[k])).join(",")),
  ].join("\r\n");
  const a = document.createElement("a");
  a.href = URL.createObjectURL(
    new Blob(["\uFEFF" + csv], { type: "text/csv" }),
  );
  a.download = "Assets.csv";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
}
const links = {
  EmployeeID: ["EMPLOYEE", "FirstName", "LastName"],
  DepartmentID: ["DEPARTMENT", "DepartmentName"],
  AssetID: ["ASSET", "TagNumber", "AssetName"],
  LocationID: ["LOCATION", "Building", "RoomNo"],
  SupplierID: ["SUPPLIER", "SupplierName"],
  CategoryID: ["CATEGORY", "CategoryName"],
};
async function edit(r) {
  const k = page,
    [pk, ...fields] = me.tables[k].split(" ");
  let html = "";
  for (const f of fields) {
    const v = r?.[f] ?? "";
    let control;
    if (links[f]) {
      const [source, ...attrs] = links[f],
        data = await list(source);
      control =
        '<select required name="' +
        f +
        '"><option value="">Choose…</option>' +
        options(
          data.map((row) => [
            row[f],
            row[f] + " · " + attrs.map((a) => row[a]).join(" "),
          ]),
          v,
        ) +
        "</select>";
    } else if (f === "Status") {
      control =
        '<select name="Status">' +
        options(
          (v === "Assigned"
            ? ["Assigned"]
            : ["Available", "Maintenance", "Retired"]
          ).map((s) => [s, s]),
          v,
        ) +
        "</select>";
    } else if (f.startsWith("Can")) {
      html +=
        '<label class="check"><input type="checkbox" value="1" name="' +
        f +
        '" ' +
        (v || (!r && f === "CanRead") ? "checked" : "") +
        ">" +
        label(f) +
        "</label>";
      continue;
    } else {
      const type = f.endsWith("Date")
        ? "date"
        : /Price|Cost|Floor|Years/.test(f)
          ? "number"
          : "text";
      control =
        '<input name="' +
        f +
        '" type="' +
        type +
        '" value="' +
        esc(v) +
        '" ' +
        (f === "ReturnDate" ? "" : "required") +
        (/Price|Cost/.test(f) ? ' step=".01" min="0"' : "") +
        ">";
    }
    html += "<label>" + label(f) + control + "</label>";
  }
  if (k === "APP_USER")
    html +=
      "<label>Password" +
      (r ? " (blank keeps current)" : "") +
      '<input name="password" minlength="10" type="password" autocomplete="new-password" ' +
      (r ? "" : "required") +
      "></label>";
  modal.innerHTML =
    "<h2>" +
    (r ? "Edit" : "New record") +
    " / " +
    names[k] +
    '</h2><form id="record"><div class="grid">' +
    html +
    '</div><div id="error" class="err"></div><div class="actions"><button class="primary">Save record</button>' +
    button("Cancel", "cancel") +
    "</div></form>";
  bind("cancel", () => modal.close());
  modal.showModal();
  $("#record").onsubmit = async (e) => {
    e.preventDefault();
    const data = Object.fromEntries(new FormData(e.target));
    for (const f of fields) if (f.startsWith("Can") && !data[f]) data[f] = "0";
    if (r) data[pk] = String(r[pk]);
    await api(r ? "update" : "insert", { table: k, ...data });
    modal.close();
    await go(k);
    toast("Record saved");
  };
}
start().catch((e) => {
  root.innerHTML =
    '<div class="connect card"><h1>Could not open the register</h1><p>' +
    esc(e.message) +
    "</p><p>Check the database service named in the console. Use Windows_Fixed/server.cmd to choose a different instance.</p>" +
    button("Retry", "retry", "primary") +
    "</div>";
  bind("retry", () => location.reload());
});
