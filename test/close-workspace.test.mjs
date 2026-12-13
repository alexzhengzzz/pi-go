// Closing a workspace from the phone must remove it from the host's project list
// (via the host), forget the phone-side grant, and drop it from the next listing.
import assert from "node:assert/strict";
import { mkdtemp, mkdir, rm, readFile, realpath, rename, stat, utimes, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { localRequest } from "../host/bridge/local-ipc.mjs";
import { createDaemonHost } from "../host/daemon/host.mjs";
import { WorkspaceRegistry } from "../host/daemon/registry.mjs";
import { ScheduleService } from "../host/daemon/schedules.mjs";
import { TaskService } from "../host/daemon/tasks.mjs";

const project = new URL("../", import.meta.url).pathname;
const profile = "a".repeat(64);

function fakeWorker(context, ipc, { id, cwd, idle, name, agent }) {
  const path = join(ipc, `w-${process.pid}-${Math.random().toString(16).slice(2, 10)}.sock`);
  const session = { id, cwd, name, idle, agent, queued: false,
    acceptsImage: true, model: { provider: "pi-go-test", id: "fixture", name: "Fixture" } };
  const server = createServer(async (req, res) => {
    const reply = (status, data) => { res.writeHead(status, { "Content-Type": "application/json" }); res.end(JSON.stringify(data)); };
    const pathname = new URL(req.url ?? "/", "http://pi-go").pathname;
    if (req.method === "GET" && (["/session", "/chat", "/session/snapshot"].includes(pathname))) {
      return reply(200, pathname === "/session" ? { session } : { session, messages: [], liveText: "", historyCursor: undefined });
    }
    reply(404, { error: "not_found" });
  });
  const stop = () => new Promise((resolve) => { server.closeAllConnections(); server.close(() => resolve()); });
  const ready = new Promise((resolve) => server.listen(path, () => resolve(path)));
  context.after(async () => { await stop(); });
  return { ready, close: stop };
}

// A test host that records close requests and shuts the matching fake workers down,
// mirroring how removing a workspace stops its Pi processes.
function fakeHost(context, ipc, workers, onClosed, onCreated) {
  const path = join(ipc, `host-${process.pid}.sock`);
  const closed = [];
  const server = createServer(async (req, res) => {
    const reply = (status, data) => { res.writeHead(status, { "Content-Type": "application/json" }); res.end(JSON.stringify(data)); };
    if (req.method === "GET" && req.url === "/health") return reply(200, { protocol: "pi-go-desktop-host/1", profile, canCreateWorkspace: Boolean(onCreated) });
    if (req.method !== "POST") return reply(404, { error: "not_found" });
    let body = "";
    for await (const chunk of req) body += chunk;
    const input = JSON.parse(body || "{}");
    if (req.url === "/authorize") return reply(200, { cwd: input.cwd, profile });
    if (req.url === "/catalog") return reply(200, { sessions: [] });
    if (req.url === "/projects") return reply(200, { projects: [] });
    if (req.url === "/create-workspace" && onCreated) return reply(200, onCreated(input));
    if (req.url === "/close-workspace") {
      closed.push(input.cwd);
      if (onClosed?.(input, reply)) return;
      await Promise.all(workers.filter((worker) => worker.cwd === input.cwd).map((worker) => worker.close()));
      return reply(200, { closed: true, cwd: input.cwd });
    }
    reply(404, { error: "not_found" });
  });
  const stop = () => new Promise((resolve) => { server.closeAllConnections(); server.close(() => resolve()); });
  const ready = new Promise((resolve) => server.listen(path, () => resolve(path)));
  context.after(async () => { await stop(); });
  return { ready, closed, stop };
}

async function pairBroker(context, ipc, port) {
  const bridge = spawn(process.execPath, [join(project, "host/bridge/broker.mjs"), String(port)], { env: { ...process.env, PIGO_IPC_DIR: ipc } });
  context.after(async () => {
    await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/stop").catch(() => bridge.kill());
    await once(bridge, "exit").catch(() => {});
  });
  const admin = join(ipc, `bridge-${port}.sock`);
  let issued;
  for (let attempt = 0; attempt < 60 && !issued; attempt++) {
    issued = await localRequest(admin, "POST", "/ticket").catch(() => undefined);
    if (!issued) await new Promise((resolve) => setTimeout(resolve, 50));
  }
  assert.equal(issued?.status, 200);
  const config = JSON.parse(await readFile(issued.data.file, "utf8"));
  const paired = await fetch(`${config.url}/pair`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ ticket: config.ticket }) });
  const { token } = await paired.json();
  const headers = { authorization: `Bearer ${token}` };
  const post = async (route, value, useHeaders = headers) => {
    const response = await fetch(`${config.url}${route}`, { method: "POST", headers: { ...useHeaders, "content-type": "application/json" }, body: JSON.stringify(value) });
    return { status: response.status, data: await response.json() };
  };
  const get = async (route) => (await fetch(`${config.url}${route}`, { headers })).json();
  return { config, headers, post, get };
}

async function reservePort() {
  const reservation = createServer().listen(0, "127.0.0.1");
  await once(reservation, "listening");
  const { port } = reservation.address();
  await new Promise((resolve) => reservation.close(resolve));
  return port;
}

test("creating a space requires pairing, computer access and host support", { timeout: 30000 }, async (context) => {
  const ipc = await mkdtemp(join(tmpdir(), "pigo-create-"));
  context.after(async () => { await rm(ipc, { force: true, recursive: true }); });
  const port = await reservePort();
  const requests = [];
  const host = fakeHost(context, ipc, [], undefined, (input) => {
    requests.push(input);
    return { cwd: join(ipc, input.name) };
  });
  await host.ready;
  const phone = await pairBroker(context, ipc, port);
  const input = { name: "测试 空间" };

  assert.equal((await phone.post("/create-workspace", input, {})).status, 401);
  assert.equal((await phone.get("/sessions")).canCreateWorkspace, false);
  assert.deepEqual(await phone.post("/create-workspace", input), { status: 403, data: { error: "computer_access_required" } });
  assert.deepEqual(requests, []);

  assert.equal((await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/computer-access")).status, 200);
  assert.equal((await phone.get("/sessions")).canCreateWorkspace, true);
  assert.equal((await phone.post("/create-workspace", { cwd: "/other" })).status, 400);
  assert.deepEqual(await phone.post("/create-workspace", { ...input, cwd: "/other" }),
    { status: 200, data: { cwd: join(ipc, input.name) } });
  assert.deepEqual(requests, [input]);
});

test("phone closes workspaces on the host, forgets grants and stops hosting sessions", { timeout: 30000 }, async (context) => {
  const ipc = await mkdtemp(join(tmpdir(), "pigo-close-"));
  context.after(async () => { await rm(ipc, { force: true, recursive: true }); });
  const projectDir = await realpath(await mkdtemp(join(tmpdir(), "pigo-close-project-")));
  context.after(async () => { await rm(projectDir, { force: true, recursive: true }); });
  const port = await reservePort();

  const a = fakeWorker(context, ipc, { id: "aaaaaaa1-0000-4000-8000-00000000000a", cwd: "/proj/a", idle: false, name: "Deploy site" });
  const b = fakeWorker(context, ipc, { id: "bbbbbbb2-0000-4000-8000-00000000000b", cwd: "/proj/b", idle: true, name: "Idle notes" });
  const host = fakeHost(context, ipc, [
    { cwd: "/proj/a", close: () => a.close() },
    { cwd: "/proj/b", close: () => b.close() },
  ]);
  await Promise.all([a.ready, b.ready, host.ready]);

  const phone = await pairBroker(context, ipc, port);

  assert.equal((await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/computer-access")).status, 200);
  assert.equal((await phone.get("/sessions")).canCreateWorkspace, false);
  assert.equal((await phone.post("/create-workspace", { name: "new" })).data.error, "desktop_workspace_creation_unsupported");

  // Unauthenticated and malformed requests never reach the host.
  assert.equal((await phone.post("/close-workspace", { cwd: projectDir }, {})).status, 401);
  assert.deepEqual(await phone.post("/close-workspace", {}), { status: 400, data: { error: "invalid_target" } });
  assert.deepEqual(await phone.post("/close-workspace", { cwd: "/not/shared" }), { status: 403, data: { error: "desktop_workspace_unshared" } });
  assert.deepEqual(host.closed, []);

  // Authorize a granted workspace through the host, exactly like the real pairing flow.
  const grant = await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/grant", { cwd: projectDir });
  assert.equal(grant.status, 200);
  let list = await phone.get("/sessions");
  assert.deepEqual(new Set(list.projects), new Set([projectDir, "/proj/a", "/proj/b"]));

  // Closing a granted-only workspace forwards to the host and revokes the grant,
  // so the next network refresh no longer lists it.
  assert.deepEqual(await phone.post("/close-workspace", { cwd: projectDir }), { status: 200, data: { closed: true } });
  assert.deepEqual(host.closed, [projectDir]);
  list = await phone.get("/sessions");
  assert.deepEqual(new Set(list.projects), new Set(["/proj/a", "/proj/b"]));

  // Closing the workspace hosting the selected session resets the selection...
  const opened = await phone.post("/open", { id: "aaaaaaa1-0000-4000-8000-00000000000a" });
  assert.equal(opened.status, 200);
  assert.equal((await phone.get("/chat")).session.id, "aaaaaaa1-0000-4000-8000-00000000000a");
  assert.deepEqual(await phone.post("/close-workspace", { cwd: "/proj/a" }), { status: 200, data: { closed: true } });
  // ...and the stopped worker disappears from the catalog like a dead Pi process.
  assert.equal((await phone.get("/chat")).session.id, "bbbbbbb2-0000-4000-8000-00000000000b");
  list = await phone.get("/sessions");
  assert.deepEqual(list.projects, ["/proj/b"]);

  // Closing the last workspace leaves the phone with no shared sessions at all.
  assert.deepEqual(await phone.post("/close-workspace", { cwd: "/proj/b" }), { status: 200, data: { closed: true } });
  const chat = await phone.get("/chat");
  assert.equal(chat.session, undefined);
  assert.equal(chat.state, "no_shared_sessions");
  assert.deepEqual((await phone.get("/sessions")).projects, []);
  assert.deepEqual(host.closed, [projectDir, "/proj/a", "/proj/b"]);
});

test("host refusals and outages surface their own errors instead of pretending success", { timeout: 30000 }, async (context) => {
  const ipc = await mkdtemp(join(tmpdir(), "pigo-close-refusal-"));
  context.after(async () => { await rm(ipc, { force: true, recursive: true }); });
  const port = await reservePort();
  const refusals = new Map();
  const host = fakeHost(context, ipc, [], (input, reply) => {
    const refusal = refusals.get(input.cwd);
    if (!refusal) return false;
    reply(refusal.status, { error: refusal.error });
    return true;
  });
  await host.ready;

  const phone = await pairBroker(context, ipc, port);
  const grant = await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/grant", { cwd: "/tmp" });
  assert.equal(grant.status, 200);
  const granted = await realpath("/tmp");
  assert.deepEqual(new Set((await phone.get("/sessions")).projects), new Set([granted]));

  // Host refusals pass their status and code straight through to the phone.
  refusals.set(granted, { status: 404, error: "desktop_workspace_not_registered" });
  assert.deepEqual(await phone.post("/close-workspace", { cwd: granted }), { status: 404, data: { error: "desktop_workspace_not_registered" } });
  refusals.set(granted, { status: 409, error: "desktop_workspace_kind_unsupported" });
  assert.deepEqual(await phone.post("/close-workspace", { cwd: granted }), { status: 409, data: { error: "desktop_workspace_kind_unsupported" } });
  // A failed close keeps the grant so the workspace stays reachable for the next attempt.
  assert.deepEqual(new Set((await phone.get("/sessions")).projects), new Set([granted]));

  // Without a reachable host the close is refused instead of silently skipped.
  await host.stop();
  assert.deepEqual(await phone.post("/close-workspace", { cwd: granted }), { status: 409, data: { error: "desktop_handoff_required" } });
});

test("desktop edits and removes registrations and deletes only unoccupied history, updating the phone catalog", { timeout: 30000 }, async (context) => {
  const root = await realpath(await mkdtemp("/tmp/pigo-library-"));
  const cwd = join(root, "project");
  const empty = join(root, "empty");
  const agent = join(root, "agent");
  const ipc = join(root, "ipc");
  const store = join(agent, "sessions", "project");
  const trash = join(root, "trash");
  await Promise.all([cwd, empty, store, ipc, trash].map((path) => mkdir(path, { recursive: true, mode: 0o700 })));
  context.after(async () => rm(root, { recursive: true, force: true }));
  for (const [key, value] of Object.entries({ PI_CODING_AGENT_DIR: agent, PIGO_IPC_DIR: ipc, PIGO_STATE_DIR: join(root, "state"),
    PIGO_ORCA_BIN: join(root, "missing-orca") })) {
    const previous = process.env[key];
    process.env[key] = value;
    context.after(() => {
      if (previous === undefined) delete process.env[key];
      else process.env[key] = previous;
    });
  }

  const id = "aaaaaaaa-0000-4000-8000-000000000001";
  const otherId = "aaaaaaaa-0000-4000-8000-000000000002";
  const history = (sessionId) => JSON.stringify({ type: "session", id: sessionId, cwd }) + "\n" +
    JSON.stringify({ type: "message", message: { role: "user", content: "History" } }) + "\n";
  const file = join(store, `dated_${id}.jsonl`);
  const otherFile = join(store, `${otherId}.jsonl`);
  await Promise.all([writeFile(file, history(id)), writeFile(otherFile, history(otherId))]);

  const registryFile = join(root, "registry", "workspaces.json");
  const registry = new WorkspaceRegistry(registryFile);
  const registration = registry.create("Original", cwd);
  const emptyRegistration = registry.create("Empty", empty);
  let externalPi = false;
  const closed = [];
  const active = [];
  let finishTrash;
  let signalTrash;
  const trashStarted = new Promise((resolve) => { signalTrash = resolve; });
  const trashGate = new Promise((resolve) => { finishTrash = resolve; });
  const host = createDaemonHost({
    registry,
    runtimes: { list: () => active, killFor: async (path) => closed.push(path) },
    hasExternalPi: async () => externalPi,
    trash: async (path) => {
      signalTrash();
      await trashGate;
      await rename(path, join(trash, `${id}.jsonl`));
    },
  });
  host.server.listen(host.path);
  await once(host.server, "listening");
  context.after(() => { finishTrash(); host.shutdown(); });
  const desktop = (path, input = {}) => localRequest(host.path, "POST", path, input);

  const initial = await desktop("/workspace-library", { scope: "workspaces" });
  assert.deepEqual(initial.data.workspaces.map((row) => [row.cwd, row.sessions]), [[cwd, []], [empty, []]]);
  const scoped = await desktop("/workspace-library", { scope: "workspace", cwd });
  assert.deepEqual(new Set(scoped.data.history.map((row) => row.id)), new Set([id, otherId]));
  assert.equal((await desktop("/workspace-library", { scope: "workspace", cwd: root })).status, 404);

  const library = await desktop("/workspace-library");
  assert.deepEqual(library.data.workspaces.find((row) => row.cwd === empty).sessions, []);
  assert.equal(library.data.workspaces.find((row) => row.cwd === cwd).sessions.length, 2);
  assert.equal((await desktop("/rename-workspace", { id: registration.id, name: "../bad" })).status, 400);
  assert.equal((await desktop("/rename-workspace", { id: registration.id, name: "Renamed" })).status, 200);
  assert.equal(new WorkspaceRegistry(registryFile).list().find((row) => row.id === registration.id).name, "Renamed");

  const port = await reservePort();
  const phone = await pairBroker(context, ipc, port);
  const admin = join(ipc, `bridge-${port}.sock`);
  assert.equal((await localRequest(admin, "POST", "/grant", { cwd: empty })).status, 200);
  assert.ok((await phone.get("/sessions")).projects.includes(empty));
  assert.equal((await desktop("/remove-workspace", { id: emptyRegistration.id })).status, 200);
  assert.deepEqual(closed, [empty]);
  assert.ok((await stat(empty)).isDirectory());
  assert.ok(!(await phone.get("/sessions")).projects.includes(empty));

  await localRequest(admin, "POST", "/computer-access");
  const before = await phone.get("/sessions");
  assert.deepEqual(before.workspaces, [{ cwd, name: "Renamed" }]);
  assert.ok(before.sessions.some((row) => row.id === id));

  // A session selected on the phone can close before its history is deleted.
  const worker = fakeWorker(context, ipc, { id, cwd, idle: true, name: "History" });
  await worker.ready;
  assert.equal((await phone.post("/open", { id })).status, 200);
  assert.equal((await desktop("/delete-session", { cwd, id })).data.error, "session_occupied");
  await worker.close();
  active.push({ sessionId: id, cwd, pid: 1 });
  assert.equal((await desktop("/delete-session", { cwd, id })).data.error, "session_occupied");
  active.pop();
  externalPi = true;
  assert.equal((await desktop("/delete-session", { cwd, id })).data.error, "session_occupied");
  externalPi = false;
  assert.equal((await desktop("/delete-session", { cwd: empty, id })).status, 404);
  assert.equal((await phone.post("/delete-session", { cwd, id })).status, 404);

  const deletion = desktop("/delete-session", { cwd, id });
  await trashStarted;
  assert.equal((await desktop("/open", { cwd, id })).data.error, "desktop_busy");
  finishTrash();
  assert.deepEqual(await deletion, { status: 200, data: { deleted: true } });
  assert.equal((await desktop("/delete-session", { cwd, id })).status, 404);
  assert.equal(await readFile(join(trash, `${id}.jsonl`), "utf8"), history(id));
  assert.equal(await readFile(otherFile, "utf8"), history(otherId));
  assert.deepEqual((await phone.get("/sessions")).sessions.map((row) => row.id), [otherId]);
  const snapshot = await phone.get("/session/snapshot");
  assert.equal(snapshot.state, "session_deleted");
  assert.equal(snapshot.deletedSessionId, id);

  assert.equal((await desktop("/remove-workspace", { id: registration.id })).status, 200);
  const remaining = (await desktop("/workspace-library")).data.workspaces.find((row) => row.cwd === cwd);
  assert.equal(remaining.registered, false);
  assert.equal((await desktop("/workspace-library", { scope: "workspaces" })).data.workspaces.some((row) => row.cwd === cwd), false);
  assert.deepEqual(remaining.sessions.map((row) => row.id), [otherId]);
  assert.deepEqual(new WorkspaceRegistry(registryFile).list(), []);
});

test("workspace browsing pages registered folders without adding an opened session directory", { timeout: 15000 }, async (context) => {
  const root = await realpath(await mkdtemp("/tmp/pigo-scoped-catalog-"));
  const cwd = join(root, "project");
  const other = join(root, "other");
  const agent = join(root, "agent");
  const sessions = join(agent, "sessions");
  const ipc = join(root, "ipc");
  for (const [key, value] of Object.entries({
    PI_CODING_AGENT_DIR: agent, CODEX_HOME: join(root, "codex"), PIGO_IPC_DIR: ipc, PIGO_STATE_DIR: join(root, "state"),
  })) {
    const previous = process.env[key];
    process.env[key] = value;
    context.after(() => {
      if (previous === undefined) delete process.env[key];
      else process.env[key] = previous;
    });
  }
  context.after(() => rm(root, { recursive: true, force: true }));
  const groups = [[cwd, 23], [other, 1]];
  let nextId = 0;
  let oldId;
  const projectIds = [];
  for (const [path, count] of groups) {
    const store = join(sessions, `--${path.slice(1).replaceAll("/", "-")}--`);
    await Promise.all([path, store, ipc].map((dir) => mkdir(dir, { recursive: true, mode: 0o700 })));
    for (let index = 0; index < count; index++) {
      const id = `aaaaaaaa-0000-4000-8000-${String(++nextId).padStart(12, "0")}`;
      const file = join(store, id + ".jsonl");
      await writeFile(file, [
        { type: "session", id, cwd: path },
        { type: "message", message: { role: "user", content: path === other ? "Old task elsewhere" : "Project task" } },
      ].map(JSON.stringify).join("\n") + "\n");
      await utimes(file, 1700000000 + nextId, 1700000000 + nextId);
      if (path === other) oldId = id;
      else projectIds.unshift(id);
    }
  }

  const registry = new WorkspaceRegistry(join(root, "registry", "workspaces.json"));
  const opened = [];
  const host = createDaemonHost({
    registry,
    runtimes: {
      list: () => [],
      start: (path, sessionPath) => ({
        async awaitReady(id) { opened.push([path, sessionPath, id]); return { sessionId: id }; },
        async sendCommand() { return {}; },
      }),
    },
  });
  host.server.listen(host.path);
  await once(host.server, "listening");
  context.after(() => host.shutdown());
  const desktop = (path, input = {}) => localRequest(host.path, "POST", path, input);
  assert.equal((await desktop("/authorize", { cwd })).status, 200);

  const port = await reservePort();
  const phone = await pairBroker(context, ipc, port);
  await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/computer-access");
  const initial = await phone.get("/sessions?scope=workspaces");
  assert.deepEqual(initial.projects, [cwd]);
  assert.deepEqual(initial.sessions, []);

  const workspace = "/sessions?scope=workspace&limit=10&cwd=" + encodeURIComponent(cwd);
  const pinned = await phone.post("/session-meta", { id: projectIds.at(-1), cwd, pinned: true, revision: 0 });
  assert.equal(pinned.status, 200);
  const first = await phone.get(workspace);
  const second = await phone.get(workspace + "&cursor=" + first.nextCursor);
  const last = await phone.get(workspace + "&cursor=" + second.nextCursor);
  assert.deepEqual(first.sessions.map(({ id }) => id), projectIds.slice(0, 10));
  assert.deepEqual(second.sessions.map(({ id }) => id), projectIds.slice(10, 20));
  assert.equal(last.sessions.length, 3);
  assert.deepEqual(last.sessions.map(({ id }) => id), projectIds.slice(20));
  assert.equal(last.sessions.at(-1).pinned, true);
  assert.equal(last.nextCursor, undefined);
  assert.deepEqual(new Set([...first.sessions, ...second.sessions, ...last.sessions].map((row) => row.cwd)), new Set([cwd]));

  const newId = "aaaaaaaa-0000-4000-8000-000000000025";
  const store = join(sessions, `--${cwd.slice(1).replaceAll("/", "-")}--`);
  await writeFile(join(store, newId + ".jsonl"), [
    { type: "session", id: newId, cwd },
    { type: "message", message: { role: "user", content: "New desktop task" } },
  ].map(JSON.stringify).join("\n") + "\n");
  const refreshed = await phone.get(workspace + "&refresh=1");
  assert.equal(refreshed.sessions.length, 10);
  assert.equal(refreshed.sessions[0].id, newId);

  assert.equal((await phone.get("/sessions?scope=history")).error, "invalid_scope");
  assert.equal((await desktop("/workspace-library", { scope: "history" })).status, 400);
  assert.equal((await desktop("/open", { cwd: other, id: oldId })).status, 200);
  assert.deepEqual(opened.map(([path, , id]) => [path, id]), [[other, oldId]]);
  assert.deepEqual(registry.list().map((row) => row.path), [cwd]);

  const copied = join(store, oldId + ".jsonl");
  await writeFile(copied, [
    { type: "session", id: oldId, cwd },
    { type: "message", id: "copied-first", parentId: null, message: { role: "user", content: [{ type: "text", text: "Copied session id" }] } },
  ].map(JSON.stringify).join("\n") + "\n");
  assert.equal((await desktop("/open", { cwd, id: oldId })).status, 200);
  assert.deepEqual(opened.at(-1), [cwd, copied, oldId]);
  assert.equal((await phone.post("/session/open", { id: oldId, agent: "pi", history: true })).data.error, "session_occupied");
  const scopedOpen = await phone.post("/session/open", { id: oldId, cwd, agent: "pi", history: true });
  assert.equal(scopedOpen.status, 200);
  assert.equal(scopedOpen.data.session.cwd, cwd);
});

test('removed workspaces stay out after host restart and refresh until explicitly recalled', { timeout: 15000 }, async (context) => {
  const root = await realpath(await mkdtemp('/tmp/pigo-recall-'));
  const cwd = join(root, 'previous');
  const historyCwd = join(root, 'history');
  const unknown = join(root, 'unknown');
  const agent = join(root, 'agent');
  const sessions = join(agent, 'sessions', 'history');
  const ipc = join(root, 'ipc');
  await Promise.all([cwd, historyCwd, unknown, sessions, ipc].map((path) => mkdir(path, { mode: 0o700, recursive: true })));
  for (const [key, value] of Object.entries({
    PI_CODING_AGENT_DIR: agent, CODEX_HOME: join(root, 'codex'), PIGO_IPC_DIR: ipc, PIGO_STATE_DIR: join(root, 'state'),
    PIGO_ORCA_BIN: join(root, 'missing-orca'),
  })) {
    const oldValue = process.env[key];
    process.env[key] = value;
    context.after(() => {
      if (oldValue === undefined) delete process.env[key];
      else process.env[key] = oldValue;
    });
  }
  context.after(() => rm(root, { recursive: true, force: true }));

  const id = 'aaaaaaaa-0000-4000-8000-000000000003';
  const filename = join(sessions, id + '.jsonl');
  await writeFile(filename, [
    { type: 'session', id, cwd: historyCwd },
    { type: 'message', message: { role: 'user', content: 'Previous session' } },
  ].map(JSON.stringify).join('\n') + '\n');
  const registryFile = join(root, 'registry', 'workspaces.json');
  new WorkspaceRegistry(registryFile).create('Saved name', cwd);
  const start = async () => {
    const host = createDaemonHost({
      registry: new WorkspaceRegistry(registryFile),
      runtimes: { list: () => [], killFor: async () => {} },
    });
    host.server.listen(host.path);
    await once(host.server, 'listening');
    context.after(() => host.shutdown());
    return host;
  };
  const first = await start();
  const port = await reservePort();
  const phone = await pairBroker(context, ipc, port);
  const denied = await fetch(phone.config.url + '/workspace-candidates', { headers: phone.headers });
  assert.equal(denied.status, 403);
  assert.equal((await phone.post('/recall-workspace', { cwd })).status, 403);
  await localRequest(join(ipc, `bridge-${port}.sock`), 'POST', '/computer-access');

  const external = fakeWorker(context, ipc, { id: 'bbbbbbbb-0000-4000-8000-000000000001', cwd, idle: true, name: 'External' });
  await external.ready;
  assert.equal((await phone.get('/sessions?scope=workspaces')).canRecallWorkspace, true);
  assert.deepEqual(await phone.post('/close-workspace', { cwd }), { status: 200, data: { closed: true } });
  assert.ok((await stat(cwd)).isDirectory());

  const stopped = once(first.server, 'close');
  first.shutdown();
  await stopped;
  await start();
  assert.deepEqual((await phone.get('/sessions?scope=workspaces&refresh=1')).projects, []);
  assert.deepEqual((await phone.get('/sessions?refresh=1')).projects, []);
  const candidates = (await phone.get('/workspace-candidates')).workspaces;
  assert.deepEqual(candidates, [{ cwd: historyCwd, name: 'history' }, { cwd, name: 'Saved name' }]);
  assert.equal((await phone.post('/recall-workspace', { cwd: unknown })).status, 404);
  assert.deepEqual(await phone.post('/recall-workspace', { cwd }), {
    status: 200, data: { cwd, name: 'Saved name' },
  });
  assert.deepEqual((await phone.get('/sessions?scope=workspaces&refresh=1')).workspaces, [{ cwd, name: 'Saved name' }]);
  assert.deepEqual((await phone.get('/workspace-candidates')).workspaces, [{ cwd: historyCwd, name: 'history' }]);
  assert.deepEqual(new WorkspaceRegistry(registryFile).removed(), []);
});

test("the paired bridge forwards task receipts and paged snapshots only for granted workspaces", { timeout: 15000 }, async (context) => {
  const ipc = await realpath(await mkdtemp("/tmp/pigo-task-bridge-"));
  const previous = process.env.PIGO_IPC_DIR;
  process.env.PIGO_IPC_DIR = ipc;
  const cwd = join(ipc, "project");
  await mkdir(cwd);
  const registry = new WorkspaceRegistry(join(ipc, "workspaces.json"));
  registry.create("Project", cwd);
  const host = createDaemonHost({ registry, tasks: new TaskService() });
  host.server.listen(host.path);
  await once(host.server, "listening");
  const port = await reservePort();
  const phone = await pairBroker(context, ipc, port);
  context.after(async () => {
    host.shutdown();
    if (previous === undefined) delete process.env.PIGO_IPC_DIR;
    else process.env.PIGO_IPC_DIR = previous;
    await rm(ipc, { force: true, recursive: true });
  });

  const input = { cwd, requestId: "phone-commit", items: [{ title: "Saved once" }], paths: [cwd] };
  assert.equal((await phone.post("/tasks/commit-v2", input, {})).status, 401);
  assert.equal((await phone.post("/tasks/commit-v2", input)).status, 403);
  assert.equal((await localRequest(join(ipc, `bridge-${port}.sock`), "POST", "/computer-access")).status, 200);
  const first = await phone.post("/tasks/commit-v2", input);
  assert.equal(first.status, 200);
  assert.deepEqual(await phone.post("/tasks/commit-v2", input), first);
  const snapshot = await phone.post("/tasks/sync", { taskCursor: "" });
  assert.equal(snapshot.status, 200);
  assert.equal(snapshot.data.tasks[0].id, first.data.tasks[0].id);
  assert.equal(snapshot.data.tasks.length, 1);
  assert.match(snapshot.data.taskCommand, /pigo-task\.mjs/);
  assert.equal((await phone.post("/tasks/local-update", input)).status, 404);
});

test("session open and pane routing distinguish workspace and agent while accepting legacy clients", async (context) => {
  const ipc = await realpath(await mkdtemp("/tmp/pigo-session-identity-"));
  context.after(() => rm(ipc, { recursive: true, force: true }));
  const cwd = join(ipc, "one");
  const other = join(ipc, "two");
  await Promise.all([mkdir(cwd), mkdir(other)]);
  const id = "aaaaaaaa-0000-4000-8000-000000000034";
  const pi = fakeWorker(context, ipc, { id, cwd, idle: true, name: "Pi" });
  await pi.ready;
  const phone = await pairBroker(context, ipc, await reservePort());
  assert.equal((await phone.post("/open", { id })).data.session.name, "Pi");
  assert.equal((await phone.post("/session/open", { id, agent: "codex", cwd })).status, 409);
  assert.equal((await phone.post("/session/open", { id, agent: "pi", cwd: other })).status, 409);

  const codex = fakeWorker(context, ipc, { id, cwd, idle: true, name: "Codex", agent: "codex" });
  const copy = fakeWorker(context, ipc, { id, cwd: other, idle: true, name: "Copy" });
  await Promise.all([codex.ready, copy.ready]);
  let rows;
  for (let attempt = 0; attempt < 40; attempt++) {
    rows = (await phone.get("/sessions")).sessions;
    if (rows?.length === 3) break;
    await new Promise((resolve) => setTimeout(resolve, 25));
  }
  assert.deepEqual(rows.map(({ name }) => name).sort(), ["Codex", "Copy", "Pi"]);
  assert.equal((await phone.post("/open", { id })).data.error, "session_occupied");
  assert.equal((await phone.post("/session/open", { id, cwd, agent: "codex" })).data.session.name, "Codex");
  const pane = (path) => "/session/snapshot?pane=" + id + "&paneCwd=" + encodeURIComponent(path);
  assert.equal((await phone.get(pane(cwd) + "&paneAgent=codex")).session.name, "Codex");
  assert.equal((await phone.get(pane(other))).session.name, "Copy");
  assert.equal((await phone.get(pane(cwd))).error, "session_unavailable");
  const latest = (await phone.get("/sessions")).sessions;
  const codexRow = latest.find(({ agent, cwd: path }) => agent === "codex" && path === cwd);
  assert.equal((await phone.post("/session-meta", { id, cwd, agent: "codex", revision: codexRow.revision, pinned: true })).status, 200);
  const pinned = (await phone.get("/sessions?scope=filtered&view=pinned")).sessions;
  assert.deepEqual(pinned.map(({ name }) => name), ["Codex"]);
});

test("invalid workspace registries fail to load and preserve the original file", async (context) => {
  const root = await mkdtemp("/tmp/pigo-invalid-registry-");
  context.after(() => rm(root, { recursive: true, force: true }));
  const file = join(root, "workspaces.json");
  assert.deepEqual(new WorkspaceRegistry(file).list(), []);
  for (const contents of ['{"workspaces":[', '{}', '{"workspaces":[null]}']) {
    await writeFile(file, contents);
    assert.throws(() => new WorkspaceRegistry(file), /invalid_workspace_registry/);
    assert.equal(await readFile(file, "utf8"), contents);
  }
  await writeFile(file, '{"workspaces":[]}');
  assert.deepEqual(new WorkspaceRegistry(file).removed(), []);
});

test("workspace close persists its intent before cleanup and resumes after a failed write", async (context) => {
  const root = await realpath(await mkdtemp("/tmp/pigo-close-recovery-"));
  const previous = process.env.PIGO_IPC_DIR;
  process.env.PIGO_IPC_DIR = root;
  let host;
  context.after(async () => {
    host?.shutdown();
    if (previous === undefined) delete process.env.PIGO_IPC_DIR;
    else process.env.PIGO_IPC_DIR = previous;
    await rm(root, { recursive: true, force: true });
  });
  const cwd = join(root, "project");
  await mkdir(cwd);
  const registryFile = join(root, "workspaces.json");
  const scheduleFile = join(root, "schedules.json");
  let registry = new WorkspaceRegistry(registryFile);
  const workspace = registry.create("Project", cwd);
  let stops = 0;
  const runtimes = { killFor: async () => { stops++; } };
  let schedules = new ScheduleService(scheduleFile, { registry, runtimes });
  const { job } = schedules.update({ operation: "create", cwd, name: "Review", prompt: "Review", kind: "interval", interval: 5, catchUp: 0 })[1];
  host = createDaemonHost({ registry, runtimes, schedules });
  await new Promise((resolve) => host.server.listen(host.path, resolve));
  const desktop = (path, input) => localRequest(host.path, "POST", path, input);
  const save = registry.save.bind(registry);
  registry.save = () => { throw new Error("simulated write failure"); };
  assert.equal((await desktop("/close-workspace", { cwd })).status, 409);
  assert.equal(stops, 0);
  assert.equal(schedules.snapshot([cwd], true, []).jobs[0].enabled, true);

  registry.save = (state) => {
    if (!state.workspaces.length) throw new Error("simulated final write failure");
    save(state);
  };
  assert.deepEqual(await desktop("/close-workspace", { cwd }), { status: 409, data: { error: "desktop_close_pending" } });
  assert.equal(stops, 1);
  assert.equal(schedules.snapshot([cwd], true, []).jobs[0].enabled, false);
  assert.equal((await desktop("/new", { cwd })).data.error, "desktop_busy");
  assert.equal((await desktop("/schedules/update", { cwd, operation: "resume", id: job.id, version: job.version + 1 })).data.error, "desktop_busy");
  const closed = once(host.server, "close");
  host.shutdown();
  await closed;

  registry = new WorkspaceRegistry(registryFile);
  schedules = new ScheduleService(scheduleFile, { registry, runtimes });
  host = createDaemonHost({ registry, runtimes, schedules });
  await host.resumeWorkspaceClosures();
  await new Promise((resolve) => host.server.listen(host.path, resolve));
  assert.deepEqual(registry.list(), []);
  assert.deepEqual(registry.removed().map(({ id, path }) => [id, path]), [[workspace.id, cwd]]);
  assert.equal(stops, 2);
  assert.equal((await desktop("/close-workspace", { cwd })).status, 404);
  assert.equal((await desktop("/close-workspace", { cwd, retry: true })).status, 200);
  assert.equal(stops, 2);
  assert.ok((await stat(cwd)).isDirectory());
});
