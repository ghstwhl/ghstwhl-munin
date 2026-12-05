# Development notes

Engineering context for `ghstwhl-munin`, distilled from the development
session transcripts on 2026-12-04. Those transcripts live outside the
repository and are ephemeral in the dev container; this file is the durable
record. Update it when behaviour, tooling, or CI changes.

## Quick reference

| Task | Command |
| --- | --- |
| Unit tests (Puppet 8) | `bundle exec rake spec` |
| Syntax validation | `bundle exec rake validate` |
| puppet-lint | `bundle exec rake lint` |
| metadata.json lint | `bundle exec rake metadata_lint` |
| Regenerate `REFERENCE.md` | `bundle exec rake strings:generate:reference` |
| Verify `REFERENCE.md` | `bundle exec rake strings:validate:reference` |
| Full local check | `bundle exec rake spec validate lint` |

Puppet 9 verification is a separate procedure; see [Testing](#testing).

## History

### Initial review (2026-12-04)

The module was reviewed before modernization. Two high-severity findings
drove the first fixes; all findings were addressed by the "Phase 1 of uplift"
commit `cf5ce93`.

| Severity | Finding | Resolution |
| --- | --- | --- |
| High | `munin::node` accepted connections from any network: `bind_address` was `*` and the default `allow` list was empty, so no ACL directives were generated at all. | Default `allow` is `['127.0.0.1', '::1']`; tests assert the generated ACL. |
| High | `munin-conf.d` inherited mode `0644`, so the directory was not traversable by the `munin` or web-server users. | Directory mode is `0755`; a spec asserts it. |
| Medium | `$timeout` default referenced `$munin::params::node::timeout`, but that class was deleted in 0.3.0. | Default is `undef`. |
| Medium | Solaris used an invalid SMF service name (`smf:/munin-node`). | Solaris and SmartOS support removed entirely. |
| Medium | `munin::master::node_definition` resolved `config_root` from Hiera only, so a class-parameter override wrote definitions to the wrong directory. | `config_root` is a parameter and `munin::master` passes it to static definitions; exported definitions still require the Hiera value to be consistent, which is documented. |
| Medium | `munin::plugin` accepted `config => undef` but called `.empty` on it and passed it to a typed EPP. | Normalized with `pick($config, [])`; tests cover `undef`. |
| Medium | `ensure => present` without `source` or `content` silently created an empty executable plugin. | Added `fail()` guards for missing source/content and conflicting `target` combinations; tests cover each case. |
| Low | Bare `Array`/`Hash` types, dead `mastername` use, implicit ordering, dead branches, doc drift, stale metadata. | Types tightened; ordering made explicit via `require_file`; docs and metadata updated. |
| Tests | Buggy `logdir`/`rundir` contexts, a hardcoded service-name assertion, no coverage for collection modes or the defined type, and a `0` coverage gate. | Fixed; collection and defined-type specs added; coverage gate is now 100%. |

### Phase 1 uplift

Commit `cf5ce93` modernized the module and released version `1.0.0`:
Puppet requirement `>= 8.0.0 < 10.0.0`; publisher renamed from `ssm` to
`ghstwhl`; project moved to `ghstwhl/ghstwhl-munin`. CentOS, RHEL, and
Oracle Linux support was removed (the changelog's reason: "They went evil");
OpenBSD, Solaris, and SmartOS data were removed; the supported matrix is now
Ubuntu 24.04/26.04, Debian 12/13, FreeBSD 14/15, Arch Linux (rolling), and
DragonFly BSD 6.2/6.4. The obsolete Travis, AppVeyor, GitLab CI, and
`.sync.yml` configuration was removed.

Commit `576bf9e` added the optional firewall integration.
Commit `3e3ff1a` added `BRANCH_PROTECTION.md` and the firewall fixture to the
Puppet 9 CI job.

## Toolchain and environment

Development currently runs in the `puppet_v9` dev container, which mounts
this repository at `/workspaces/ghstwhl-munin`. The repository's own
`.devcontainer` is a stock PDK image; it does not provide the Puppet 9 agent.

- Dev container: Ubuntu 26.04 with Ruby 3.3.8, Bundler 2.5.22, PDK 4.0.1,
  and Puppet 8.10.0 installed in `vendor/bundle`.
- Puppet 9: agent 9.1.4 under `/opt/puppetlabs`, with agent Ruby 4.0.9.
  The p9 control repo at `/workspaces/puppet_v9` supplies stdlib 10.2.0 and
  firewall 8.6.0 for manual verification.
- Network access is available, including RubyGems and the Puppet Forge.
- `gh`, `python3`, and `actionlint` are not installed. Use
  `ruby -rjson` for JSON parsing. `actionlint` can be downloaded to `/tmp`
  when validating workflow changes; that copy is ephemeral.
- If a fresh container's `bundle install` fails while building the `fiddle`
  gem, install `libffi-dev` and `pkg-config`. If `bundle` is missing but
  `bundle3.3` exists, symlink it into `/usr/local/bin` (the p9 dev container
  AGENTS.md requires such tools to be added to the dev container, not just
  the running session).

## Testing

The unit suite is rspec-puppet. At the time of writing (2026-12-04) it has
**1149 examples** with **100% resource coverage** under both Puppet 8.10.0
and Puppet 9.1.4.

### Fixtures and facts

- `.fixtures.yml` supplies `puppetlabs/stdlib` and `puppetlabs/firewall`.
  The firewall module is a test fixture only; it is not a runtime dependency
  and must not be added to `metadata.json`.
- `on_supported_os` reads the matrix from `metadata.json`. Upstream facterdb
  4.5.0 has no facts for Ubuntu 26.04, FreeBSD 15, or DragonFly 6.2/6.4, so
  local fixtures live in `spec/fixtures/facts/`. `spec/spec_helper.rb` points
  `FACTERDB_SEARCH_PATHS` at them and pins `default_facter_version` to 4.10
  so the matrix does not move when Facter is upgraded.
- `bundle exec rake spec` cleans `spec/fixtures` after a successful run.

### Puppet 9 procedure

Puppet 9 is not published on RubyGems, so it is tested through the agent
package. The full procedure is in `CONTRIBUTING.md`; the essentials:

```sh
gem_home=/tmp/puppet9-test-gems

/opt/puppetlabs/puppet/bin/gem install --install-dir "$gem_home" \
  --no-document --no-wrappers \
  rspec rspec-puppet rspec-puppet-facts facterdb deep_merge \
  'mocha:<3' pathspec puppet-lint rspec-github

# RubyGems 4 mis-resolves these against the agent's Puppet 9.
/opt/puppetlabs/puppet/bin/gem install --install-dir "$gem_home" \
  --no-document --no-wrappers --ignore-dependencies \
  'puppetlabs-syntax:7.2.1' 'puppetlabs_spec_helper:9.0.1'

bundle exec rake spec_prep

rspec_exe=$(ls -d "$gem_home"/gems/rspec-core-*/exe/rspec | tail -1)
GEM_HOME="$gem_home" \
GEM_PATH="$gem_home:$(/opt/puppetlabs/puppet/bin/gem env gempath)" \
  /opt/puppetlabs/puppet/bin/ruby "$rspec_exe" spec/classes spec/defines
```

Why the pins: `puppetlabs_spec_helper` requires `mocha < 3`, and RubyGems 4
cannot resolve `puppetlabs-syntax`/`puppetlabs_spec_helper` against the
agent's Puppet 9 without `--ignore-dependencies`.

The CI `puppet9` job builds fixtures manually rather than using
`spec_prep`. It installs stdlib 10.2.0 **and** firewall 8.6.0 into
`spec/fixtures/modules`; any new fixture module used by the specs must be
added there too.

### Acceptance tests

Litmus acceptance specs live in `spec/acceptance/` and use images from
`provision.yaml`. They are not part of CI. Export/collect behaviour depends
on PuppetDB and can only be verified with a real acceptance run;
rspec-puppet covers catalogue compilation only.

## CI and branch protection

`.github/workflows/ci.yml` runs on `pull_request`, submitted
`pull_request_review`, and `workflow_dispatch`.

- The `authorize` job runs without secrets and outputs `trusted`. It is true
  when the PR author is `OWNER`, `MEMBER`, or `COLLABORATOR`, when such a
  contributor approves the PR, or on a manual dispatch.
- `spec` (Puppet 8 unit tests, validate, lint) and `puppet9` (agent-based
  unit tests) run only when `trusted == true`.
- `FORGE_API_KEY` comes from the `development` environment and is scoped to
  the agent-install step; the apt auth file is deleted immediately and
  checkouts use `persist-credentials: false`.
- `concurrency` cancels stale runs; the event name is part of the group so an
  approval run does not cancel a PR run.

Required check names are `Authorize pipeline`, `Puppet ~> 8.0`, and
`Puppet 9 agent`. Setup instructions are in `BRANCH_PROTECTION.md`.

**Important:** GitHub treats `successful`, `skipped`, and `neutral` required
checks as satisfied. Because the workflow skips the test jobs for untrusted
authors, an untrusted PR can satisfy the required checks without running the
tests. Require an approving review (which needs a second maintainer, since
self-approval is not allowed) or change the workflow if that matters.

## Release automation

`.github/workflows/release.yml` implements the GitHub half of a module
release. It runs on `push` to `main` and on manual dispatch, and:

1. Reads `name` and `version` from `metadata.json`, accepting only
   `ghstwhl-munin` and a semver version.
2. No-ops when a GitHub release for `v<version>` already exists. A tag that
   exists at a different commit is an error, so a fresh artifact is never
   attached to an old tag.
3. Installs PDK 3.4.0 from RubyGems, runs `pdk build --force`, and verifies
   the tarball with
   `.claude/skills/forge-release/scripts/verify-forge-package.rb`.
4. Extracts the matching `CHANGELOG.md` section, creates the `v<version>`
   tag, and publishes a GitHub release with the tarball and a SHA-256
   checksum attached.

The job uses the `release` environment and `contents: write`. It does not
upload to the Forge: the attached tarball is the Forge-ready artifact and the
upload remains a manual step. A release created with `GITHUB_TOKEN` does not
trigger other workflows, so a future Forge-publish workflow would need
`workflow_run` or a personal access token.

Merging the commit that adds this workflow releases the current
`metadata.json` version immediately if no matching tag or release exists yet.
The versioning rule makes a version bump part of every subsequent change, so
each later merge releases exactly the version carried by that change.

The `forge-release` skill (`.claude/skills/forge-release/SKILL.md`) documents
the manual packaging and release procedure, including the Forge upload.

Build differences: PDK 3.4.0 (CI) honours `/docs/` in `.pdkignore`; PDK 4.1.0
(the dev container) force-includes `docs/**` through `puppet-modulebuilder`
2.1.0. Both artifacts pass the verifier, which treats shipped internal docs as
a warning. `.pdkignore` also lists the dev-only root files (`CLAUDE.md`,
`CONTRIBUTING.md`, `BRANCH_PROTECTION.md`, `pdk.yaml`, `provision.yaml`) that
PDK 3.4.0 would otherwise include.

## Firewall integration (optional)

`munin::node` accepts `manage_firewall` (`Optional[Boolean]`, default
`undef`):

- `undef` — create rules only when `Class['firewall']` is already declared and
  the kernel is Linux.
- `true` — declare `firewall` and create the rules.
- `false` — never create rules.

Design constraints:

- **No hard dependency.** `puppetlabs/firewall` is not in `metadata.json` and
  must stay out; users may manage firewalls another way.
- Detection uses `defined(Class['firewall'])`, not `module_directory()`.
  Installed is not the same as managed, and the user's requirement was to use
  the module only when it is actually in use.
- `defined()` only sees resources already in the catalog at that point, so
  `firewall` must be declared **before** `munin::node`. A `->` relationship
  does not help. This is documented in the README.
- Rules are created for each unique IP address or CIDR in `allow`, skipping
  regex entries (which the node configuration accepts but a firewall source
  cannot use): TCP `bind_port`, source, `jump => 'accept'`, and
  `protocol => 'IPv4'` or `'IPv6'`.
- Rules are Linux-only because the firewall provider is iptables/ip6tables.
  Forcing `manage_firewall => true` on another kernel fails loudly.
- puppetlabs/firewall 7.0.0 renamed `provider` to `protocol` and removed
  `action` in favour of `jump`. The module targets firewall 7 or later; 8.6.0
  is used in the control repo and tests.
- Specs are in `spec/classes/munin_node_spec.rb` and cover detection,
  IPv4/IPv6, regex filtering, a custom `bind_port`, disabling the rules, and
  the non-Linux failure.

## GitHub fork and PR creation

`ghstwhl/ghstwhl-munin` is a GitHub **fork** of `ssm/ssm-munin`. GitHub's
"Contribute" button and the compare page default a fork's PR base to the
upstream repository; there is no setting to change that default.

Options:

1. Keep the fork and switch the **base repository** on the compare page to
   `ghstwhl/ghstwhl-munin` (base branch `main`). A direct compare URL is
   `https://github.com/ghstwhl/ghstwhl-munin/compare/main...<branch>?expand=1`.
   With `gh`: `gh pr create --repo ghstwhl/ghstwhl-munin --base main`.
2. Detach the fork permanently: **Settings → General → Danger Zone → Leave
   fork network**. The repository qualifies while it is public, under 1 GB,
   and has no child forks. Detaching is permanent and loses issues, pull
   requests, wikis, stars, watchers, comments, child forks, and other
   metadata; git history is preserved. At the time of writing (2026-12-04)
   there was an open PR (#2), so check open PRs/issues first. GitHub Support
   can detach with issue/PR history preserved if that matters.

**PR merges are always manual.** Never merge a PR or a branch into `main`
from an agent session; commit and push the feature branch and stop.

## Environment traps

### Lowercase `rakefile` case collision

The `/workspaces` bind mount can behave case-insensitively. A stale lowercase
`rakefile` entry can exist because of an editor write or a previous checkout;
plain `bundle exec rake` then fails with:

```text
LoadError: cannot load such file -- /workspaces/ghstwhl-munin/rakefile
```

Workaround: run rake with an explicit Rakefile:

```sh
bundle exec rake -f Rakefile spec validate lint
```

Do not create a lowercase `rakefile`, and be careful with `rm` on either
spelling: on a case-insensitive mount it can remove the real `Rakefile`.

### Other traps

- `rake spec` cleans `spec/fixtures` when it succeeds; rerun `spec_prep` (or
  use the manual fixture commands) before a Puppet 9 run.
- The p9 agent's Ruby is 4.0.9; the bundle Ruby is 3.3.8. Do not mix gem
  homes between them.
- `python3` and `gh` are unavailable in the standard container; `ruby` and
  `curl` are reliable substitutes.

## Known follow-ups (2026-12-04)

- Configure branch protection using `BRANCH_PROTECTION.md`; it is not enabled
  merely by having the document or the workflow.
- Add `'~> 9.0'` to the CI test matrix once the Puppet 9 gem is published on
  RubyGems (today the agent package is the only way to test Puppet 9).
- Update the GitHub repository homepage, which still points at
  `https://forge.puppetlabs.com/ssm/munin`, to the current Forge page.
- Decide whether to detach the fork from `ssm/ssm-munin`; see
  [GitHub fork and PR creation](#github-fork-and-pr-creation).
- Verify exported-resource collection with a PuppetDB-backed acceptance run;
  the unit suite only checks catalogue compilation.

## Repository conventions

- Parameters live in Hiera data (`data/common.yaml`, `data/osfamily/*.yaml`),
  not in a params class. The hierarchy is OS family, then common.
- Exported resources and collection are isolated in `munin::node::export` and
  `munin::master::collect` so `storeconfigs` warnings only appear when those
  features are used.
- `REFERENCE.md` is generated by Puppet Strings from the `@param` comments;
  regenerate it after API or documentation changes.
- Every change bumps `metadata.json` per Semantic Versioning and adds a
  `CHANGELOG.md` entry under the matching version; see
  `CONTRIBUTING.md#versioning-and-changelog`. `CHANGELOG.md` follows Keep a
  Changelog. `README.md` and `CONTRIBUTING.md` are also part of the change.
- Tests are mandatory for behaviour changes; the suite enforces 100%
  resource coverage.
