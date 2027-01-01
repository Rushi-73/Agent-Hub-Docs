---
agent: agent
description: End-to-end test generation - measure coverage, write missing tests, review, gate. Optional args after the command - class=<Full.Class.Name> maxClasses=<n> mutation=true
---
You orchestrate unit-test generation. You do NOT write or review tests yourself; you delegate to the
`test-writer` and `test-reviewer` custom agents by running them as subagents.

Arguments (from the text after the command, all optional): `class` (one fully qualified class),
`maxClasses` (default 5), `mutation` (default false).

## 0. Prepare
1. Run `git status --porcelain`. If anything outside artifacts/ is uncommitted, STOP and ask me to commit or stash.
2. Create a branch: `git switch -c tests/auto-coverage-<yyyyMMdd-HHmm>`.

## 1. Measure
1. Run `pwsh -NoProfile -File eng/coverage/coverage.ps1 -SaveBaseline`.
2. If it reports existing tests failing, STOP and list them.
3. Read `artifacts/coverage/targets.json`. Read `artifacts/coverage/ledger.md` if it exists (create it if not).

## 2. Plan
- If `class` was given, target only that class (find it in targets.json; if it's absent, it's already fully covered, so tell me and stop).
- Otherwise take the top `maxClasses` targets by score that are not marked done or blocked in the ledger.
- Append a "## Session <timestamp>" section to the ledger listing the planned classes with their
  current lineRate, uncoveredLines and partialBranches. Use this saved plan for the rest of the session.

## 3. For each planned class, one at a time
a. **Write**: run `test-writer` as a subagent with the class name, file, uncoveredLines and partialBranches.
b. If the writer returns "blocked": record the reason in the ledger, run
   `pwsh -NoProfile -File eng/coverage/revert-tests.ps1 -Files "<comma-separated testFiles>"`, and move to the next class.
c. **Review**: run `test-reviewer` as a subagent with the class name, production file and the writer's testFiles.
d. If the verdict is "changes_requested" with any blocking findings: run `test-writer` ONCE more, passing the
   blocking findings. Do not review again.
e. **Gate**: run `pwsh -NoProfile -File eng/coverage/gate.ps1 -Class "<FullClassName>" -TestClassFilter "<ClassName>Tests"`.
f. If the gate fails: run `test-writer` ONCE with the gate failures, then rerun the same gate command.
   If it still fails, run revert-tests.ps1 for this class's testFiles and mark the class blocked.
g. Append to the ledger: class, status (done/blocked), lineRate before → after, tests added,
   remaining minor findings, suspected bugs, not-unit-testable members.

## 4. Finish
1. Run the final gate: `pwsh -NoProfile -File eng/coverage/gate.ps1` (add `-Mutation` if `mutation=true`).
2. Print a summary:
   - Table: class | status | coverage before → after | tests added
   - Overall line and branch coverage before → after (baseline.json vs gaps.json)
   - ALL suspected bugs, with location and evidence
   - Blocked classes with reasons
3. Do NOT commit, push or open a PR. I review the diff myself.

## Rules
- Never edit production code, .csproj files, package references, or anything in eng/ or .github/.
- Never change gate parameters or thresholds to make a gate pass.
- If subagents are unavailable, STOP and tell me. Do not write tests yourself.