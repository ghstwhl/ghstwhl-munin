# CLAUDE.md

Instructions for Claude Code sessions working in this repository.

## Project

Puppet module `ghstwhl-munin` (renamed from `ssm-munin`): manages the munin
master (`munin::master`), munin node (`munin::node`), and plugins
(`munin::plugin`). Puppet 8 and 9. The supported OS matrix is in
`metadata.json` and `README.md`.

The only runtime dependency is `puppetlabs/stdlib`. `puppetlabs/firewall` is
an optional integration and must never be added to `metadata.json`.

## Rules

- **Never merge a pull request and never merge a branch into `main`.** Merges
  are always performed manually by the maintainer. If the user says "commit
  and merge", they mean commit and push the feature branch; ask if unsure.
- Commit or push only when asked. Never force-push `main`.
- Every behaviour change needs tests; run the suite before reporting done.
- Every change bumps `version` in `metadata.json` using Semantic Versioning
  (MAJOR for incompatible changes, MINOR for backward-compatible features,
  PATCH for fixes and non-behavioural changes) and adds a matching
  `CHANGELOG.md` entry under that version. A change is not ready to merge
  without both; the release workflow keys off the version.
- Keep `README.md`, `CHANGELOG.md`, and `REFERENCE.md` in sync with behaviour
  changes. `CONTRIBUTING.md` has the full policy.

## Commands

Run from the repository root. Ruby 3.3.8 and Puppet 8.10.0 come from
`vendor/bundle`; PDK 4.0.1 is installed.

```sh
bundle exec rake spec                         # unit tests (100% resource coverage gate)
bundle exec rake validate                     # manifest and template syntax
bundle exec rake lint                         # puppet-lint
bundle exec rake metadata_lint                # metadata.json
bundle exec rake strings:generate:reference   # after changing @param docs or the API
bundle exec rake strings:validate:reference   # verify REFERENCE.md is current
```

If `bundle exec rake` fails with `cannot load such file -- .../rakefile`
(lowercase), the workspace mount has a case collision. Run
`bundle exec rake -f Rakefile <tasks>` and do not create a lowercase
`rakefile`. See `docs/DEVELOPMENT_NOTES.md#environment-traps`.

`rake spec` cleans `spec/fixtures` after a successful run.

## Tests

- rspec-puppet with `on_supported_os`; the matrix comes from `metadata.json`
  plus local FacterDB fixtures in `spec/fixtures/facts` for releases that
  upstream facterdb does not cover yet.
- `.fixtures.yml` supplies `puppetlabs/stdlib` and `puppetlabs/firewall`.
  Firewall is a test fixture only, not a runtime dependency.
- 100% resource coverage is enforced in `spec/spec_helper.rb`.
- Puppet 9 is tested with the 9.1.4 agent at `/opt/puppetlabs` (agent Ruby
  4.0.9); follow "Testing against Puppet 9" in `CONTRIBUTING.md`. The agent
  needs stdlib 10.2.0 and firewall 8.6.0 in `spec/fixtures/modules`.
- CI jobs in `.github/workflows/ci.yml` produce the checks
  `Authorize pipeline`, `Puppet ~> 8.0`, and `Puppet 9 agent`. The `puppet9`
  job builds its fixtures manually, so add any new fixture module there as
  well. Branch protection details are in `BRANCH_PROTECTION.md`.

## Environment and workflow notes

- Network and Forge access are available. `gh`, `python3`, and `actionlint`
  are not installed; use `ruby -rjson` for JSON work.
- The repository is a GitHub fork of `ssm/ssm-munin`. The web "Contribute"
  button defaults new PRs to the upstream repository; on the compare page
  change the base repository to `ghstwhl/ghstwhl-munin`. Detaching the fork
  is documented in `docs/DEVELOPMENT_NOTES.md#github-fork-and-pr-creation`.
- Firewall integration, CI design, toolchain quirks, and the initial review
  history are documented in `docs/DEVELOPMENT_NOTES.md`.
- Release packaging and the GitHub release workflow are covered by the
  `forge-release` skill (`.claude/skills/forge-release/SKILL.md`) and
  `.github/workflows/release.yml`.
