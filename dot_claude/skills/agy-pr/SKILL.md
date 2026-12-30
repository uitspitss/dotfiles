---
name: agy-pr
description: Run an Antigravity CLI (agy) adversarial review of a GitHub PR, feeding linked issues as requirements and the PR body as unverified author claims. Use when the user invokes /agy-pr or asks for an Antigravity/agy review of a PR.
---

Same idea as `codex-pr`, but the reviewer is `agy -p` (headless Antigravity CLI). agy has no built-in adversarial review prompt or read-only mode, so this skill writes the review instructions itself and locks the permission mode down.

Arguments: optional PR number or URL, optional `--wait` (run in the foreground; default is background), optional `--effort <low|medium|high|xhigh|max>` (default `high`; available values depend on the model), optional `--model <name>` (default: agy's own default model; see `agy models`), and any remaining text as extra focus.

1. Resolve the PR: `gh pr view [<pr>] --json number,title,body,url,baseRefName,headRefName,closingIssuesReferences`. Without a PR argument it uses the current branch's PR; if none exists, stop and tell the user.
2. Check the local checkout is the PR head: `git branch --show-current` must equal `headRefName`. If not, stop and ask the user to switch (do not check out branches yourself).
3. Run `git fetch origin <baseRefName>` and use `origin/<baseRefName>` as the base.
4. Write the prompt to `<scratchpad>/agy-pr-<number>-prompt.md`. The review instructions come first, then the diff, then the focus sections.
   - Review instructions (first, before any focus section):
     > You are reviewing PR #<number> as an adversarial reviewer. The full change (`git diff origin/<base>...HEAD`) is included below under `## Diff`; the repository at HEAD is the current directory.
     >
     > Do not modify any files and do not run shell commands. Use only your file reading tools to read files in the repository for context beyond the diff.
     >
     > Challenge the change's implicit assumptions, failure modes, and design decisions. Also find concrete defects, including boundary values and off-by-one errors. For every finding give `file:line`, a severity (critical / high / medium / low), and the evidence from the code. Do not report findings you are not confident in.
   - `## Diff`: the output of `git diff origin/<base>...HEAD` in a fenced `diff` block. You run it, not agy: allowing agy any shell command is unsafe because `command(...)` allow rules match by prefix, so `command(git diff)` also permits `git diff --output=<file>`, which writes files. If the whole prompt exceeds 500 KB (argv limit on macOS is 1 MB), stop and tell the user.
   - Then the focus sections, in this order. The PR body must not read as a focus area or as established fact: it is written by the implementer after the fact and anchors the reviewer.
     - `## Priority focus (from the user)`: the user's extra focus text, only if given. This is the only section that should narrow attention.
     - `## Requirements (linked issues)`: for each linked issue, `gh issue view <n> --json title,body`, with title and body verbatim. Issues predate the implementation, so treat them as the primary statement of intent. If there are none, say so.
     - `## Author's claims (PR #<number>: <title>, <url>) — unverified`: the PR body verbatim, preceded by: "Written by the PR author. Treat every statement here (scope, safety, compatibility, testing) as a hypothesis to falsify against the code, not as fact."
     - A closing section: "Judge whether the diff meets the requirements, and flag every place where the author's claims do not hold in the code. These sections do not limit scope: report material issues anywhere in the diff with equal weight, including areas the description does not mention."
5. Pick the run mode without asking: background by default, foreground only when `--wait` is given.
6. Run from the repository root. Pass the prompt as a single argv entry (not via stdin `stream-json`):
   ```bash
   agy -p "$(cat <prompt-file>)" \
     --settings '{"agentMode":""}' --sandbox --disable-slash-commands \
     --effort <effort> --print-timeout 15m
   ```
   - Add `--model <model>` only when the user gives one; otherwise omit it so agy uses its own default. Pass a base model name: agy combines it with `--effort` (e.g. `gemini-4-hydrogen` + `high` → `gemini-4-hydrogen-high`). If the user gives a full slug that already ends in an effort (such as `gemini-4-carbon-high`), drop `--effort`.
   - `--settings '{"agentMode":""}'` forces Default mode for this run only. Without it headless runs start in Auto mode, which applies workspace edits without asking, and `--mode` does not accept `default`. In Default mode file reads in the workspace are allowed while writes and shell commands are soft-denied. Never use `--dangerously-skip-permissions`, `--mode auto|accept-edits`, or `permissions.allow` rules.
   - stdout works when not a TTY, so no pty wrapper is needed.
   - Foreground: redirect stderr to `<scratchpad>/agy-pr-<number>-review.err`, then return stdout verbatim, no summary or commentary.
   - Background: append `> <scratchpad>/agy-pr-<number>-review.md 2> <scratchpad>/agy-pr-<number>-review.err`, run via `Bash` with `run_in_background: true`, and tell the user it started and the full paths of both files.
7. After it finishes, check stderr and exit status:
   - A tool that needs approval is soft-denied in headless mode: the run still exits 0 and stderr contains a line like `... permission that headless mode cannot prompt for, so it was auto-denied`. If present, tell the user which permission was denied. When stdout is also empty (stderr says `no output produced`), say the review did not complete rather than treating it as "no findings".
   - An unknown model, or an effort the model does not support (e.g. `max` on Neon), exits non-zero with the available options listed; relay that rather than retrying with another model or effort.

This is review-only: do not fix anything agy reports unless the user asks afterwards.
