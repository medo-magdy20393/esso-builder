# Failing-test gate — deliberate-failure check (T13)

Purpose: prove that a failing test stops the release chain — with a red test,
the build, sign, and release jobs must never run.

## Procedure

1. Branch from `main`: `ci-fixture-failing-test`.
2. Add a deliberately failing Dart test, e.g. `test/fixture_failure_test.dart`:
   ```dart
   import 'package:flutter_test/flutter_test.dart';

   void main() {
     test('FIXTURE: deliberate failure — delete with the branch', () {
       expect(1, 2);
     });
   }
   ```
3. Push the branch and dispatch `Build Android Release` on it (or open a PR /
   push to a branch the workflow triggers on — the release workflow triggers on
   pushes to `main` only, so dispatch it manually with the branch ref).
4. Expected evidence:
   - The `test` job FAILS at the "Dart tests" step.
   - `build`, `sign`, and `release` jobs show as **skipped** (needs-chain).
   - No `esso-builder-release-unsigned` artifact is produced.
5. Record the run URL here, then delete the branch and this fixture.

## Evidence

- Run URL: _(pending first execution after publish)_
- Test job failed at: _(expected: Dart tests step)_
- Downstream jobs skipped: _(expected: yes)_
