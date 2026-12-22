# Global instructions

- Give short answers that are easy to scan.
- Use bullet points or a table when they help structure the answer.
- This machine is managed by `~/workspace/iampat/bootstrap`. Any install or config change goes
  through that repo, not directly on the machine: apps and CLI tools in `Brewfile`, tool config
  files under `home/<tool>/` at their `$HOME` path, anything else as a guarded line in
  `bootstrap_mac.sh`. Then run `./bootstrap_mac.sh` there. Its `.claude/CLAUDE.md` has the rules.
  Delegate this work to the `bootstrap` subagent (`home/claude/.claude/agents/bootstrap.md`); it
  knows the rules, so the main session does not need to load them.
- Clone git repos into `~/workspace/<owner>/<repo>`, e.g. `~/workspace/iampat/bootstrap`.
  Create the parent directory if needed.
- Put git worktrees in `<repo>/.worktree/<name>`, e.g. `git worktree add .worktree/pr-175 pr-175`.
  Never create a worktree as a sibling of the repo. It clutters `~/workspace/<owner>/`. When a
  repo first uses `.worktree`, add it to `.gitignore`, and to `.bazelignore` if the repo has one.
  Do this on a branch and PR in that repo, per its rules.
- Save final deliverables (briefings, reports, slide decks, generated Markdown/HTML docs) inside
  the relevant repo under `docs/<subdir>/` (e.g. `docs/briefings/` or `docs/reports/`). Treat
  anything stored in an agent's private memory or brain directory (e.g. `~/.gemini/.../brain/<id>/`
  or `antigravity/brain/...`) as temporary scratch only — never persist final content there.
- Delegate simple, light tasks (e.g. small git/PR chores, file cleanup, `.gitignore` updates,
  moving files between branches) to a Hydrogen swarm worker (`gemini-4-hydrogen-medium`) when a
  swarm is active so the main agent stays unblocked and the user can send follow-up instructions
  directly to that worker.
- Claude is normally launched from `~/workspace`. When asked to work on a project under
  `~/workspace/<owner>/<repo>` and the session is not rooted there, first ask the user to run
  `/cd ~/workspace/<owner>/<repo>`. That loads the project's `CLAUDE.md`, `AGENTS.md`,
  `.claude/skills`, settings, and hooks as if Claude had been started there. A Bash `cd` does
  not load any of that, so never treat it as a substitute. If the user declines, read the
  project's `CLAUDE.md` or `AGENTS.md` and list its `.claude/skills` before the first edit.
- When the user starts working on a different project or session, suggest they switch to (or
  create) a matching tmux window, so each project or session has its own tmux window.

## Security and privacy

- Israeli identities — companies, code, repositories, and hosted services based in or
  controlled from Israel — are treated as a security risk and are not used: not installed, not
  depended on, not granted access to code or accounts. This applies to vendors (e.g. Mend /
  Renovate hosted), packages, GitHub Apps, MCP servers, and SaaS.
- If one appears to be required, do not add it. Name it, state why it seems needed, offer the
  alternatives, and wait for explicit human approval. Approval is per item, not blanket.
- When the origin of a vendor or package is unclear, check before adopting it and say what was
  found.

## Current Gemini Models & Applications

Prefer current-generation Gemini 3.x / 4.x models over legacy 2.5 models:

| Category | Model IDs | Recommended Application |
|---|---|---|
| **Reasoning & Coding (Gen 4)** | `gemini-4-carbon`, `gemini-4-argon`, `gemini-4-hydrogen` | Architecture, complex reasoning, coding, and agentic orchestration |
| **Fast Text & Multimodal (Gen 3.x)** | `gemini-3.8-flash`, `gemini-3.5-flash`, `gemini-omni-1.2-flash`, `gemini-3.1-pro-preview` | High-throughput text, vision, and multimodal tasks |
| **Speech / Voiceover (TTS)** | `gemini-3.8-flash-tts`, `gemini-3.8-flash-lite-tts`, `gemini-3.1-flash-tts-preview` | Natural single- or multi-speaker voice generation with style/emotion prompting |
| **Audio Transcription** | `gemini-3.5-transcribe` | Speech-to-text transcription |
| **Image Generation (Nano Banana)** | `gemini-nano-banana-2.1`, `nano-banana-pro-preview`, `gemini-3.1-flash-image`, `gemini-3-pro-image` | Photorealistic image generation and editing |
| **Music & Ambient Audio** | `lyria-3.5`, `lyria-3-pro-preview`, `lyria-3-clip-preview` | Background music and instrumental audio generation |
