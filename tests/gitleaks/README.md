# gitleaks guard fixtures

`validate.yml`'s `gitleaks-gate` job extracts the shell between the
`gitleaks-guard` markers in `.github/workflows/ci.yml` and runs
`test-guard.sh` against it. Each case copies `fixtures/` into a fresh git repo:

1. Known-public shapes only (a Prismic mock `"key"`, a test `TOKEN`, a
   Google-shaped key in a captured `__analytics.js`): passes.
2. An AWS-shaped key planted in that allowlisted capture: fails. The allowlists
   name the rules they relax, so a path being allowlisted never hides an AWS key.
3. An AWS-shaped key in a test file: fails.
4. A Google-shaped key outside the capture paths: fails.
5. A merge commit whose second parent added and then deleted a key, checked
   out at depth 1 as `actions/checkout` does: fails, from the commit scan,
   although the tree is clean.
6. The same merge shape with nothing planted: passes.
7. A field named `key` outside a Prismic mock: fails.
8. A Google-shaped key in a nested `src/lib/matching/` folder: fails (only
   root-level `matching/` is a capture).

Every case also checks that the planted value never appears in the output,
and every failing case must name its rule and file, so a crash cannot pass.
The keys are generated at run time, so no key-shaped string is committed.
The job's second step strips the allowlist and expects case 1 to fail, which
proves case 1 exercises the allowlist rather than passing on its own.
