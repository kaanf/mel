# Measurements

Token and time measurements from real Claude Code runs, moved from `ROADMAP.md` › Status on 2026-11-28 (R1). Tokens are counted as output + uncached input + cache writes (OQ #26); cache reads are not counted.

## One conversation per spec (2026-11-27)

- Kingdom and Dynasty (Product, Turkish, 193 KB of files) used 993k tokens: 54% change runs, 34% drafts, 11% the check; about three quarters was the written files sent again uncached. After resuming `Spec.conversation`: `resumed-change` read 10.4k from the cache, 1.6k counted. Not yet measured on a whole spec.

## Codex tests run (2026-11-29, OQ #55)

- codex-cli 0.172.0, GPT-6.2-Sol, low effort, one node:test file for a one-line function: 133,140 input tokens (105,728 cached), 239 output, so 27.7k counted. With the user's plugins on, 140,572 input. Codex's own prompt dominates a small run; a task's real tests cost will show in the first real build.

## Whole-product real runs and G9 (2026-11-27)

- 2026-11-29 (11.5, G11): the same real run with the Wave 11 build prompt (Sonnet building): 2 tasks, 20.1k and 18.2k (38.3k building, against 44k for the same 2 tasks on Sonnet on 2026-11-27; one sample each), whole spec 89k. Status lines: 4 and 3 per task (`Status: Reading the project guide — …`, `Writing the tip math — the script will now print the tip and total instead of nothing.`), about 20 tokens each. Report ids on 18 of 19 works; every decision came with 2 or 3 options. Seen: task 1 wrote 12 works and a decision about its commit message, so the prompt now asks for one work per criterion and only decisions a user would notice (not re-recorded). The merge conflict run edited with a chained `sed … && git add … && git commit` that its rules don't cover, so it waited for an Allow nobody gave; the conflict prompt now asks for Edit / Write and separate git commands (not re-recorded), and the real-run test denies and notes every ask.
- 2026-11-27: whole-product real run (`RealRunTests`, real Claude Code, a POSIX tip calculator, Feature): idea → 4 intake answers → REQUIREMENTS / ARCHITECTURE / TASKS with 3 cards → check passed (177 s, 48k tokens) → Start Building → 8 of 8 tasks run in Mel, each checked and committed on `mel/tip-calculator-script` (336 s, 125k tokens, ~16k a task); the built script and its tests work. Two earlier runs found and fixed: a compound Verify needs the check script, scripts need `chmod +x`, and permission paths must be absolute (a relative rule follows a `cd`). Open from it: the agent's own extra trial runs are refused and fill the reports' refused list; tasks split code and its tests (8 tasks for a small script, every task ~16k); DECISIONS.md changes from building aren't committed; no build question came up, so V2-18 is still only covered by the fake runs. `FileWatcherTests.ownWriteEqualToTheFileDoesNotHideALaterEdit` failed once under load (passes alone).
- 2026-11-27: after "a task builds code with its tests" (tasks.md) and "the check is the test" (run rules), the same real run: 2 tasks instead of 8, building 34k tokens instead of 125k, the whole product 76k instead of 173k, 222 s instead of 513 s; 63 tests in the built project pass. The refused list is folded in the report.
- 2026-11-27: G9's comparison, measured: the same 2 tasks from the same spec commit, Opus 5.5, a fresh session each. Run in Mel: 34k counted (output 8.2k, cache writes 26k; 152k cache reads not counted), 11 API calls, 83 s. Pasted into Claude Code in a terminal on this Mac (the user's settings, plugins and MCP servers, all tools, permissions skipped): 80k counted (output 10.3k, cache writes 69k; 578k reads), 29 calls, 119 s. Mel uses 57% fewer. Most of a task's 34k is Claude Code's own fixed start (system prompt, tools, AGENTS.md, the passages read) written to the cache in every fresh session; fewer tasks is the biggest lever. Not done: a model choice for building, one session across a spec's tasks.
- 2026-11-27: a model and effort per kind of run (OQ #30, after web research: SWE-bench Pro Opus 5.5 89.9 / Sonnet 5.5 81.3, Terminal-Bench 4.0 Sonnet ahead; Sonnet half Opus's price, Haiku a fortieth). Same real run with tasks on Sonnet and the project read by Haiku: spec 47k (160 s), 2 tasks on Sonnet 44k (83 s, both checked and committed, 40 tests in the built project pass) against 34k on Opus, so about two thirds of Opus's cost at Sonnet's price; Haiku's project context was accurate. One sample each; the token readout counts tokens, not price. Settings › Agents › Models has Building.

## Elsewhere in HISTORY.md

- Prompt re-recordings: revise (2 edits, 14 s), analyze (3.0k / 28 s against 6.9k / 58 s), change (2.6k), draft (5.7k, 55 s): 2026-11-26 and 2026-11-27.
- Real GitHub round trip, 59 s (9.3b, 2026-11-28).
- Merge conflict resolved by Claude Code in 15 s and 7.3k tokens; 98k for a whole spec and build (9.4, 2026-11-28).
- 10.9 real run: 26 of 26 criteria tagged, 18 project rules in 3 area files (2026-11-28).
- Permission wait: 60 s plain, 300 s with `MCP_TOOL_TIMEOUT`, 7 min with SSE progress (OQ #40, 2026-11-28).
