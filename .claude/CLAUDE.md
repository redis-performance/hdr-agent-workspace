# hdr-agent-workspace — Claude Code entry point

@../AGENTS.md

All rules are in `AGENTS.md`, imported above, so Claude Code and Codex load the same text. This
file adds nothing to them. In particular the optimization loop and the accept rule are defined
only in the section "The optimization loop" there.

Claude-specific notes:

- Skills are in `.claude/skills/<name>/SKILL.md`: `optimize`, `bench`, `profile`,
  `review-hdrhistogram`, `hdr-reviewer-go`, `hdr-reviewer-rust`.
- The population of a round is run as subagents, one per member. Each proposer gets only the brief
  and read access to the source.
- `.claude/settings.json` sets the maintainers' default model and the command allow-list. If your
  account does not have that model, start with `claude --model <model>` and name it in the record.
- The project MCP servers come from `.mcp.json` and need a one-time approval
  ([docs/MCP-SETUP.md](../docs/MCP-SETUP.md)).
