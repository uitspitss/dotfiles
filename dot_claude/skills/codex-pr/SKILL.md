---
name: codex-pr
description: Run a Codex adversarial review of a GitHub PR, feeding linked issues as requirements and the PR body as unverified author claims. Use when the user invokes /codex-pr or asks for a Codex review of a PR.
---

`/codex:adversarial-review` only sees the git diff, not the PR's intent. This skill runs the same Codex companion script with the PR context passed as focus text.

Arguments: optional PR number or URL, optional `--wait` (run in the foreground; default is background), optional `--effort <none|minimal|low|medium|high|xhigh>` (Codex reasoning effort; default `high`), and any remaining text as extra focus.

1. Resolve the PR: `gh pr view [<pr>] --json number,title,body,url,baseRefName,headRefName,closingIssuesReferences`. Without a PR argument it uses the current branch's PR; if none exists, stop and tell the user.
2. Check the local checkout is the PR head: `git branch --show-current` must equal `headRefName`. If not, stop and ask the user to switch (do not check out branches yourself).
3. Run `git fetch origin <baseRefName>` and use `origin/<baseRefName>` as the base.
4. Write the focus text to `<scratchpad>/codex-pr-<number>-focus.md`. The plugin's prompt tells Codex to "weight the focus heavily", so the PR body must not read as a focus area or as established fact: it is written by the implementer after the fact and anchors the reviewer. Use these sections, in this order:
   - `## Priority focus (from the user)`: the user's extra focus text, only if given. This is the only section that should narrow attention.
   - `## Requirements (linked issues)`: for each linked issue, `gh issue view <n> --json title,body`, with title and body verbatim. Issues predate the implementation, so treat them as the primary statement of intent. If there are none, say so.
   - `## Author's claims (PR #<number>: <title>, <url>) — unverified`: the PR body verbatim, preceded by: "Written by the PR author. Treat every statement here (scope, safety, compatibility, testing) as a hypothesis to falsify against the code, not as fact."
   - A closing section: "Judge whether the diff meets the requirements, and flag every place where the author's claims do not hold in the code. These sections do not limit scope: report material issues anywhere in the diff with equal weight, including areas the description does not mention."
5. Pick the run mode without asking: background by default, foreground only when `--wait` is given.
6. Run via the wrapper next to this file (`~/.claude/skills/codex-pr/codex-review.mjs`). The plugin's `adversarial-review` has no effort option, so the wrapper runs a patched copy of the installed Codex plugin with the given effort. Pass the focus as a single argv entry (not a raw string, so it is not re-split):
   ```bash
   node ~/.claude/skills/codex-pr/codex-review.mjs <effort> --base "origin/<base>" --scope branch "$(cat <focus-file>)"
   ```
   If it reports the plugin is missing, tell the user to run `/codex:setup`. If it reports the patch anchor no longer matches, stop and tell the user (do not fall back silently to the default effort).
   - Foreground: return stdout verbatim, no summary or commentary.
   - Background: run via `Bash` with `run_in_background: true`, then tell the user it started and that `/codex:status` shows progress.

This is review-only: do not fix anything Codex reports unless the user asks afterwards.
