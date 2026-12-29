# Chaotic GO — Development status

Updated: 2026-12-29 America/Sao_Paulo.

## 2026-12-29 — Participant consistency regression
- Commit cedc837320303e0fea55a717d1e3dea2d3ab7fc2 loads the effective 20261229083500 migration in the isolated SQL fixture and tests mismatched host rejection by both RPCs, unchanged declaration count, and restored availability after matching identities. Previous head c6be8d23 push CI 52512080022 succeeded but did not load this migration in the fixture.
- Exact regression push CI: [{"id":52554354648,"status":"queued","conclusion":null}]. No local execution, merge or production write.
- Next: verify exact regression CI and add null/guest mismatch coverage; review staging before merge. Preserve Duardin.



## 2026-12-21 — Stale turn regression
- Prior head 1eda503adbf9ecdc1d900830173de31c7f3e66d1 passed push CI 50916308418. New commit 7fc6e380ff2bdcc592a5f530d31820c1bd66a43b tests stale expected turn for current player and unchanged persisted row count. Push CI: []. No local execution, merge or production write.
- Next: verify exact commit CI, then validate migration staging and review PR diff before merge. Preserve Duardin.

## 2026-12-21 — Authoritative attack regression
- Exact previous head c0c98bbc push CI 50743786565 passed. Commit 1a47f5cbfa1b4ad7561fe72f250fb4ea00a44889 adds negative opponent-only attack slot and positive own attack assertions, including persisted row counts, against the existing isolated preview RPC fixture. Push CI: []. No local execution or production change.
- Next: verify exact commit CI and locate the original authoritative migration (fixture provenance remains a limitation); no merge or deployment yet. Preserve Duardin.

## 2026-12-21 — Effective migration regression
- Prior exact-head push CI 50737018296 passed. Commit 41515c4c70948bc9165061fe1ab68539dcd5bfa3 updates static regression to inspect the effective attack-slot migration and require both guards. New CI pending verification; no production change.
- Next: verify exact-head CI and reconcile authoritative fixture with migration history before merge.

## 2026-12-21 — Attack availability requires own deck
- Functional migration 790641db911f752e8375ac5435ee0bf94677215a adds the same fail-closed slot guard to attack availability; original migration preserved. Existing creature guard uses non-null JSONB array aggregation.
- Regression ec3cbb102834ebf69e94f229baebb2771767978b loads both migrations and tests attack with own slot and after switching own deck to another mode. Push CI: [{"id":50729773526,"status":"queued","conclusion":null}]. No local execution or production deployment.
- Next: verify exact regression CI; reconcile authoritative fixture with migration history before merge. Preserve Duardin.



## 2026-12-20 — Authoritative declaration regression
- Commit `46b0aa95dab55ce608e062394d2278376bd56795`: isolated SQL executes the deployed preview RPC definition retrieved read-only via pg_get_functiondef; opponent-only slot must reject without persisting, own slot must succeed. Fixture is not a migration; repository migration path lookup returned 404. No production write.
- Push CI lookup initially returned no runs; local execution not performed. Next: check exact commit CI, fix failures, reconcile fixture with migration history and validate staging before any merge. Preserve Duardin.



## 2026-12-17 — Guest deck regression
- Commit `75db4c583c2d66e996316043a5c2b6bf6d915296`: isolated SQL tests cover guest own slot, duplicate legacy/current aliases, and guest without slots while host retains a deck. No production SQL changed.
- Push CI: [{"id":50203156747,"status":"queued","conclusion":null}]; local execution not performed.
- Authoritative migration search for chaotic_combat_declarations returned no matches; next locate via repository tree or client RPC call, then test real declaration in disposable PostgreSQL. Do not merge/deploy yet.

## 2026-12-17 — Availability regression tests
- Commit `c62d8de8ac2199f04ce08c4f3c313393cdf87ec0`: isolated SQL tests reject expired lobbies and turn 121 even with an own deck. Existing positive and empty-slot tests retained. No production SQL changed.
- Push CI: 50033869074: in_progress/pending; no local execution in this round.
- Next: verify exact commit CI, then test authoritative declaration against absent own slot using the real declaration migration in disposable PostgreSQL. Do not merge or deploy yet.


## 2026-12-16 — Draft PR #16: validation and main synchronization
- Draft PR #16 remains separate from production: https://github.com/nathanfaccom-coder/chaotic-go/pull/16. Parent `e3e573e5e7002f525aee74833fbf53151fdb7f09` fixed four failing assertions, keeping malformed receipt checks fail-closed. That revision passed push run [49910830552](https://github.com/nathanfaccom-coder/chaotic-go/actions/runs/49910830552), including the isolated combat job.
- Synchronized this draft with main `57a84b488d8b67144aa922d6e91644ec8a5b7734`. Preserved main's card alignment in both scanners, the draft's branch/isolated PostgreSQL CI trigger and all receipt checks.
- After conflict resolution: 641/641 Node tests and the CI module syntax checks passed locally. No production or Supabase change. A separate exact-head CI run and mobile/browser/PWA checks are required; neither a green CI nor a merge into this draft proves the live game changed.
- Next: verify the new exact-head workflow and compare both scanners' image/overlay alignment on the same preview at mobile width before considering integration. Keep Duardin separate.

The December 9 snapshot below is retained as history.

## Verified baseline
- main: `595d6ebdd83ed1d32287cc7f0c924fe52b351518`.
- PR #27 merged 2026-12-07; merge `55772b8ce7547b18c99c73b30af255cf033be09f`. Visual mobile/PWA validation still outstanding.
- Active branch: `fix/scanner-cache-regression`; baseline HEAD `8d5f56adfbac7111d0efa18aa14db6e010c492bb`, two commits ahead and none behind main at inspection. Prior commit `79eef3da68d70bbffccb5fd74e8ebcd3e81fabbe`.
- Existing changes limited to `tests/official-provenance-v01131.test.mjs` and `tests/stability-login-mobile-3x3-v0190.test.mjs`. Review assertions before merging.
- Development PR #28 opened for validation: https://github.com/nathanfaccom-coder/chaotic-go/pull/28. Do not duplicate it.

## Latest delivery
- Checkpoint created in commit ddb6dd79a43a66122ed90badb7c1803f7448da26.
- CI infrastructure fixed: commit 23163194a7d8ed506a651b0f0be60e392a6480b2 changes .github/workflows/test-chaotic.yml to validate pushes to active branch and PRs targeting main. No test command weakened.
- Regression test correction: commit 2853787b12938934d037652c17c7ee60e7b58371 changes tests/progression-ledger-v01130.test.mjs to use unique descending UUIDs, exercise rejection of each malformed receipt independently (including valid row alongside invalid one), and verify the explicit zero recent-receipts summary. Production reward code untouched. This is test maintenance, not a new gameplay feature. Validated by run 48450207028: 638/638 passed and module syntax checks passed.
- No new gameplay delivery, merge or deployment in this session.

## Tests and blockers
- GitHub Actions run 48450052038, commit 23163194, completed 2026-12-09 22:38 BRT: 635 passed, 3 failed, 638 total. Syntax checks skipped after failure. https://github.com/nathanfaccom-coder/chaotic-go/actions/runs/48450052038
- All 3 failures in tests/progression-ledger-v01130.test.mjs: positive receipts lacked cursor IDs; invalid receipt test expected empty instead of fail-closed error; empty ledger expected blank instead of explicit zero recent records. Patch 2853787 addresses these without relaxing security.
- GitHub Actions run 48450207028 for 2853787 completed successfully at 22:39 BRT: 638 passed, zero failed/skipped; syntax checks passed. https://github.com/nathanfaccom-coder/chaotic-go/actions/runs/48450207028. Subsequent commits touch this status document only; verify latest head CI and concurrent changes before merging.
- Terminal git ls-remote failed DNS; direct connector plus Actions works. Initial PR-only attempt did not trigger workflow; branch trigger fixed this. Do not repeat failing terminal or PR-only strategy.
- No Supabase changes or publication; no user intervention needed currently.

## Next concrete action
Check latest branch HEAD and GitHub Actions push run (and PR #28), read actual logs. If green, review exact diffs and concurrent main/Duardin changes before integration; if red, patch remaining defect and retest. Verify syntax step. Then browser mobile/PWA alignment and next priority. Do not merge before required validation.

## Priority queue
1. Remaining automated failures. 2. Mobile/PWA card attribute alignment. 3. Official 1x1 combat. 4. Card rules/effects. 5. Multiple-effect selection. 6. Server-authoritative victory/defeat. 7. 3x3. 8. 6x6. 9. Transactional idempotent XP/currency. 10. Trading. 11. Auth/RLS/security. 12. E2E. 13. UI/performance/cache/mobile. 14. Version bump, publish and verify.

## Preservation
Duardin is a separate concurrent task: do not overwrite its changes. Recheck refs before writing; reuse existing validated PRs; preserve cards, art, decks, player data and mechanics. No destructive database operations, security-test weakening, or rewards without authoritative server-validated outcomes. Report only real commits, tests and deployments. Continue scheduled work until all criteria are verified.
