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

## Tool approvals in Codex

`codex exec` (a non-interactive, unattended run) cannot ask, so it refuses any MCP tool that needs
approval with `MCP tool call requires approval, but approval policy is never`. `cpu-perf` marks
all 13 of its tools read-only and they run without approval. The other three servers do not
mark theirs, so `.codex/config.toml` approves, tool by tool, the ones that only read stored data
(names checked against each server's `tools/list` on 3 December 2026, topdown-profiler 0.3.3):

| Server | Pre-approved (read-only) | Not pre-approved |
|---|---|---|
| `topdown` | `list_profiling_runs`, `query_bottlenecks`, `query_by_bottleneck`, `get_funnel`, `compare_funnel`, `compare_runs`, `compare_by_labels`, `explain_metric` | `collect_topdown`, `import_topdown_run`, `export_topdown_run`, and all 15 Stax and Apple tools |
| `pyroscope` | `pyroscope_status`, `pyroscope_labels`, `pyroscope_top`, `pyroscope_diff` (all four) | none |
| `topdown-shared` | `topdown_shared_status`, `list_profiling_runs`, `query_bottlenecks`, `query_by_bottleneck`, `get_funnel`, `compare_funnel`, `compare_runs`, `compare_by_labels`, `explain_metric` | `import_topdown_run` (the push) |

The tools left out collect on the machine, write to a store, write a file or push to the shared
server. An interactive Codex session asks before each of them. An unattended run does not get
them through MCP at all; it uses the command-line clients, which do the same work:

```bash
uvx --from topdown-profiler==0.3.3 topdown collect --process <binary name> --level 1 --duration 10s --db experiments/<EXP>/tma.db ...
scripts/topdown_shared.py push RUN_ID --db experiments/<EXP>/tma.db
scripts/pyroscope.py push run.script --perf-script --sample-rate 999 ...
```

([PARTICIPANTS.md](PARTICIPANTS.md#tma), [TOPDOWN-SHARED.md](TOPDOWN-SHARED.md),
[PYROSCOPE.md](PYROSCOPE.md)). Do not widen the approvals to make an unattended run pass, and do
not start Codex with an approval override for this. This section is about Codex only.

Run those clients from the shell that starts Codex, not from inside the run. Codex's
`workspace-write` sandbox has no network and keeps everything outside the repository read-only,
uv's cache included, so `uvx` stops there with `failed to open file ... Read-only file system`
before the tool starts (seen in [POP-001](../experiments/POP-001/README.md)). That is a sandbox
limit, not the machine's answer: record it as such, and take the machine's answer from the same
command run outside the sandbox.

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
