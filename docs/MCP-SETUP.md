# MCP server setup

Four MCP servers are wired into this workspace for both Claude and Codex:

| Server | What it is for | Rule |
|---|---|---|
| `cpu-perf` | Source retrieval and evidence checks | [PERFORMANCE-MCP.md](PERFORMANCE-MCP.md) |
| `topdown` | Collect, store, query and compare TMA runs with topdown-profiler | [TMA-REPORTING.md](TMA-REPORTING.md) |
| `pyroscope` | Read-only queries over pushed sampling profiles | [PYROSCOPE.md](PYROSCOPE.md) |
| `topdown-shared` | Push TMA runs collected here to the shared topdown server, and query everyone's | [TOPDOWN-SHARED.md](TOPDOWN-SHARED.md) |

Both agents start them through one launcher, `scripts/mcp-serve.sh`, at pinned versions:

- Claude reads `.mcp.json` and asks once to approve the project servers.
- Codex reads `.codex/config.toml` after the project is trusted.

Start the agent from the repository root: both files name the launcher by a relative path.

The only prerequisite is [uv](https://docs.astral.sh/uv/). The first start downloads the
packages; later starts use uv's cache.

```bash
scripts/mcp-serve.sh check    # resolved versions and storage, without secrets
```

## Check that your agent sees them

Each server answers `tools/list` within a few seconds once uv has the packages cached:
`cpu-perf` 13 tools, `topdown` 26, `pyroscope` 4, `topdown-shared` 10 when configured (one status
tool when not).

- **Claude Code**: `claude mcp list`, run from the repository root, lists the four project
  servers. They read "Pending approval" until you start `claude` there once and approve them;
  nothing is loaded before that.
- **Codex**: after trusting the project, `/mcp` inside a session lists them. `codex mcp list`
  shows the servers of your user configuration and may not list the project's (checked with
  codex-cli 0.172.0).
- **A server of the same name in your user configuration** (for example your own `cpu-perf` or
  `topdown`) conflicts with the project's. Claude reports it under "Conflicting scopes" and may
  start yours, at whatever version it has. Remove or rename the user-level one while you work
  here, and record the version that actually answered (`library_status` for `cpu-perf`).
- On a heavily loaded machine the health check can time out (30 s) although the server is fine;
  retry before recording a failure.

## Where topdown stores runs

By default, runs go to a local SQLite file (`~/.topdown/data.db`). Nothing leaves the machine.

To write to a shared PostgreSQL database instead, set:

```bash
TOPDOWN_BACKEND=postgresql
TOPDOWN_DSN=postgresql://USER:PASSWORD@HOST:5432/DBNAME
```

Put them in the environment, or in a private file outside the repository
(`~/.config/perf-agent-workspace/mcp.env`, `KEY=VALUE` lines, mode 0600). The environment wins
over the file. `PERF_WORKSPACE_ENV` points at a different file. Each server is given only its
own keys from the file (`TOPDOWN_*`, `TOPDOWN_SHARED_*` or `PYROSCOPE_*`), and `cpu-perf` none.

- The first connection creates the `runs` and `samples` tables, so the database user needs the
  right to create tables until they exist.
- A shared database is a convenience for comparing runs. The files committed under
  `experiments/` stay the record.

## Rules

- Endpoints, credentials, private addresses and host names never go into this public
  repository, an experiment report or a log.
- `collect_topdown` profiles a process on the machine where the server runs. Run it on the
  benchmark host, after the timed runs, never during them.
- TMA needs hardware counters. Most cloud VMs and containers do not expose them; see the
  [topdown-profiler prerequisites](https://github.com/redis-performance/topdown-profiler#prerequisites).
- If a server does not start, record the exact failure in the experiment record, as
  PERFORMANCE-MCP.md requires. Do not skip it silently.

## Versions

`scripts/mcp-serve.sh` pins `topdown-profiler` 0.3.3 and `cpu-perf` 0.1.1 (checked on
2 December 2026). `TOPDOWN_VERSION` and `CPU_PERF_VERSION` override them for a single run.
Use topdown-profiler 0.3.3 or later: it is the first release that can export a run for the
shared server, and the first whose collection works on ARM hosts where only per-process counting
returns values.
