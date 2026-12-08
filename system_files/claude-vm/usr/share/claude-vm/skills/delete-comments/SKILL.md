---
name: delete-comments
description: Audit and delete code comments across a codebase or a specific section. Categorizes every comment (tautology, history, excuse, stale, decision record), deletes the ones that don't earn their keep, prepares tickets for hacky implementations exposed by excuse comments (asking where to track them), and preserves important decisions as ADRs. Use when asked to clean up, review, or delete comments.
---

# Delete Comments

Take a look at every code comment in the scope the user gives — the whole codebase or a specific section (file, directory, or module). If the scope is ambiguous, ask before scanning.

## Scope and discovery

1. Confirm the scope with the user if unclear. Prefer the narrower of the plausible readings — it's cheap to repeat on a wider scope.
2. Identify the languages in scope from file extensions, then enumerate comments the way each language writes them (e.g. `//` and `/* */` in C-family languages, `#` in Python/Ruby/Shell, `--` in SQL/Lua/Haskell).
3. Skip generated and vendored files unless explicitly asked to include them: `node_modules/`, `vendor/`, `dist/`, `build/`, lockfiles, minified files, generated protobuf/gRPC output.
4. Use ripgrep to find candidates (e.g. `rg -n "//|/\*|#|--" <scope>`), but **read each file before judging or editing**. Naive text matching hits string literals, URLs in code, and comment-like text inside data. Never delete based on grep output alone.

## Ground rules

These govern every decision below and outrank the categories:

- **Say what the reader can't see.** Code shows *what*; comments exist for *why* — constraints, trade-offs, risk. If a sentence only restates the code or the diff, delete it. This one test catches most of what follows.
- **Match the repo before your own taste.** Check existing comments, `git log`, PR templates, and CONTRIBUTING files first. Local convention beats every default in this skill.
- **Scale length to substance.** Length is earned by non-obvious reasoning, not effort spent — a one-line constraint is a better comment than a five-line essay saying less.
- **Don't invent facts.** Never claim a hack breaks X, that tests were run, or that a bug was caused by Y unless verified. In tickets, ADRs, and the summary, state what you verified and mark the rest as unverified.
- **Prose rules for everything you write** — ticket bodies, ADRs, pointers, summary: no filler vocabulary (robust, seamless, comprehensive, leverage, utilize, enhance, streamline, elegant, crucial, "ensure that", "in order to", "it's worth noting", "this function/commit/PR"); no talking to the requester ("as requested", "per your instructions", "here we…", "let's…"); no emoji unless the repo already uses them. State plainly what happens and why.

## Categorize each comment

Read every comment in context — the code it describes, not just the comment text — and place it in exactly one category:

| Category | Meaning |
|---|---|
| **Tautology** | Simply repeats what is already visible from the code (`i++; // increment i`). The code is the source of truth; the comment adds nothing. |
| **History** | Explains why the code is the way it is, usually providing context about past decisions or changes ("we used to do X, changed to Y in 2021"). Markers: "updated to…", "previously…", "changed from X to Y", "fixed bug where…". Git history is the source of truth for this — history belongs in git, not in code. |
| **Excuse** | Lets an implementation get away with being hacky, and then gets propagated through the code ("this is ugly but works", "don't touch this", "temporary workaround"). These comments are a smell detector — they mark real problems. |
| **Stale** | References code or implementation details that no longer exist or no longer match reality (wrong function name, outdated parameter, references to removed files). |
| **Decision Record** | Documents an important, non-obvious decision about the code — a constraint, a rejected alternative, a subtle invariant, a trade-off that a future reader would otherwise get wrong. The test: if the comment were deleted, would a competent reader plausibly make a worse decision here? If not, it's not a Decision Record. |

**Tautology in practice** — all of these are Tautologies even when the text isn't a literal restatement:

| Pattern | Example |
|---|---|
| Announces the obvious | `// This function handles user login` above `handleUserLogin()` |
| Talks to the reader | `// Here we loop through the items`, `// Let's validate input` |
| Marketing tone | `// Robust, efficient helper that seamlessly...` |
| Placeholder filler | `// Add more logic here as needed`, `// In a real app you would...` |
| Echoes the request | `// As requested, added caching` |
| Per-line narration | Every statement narrated — keep at most the one non-obvious line |
| Section banners | `// ====== HELPERS ======` — delete unless the codebase conventionally uses them |
| Emoji | `// 🚀 Fast path` |

**Decision Records in practice** — these specific things earn the category:

- A business rule, or a deliberate deviation from the normal approach ("we deliberately don't retry here — the upstream isn't idempotent")
- Constraints and invariants ("must be called before `init()`", "list is sorted by `created_at`")
- Units, formats, ranges ("milliseconds", "ISO 8601, UTC", "0..1 inclusive") — but not when the name already says it (`timeout_ms` needs no unit comment)
- Gotchas and surprising behavior ("returns `None` on cache miss, not `[]`")
- Non-obvious algorithms — name it and link a reference instead of re-explaining it
- Security or concurrency reasoning — why this lock, why this input is trusted

Counter-test: if a rename, a better type, or a small well-named helper could express the same thing, it's a Tautology in disguise — delete it and note the suggested rename/type in the summary for the user to consider.

## Act on each comment

### Tautology / History / Stale → delete

Remove the comment (and the line it occupies, if the comment fills a whole line). Do not reword or "improve" them — they are being deleted, not rewritten.

One exception: if a History comment preserves reasoning that plain `git log` can't recover (why an odd change was made), move that reasoning into the commit message of the commit that deletes it — history belongs in git, not in code.

### Excuse → delete and file an issue

Delete the comment, then create a ticket for the underlying hacky implementation — but **never assume a tracker**: not everyone uses GitHub Issues, so don't run `gh issue create` straight out of the box.

- One ticket per distinct hack. If several excuse comments describe the same hack, prepare one ticket and reference it.
- Ticket bodies must capture the full excuse context, not just "the comment said it's ugly": what breaks or is hacked, why the hack exists, and the removal condition ("can be removed once API v2 ships").
- Boundary: a workaround comment that states what breaks, links a live ticket, and says when it can be removed is documentation, not an excuse — categorize it as a Decision Record, don't treat it as an excuse. The excuse test is whether the comment *normalizes* the hack without accountability.
- If the user already told you where issues go (GitHub Issues, Jira, Linear, a file in the repo, …), use that.
- If nothing was provided, **ask before creating anything**: suggest GitHub Issues as a common default and let the user name their preferred alternative. Don't file, create files, or otherwise act until they answer.
- Collect the tickets as ready-to-file text regardless — title and body — so they can be handed over as-is if the user declines a tracker.
- If there are more than a few excuses, show the user the proposed ticket list and get confirmation before creating anything.
- Ticket titles describe the problem, not the comment ("Retry loop can drop the last batch", not "Remove excuse comment in worker.ts").

### Decision Record → delete and move into an ADR

1. If the user said where decisions should be documented, use that.
2. Otherwise look for an existing ADR home: a `docs/adr/`, `adr/`, or `decisions/` directory, or ADR tooling in the repo.
3. If none is found, **ask the user where it should be documented** before writing anything. Suggest `docs/adr/` as a sensible default.
4. Not every Decision Record goes to an ADR. A short (≤3 lines), self-contained constraint comment earns its place in the code and **stays as-is** — moving a one-liner like `// Safari fires transitionend early; wait for the 150ms transition` into a document strips the context that makes it useful. Longer reasoning (>~5 lines) or architectural decisions go to the ADR, leaving behind a one-line pointer with a link (e.g. `// Retry policy: see docs/adr/007-retry-policy.md`). If in doubt, ask the user.
5. Write a short ADR in Markdown, following the existing ADRs' format if there are any; otherwise use this shape:

   ```markdown
   # <short past-tense title>

   Date: <date>
   Status: proposed

   ## Context
   <the forces at play — constraints, alternatives, trade-offs>

   ## Decision
   <what we decided, and why>

   ## Consequences
   <what becomes easier and what becomes harder>
   ```

5. Name it per the directory's existing convention; if there is none, use `NNN-<kebab-title>.md` with the next free number (start at `001`).
6. Then delete the comment (or replace it with the one-line pointer, per step 4).

## Guardrails

Never delete or categorize, regardless of the rules above:

- License/copyright headers, legal notices, and shebangs
- Comments that are load-bearing code: directives and pragmas (`eslint-disable`, `ts-expect-error`, `# type: ignore`, `# noqa`, `@ts-ignore`, `#![...]`, `@formatter:off`), annotations, and comment-form config (`.editorconfig-style hints`)
- Public API documentation (docstrings/JSDoc on exported interfaces) — these are documentation, not comments; flag them separately in the summary instead of touching them
- TODO/FIXME markers: a separate bucket, listed in the summary for the user to triage. Actionable and attributable ones (`TODO(alice): drop once API v1 is retired (#1234)`) are good comments — keep them untouched. Bare placeholders (`TODO: implement`) on code claimed to be finished are dead weight — don't delete them silently, but flag them as probable junk in the summary.

Also: don't reword or restyle comments that stay. This pass deletes and moves, it never rewrites — if a kept comment is badly written, note it in the summary instead of editing it.

## Verify

Comment deletion should be behavior-neutral, but the guardrail categories prove it isn't always. After editing:

1. Run the repo's quick checks if discoverable and fast (lint, typecheck, unit tests — look for a Makefile, `package.json` scripts, justfile).
2. If something breaks, restore the comment and categorize it as load-bearing — report it as a guardrail hit.
3. Show the user a diff summary of what changed.

## Summary

Report at the end:

- Total comments reviewed, per category counts, and how many were deleted
- Tickets created (tracker used, titles + URLs) or handed over as ready-to-file text — and where the user chose to track them, if they were asked
- ADRs created (paths)
- TODO/FIXME items found and left in place
- Public API docs flagged for review
- Any guardrail hits
