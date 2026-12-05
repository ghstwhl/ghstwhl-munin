---
name: forge-release
description: Package ghstwhl-munin into a Puppet Forge-compliant tarball and release it on GitHub. Use when asked to bump the module version, build pkg/ghstwhl-munin-*.tar.gz, verify Forge metadata or package structure, create a vX.Y.Z tag or GitHub release, or prepare an artifact for the Puppet Forge.
argument-hint: "[version]"
---

# Forge-ready release for ghstwhl-munin

Produces `pkg/ghstwhl-munin-<version>.tar.gz` — the exact artifact the Puppet
Forge accepts — and, when asked, tags and publishes it as a GitHub release.
The automated path is `.github/workflows/release.yml`, which runs after a
version bump merges to `main`.

The Forge's publishing flow is: create a Forge account, prepare the module,
add `metadata.json`, build a tarball, and upload it through the Forge web
interface. This skill covers the middle steps and the GitHub release; the
Forge upload remains a deliberate final step.

## Guardrails

- Never merge a pull request or merge a branch into `main`. Merges are manual.
- Commit, push, tag, and create a release only when the user asks. Confirm
  before any outward-facing action.
- A Forge version is permanent: a released version cannot be replaced or
  deleted. Check `metadata.json` and the artifact before uploading.
- `puppetlabs/firewall` is an optional integration only. It must never appear
  in `metadata.json`.
- Do not upload GitHub's auto-generated "Source code (tar.gz)" to the Forge.
  It is not the PDK build: its top-level directory and contents differ.

## Repo facts

| Item | Value |
| --- | --- |
| Module / artifact | `ghstwhl-munin` / `pkg/ghstwhl-munin-<version>.tar.gz` |
| Forge publisher | `ghstwhl` (must match the `metadata.json` name prefix) |
| Version source | `version` in `metadata.json` |
| Build tool | `pdk build --force` |
| CI build | `.github/workflows/release.yml`, PDK 3.4.0 from RubyGems |
| Dev container | PDK 4.1.0 at `/usr/local/bin/pdk` |
| Verifier | `.claude/skills/forge-release/scripts/verify-forge-package.rb` |

## 1. Choose and prepare the version

1. If `$ARGUMENTS` names a version, use it. Otherwise ask for the release
   version; do not guess.
2. It must be semantic versioning `X.Y.Z` (a prerelease suffix is allowed) and
   greater than the current `metadata.json` version. Use the highest level
   for the whole change set: MAJOR for incompatible changes, MINOR for
   backward-compatible features, PATCH for fixes and non-behavioural changes
   (see `CONTRIBUTING.md#versioning-and-changelog`).
3. Update:
   - `metadata.json` → `version`.
   - `CHANGELOG.md` → move the `[Unreleased]` entries under
     `## [X.Y.Z] - YYYY-MM-DD` and keep an empty `## [Unreleased]` section at
     the top.
   - `README.md` / `REFERENCE.md` when behaviour, parameters, or the API
     changed. Regenerate `REFERENCE.md` with
     `bundle exec rake strings:generate:reference`.
4. Commit only if the user asked; see step 5.

## 2. Run the pre-flight checks

```sh
bundle exec rake spec validate lint metadata_lint
bundle exec rake strings:validate:reference
```

If `bundle` is not installed (this dev container has Bundler but no `bundle`
binstub), use PDK's pass-through:

```sh
pdk bundle exec rake -f Rakefile spec validate lint metadata_lint
pdk bundle exec rake -f Rakefile strings:validate:reference
```

`pdk bundle` runs against Puppet 9.1.4/Ruby 4.0.10; the canonical commands use
Puppet 8.10.0 from `vendor/bundle`. Prefer the canonical commands when
available. `rake spec` cleans `spec/fixtures` after a successful run.

## 3. Build

```sh
pdk build --force
```

Expected: `pkg/ghstwhl-munin-<version>.tar.gz`. `pkg/` is gitignored; never
commit it. `pdk build` packages according to `.pdkignore`, which excludes
`.github/`, `.claude/`, `spec/`, `vendor/`, and the dev-only root files. PDK
3.4.0 (CI) also excludes the internal `docs/`; PDK 4.1.0 force-includes it.

## 4. Verify the artifact

```sh
ruby .claude/skills/forge-release/scripts/verify-forge-package.rb \
  "pkg/ghstwhl-munin-<version>.tar.gz" \
  --name ghstwhl-munin --version "<version>"
```

The command must exit 0 and print `OK`. It checks:

- `metadata.json` is present, valid JSON/UTF-8, and has `name`, `version`,
  `author`, `license`, `summary`, `source`, and `dependencies`.
- `name` is lowercase `<forge-user>-<module>` and matches the artifact.
- `version` is semver and matches the filename and top-level directory.
- `license` is an SPDX identifier (this module uses `Apache-2.0`).
- Dependencies use `namespace/module` names and declare
  `puppetlabs/stdlib`; `puppetlabs/firewall` is rejected.
- The `puppet` requirement has an explicit lower and upper bound.
- Tags, OS support, and optional links are well-formed.
- The tarball is at most 10 MB, is named `<name>-<version>.tar.gz`, contains
  one top-level `<name>-<version>/` directory, has no symlinks, and does not
  ship VCS, CI, build, or development files.

Warnings (for example, PDK 4.1.0 force-including `docs/`) are informational;
errors must be fixed before releasing.

## 5. Tag and release on GitHub

Only after the user confirms. The release commit must be on `main`; if it is
on a feature branch, push the branch and stop — the maintainer merges.

With `gh` (not installed in the standard dev container, but present on GitHub
runners and in many environments):

```sh
version="<version>"
artifact="pkg/ghstwhl-munin-${version}.tar.gz"
notes_file=$(mktemp)

VERSION="${version}" NOTES_FILE="${notes_file}" ruby -e '
  version = ENV.fetch("VERSION")
  lines = File.readlines("CHANGELOG.md", chomp: true)
  start = lines.index { |line| line.match?(/\A##\s+\[?#{Regexp.escape(version)}\]?(?:\s|$)/) }
  abort "CHANGELOG.md has no section for #{version}" unless start
  body = lines[(start + 1)..].take_while { |line| !line.match?(/\A##\s/) }
  body.shift while body.first&.strip&.empty?
  body.pop while body.last&.strip&.empty?
  abort "CHANGELOG.md section for #{version} is empty" if body.empty?
  File.write(ENV.fetch("NOTES_FILE"), body.join("\n") + "\n")
'

(cd "$(dirname "${artifact}")" && sha256sum "$(basename "${artifact}")") > "${artifact}.sha256"
git tag -a "v${version}" -m "Release ${version}"
git push origin "v${version}"
gh release create "v${version}" "${artifact}" "${artifact}.sha256" \
  --repo ghstwhl/ghstwhl-munin \
  --title "ghstwhl-munin ${version}" \
  --notes-file "${notes_file}"
```

Without `gh`:

1. Create and push the tag with the `git tag`/`git push` commands above.
2. Open `https://github.com/ghstwhl/ghstwhl-munin/releases/new?tag=v<version>`.
3. Title it `ghstwhl-munin <version>`, paste the changelog section, attach the
   tarball and its `.sha256` file, and publish.

Automated path: after the maintainer merges the version bump to `main`,
`.github/workflows/release.yml` builds the package, runs the verifier,
extracts the release notes from `CHANGELOG.md`, creates the `v<version>` tag,
and publishes the GitHub release with the tarball and checksum attached. It
skips when a release for that version already exists, so merges without a
version bump are no-ops. It runs from `main` only and uses the `release`
environment; add required reviewers there to gate releases. It does not
upload to the Forge.

## 6. Optional: publish to the Puppet Forge

Only on explicit request. The Forge account must be `ghstwhl`, and the version
must not already be published.

- Web interface: `https://forge.puppet.com` → **Publish** → upload the
  tarball → **Upload Release**.
- CLI (experimental): `pdk release publish "${artifact}" --forge-token "$PDK_FORGE_TOKEN"`.

The Forge API key is a secret; never commit it or put it in the workflow file.

## Troubleshooting

- **PDK 4.1.0 includes `docs/`**: `puppet-modulebuilder` 2.1.0 force-includes
  `docs/**`. The verifier warns; CI uses PDK 3.4.0, which excludes it. Both
  packages are Forge-valid.
- **PDK 3.4.0 includes extra root files**: 3.4.0 has a smaller built-in ignore
  list. `.pdkignore` now lists the dev-only root files; keep it updated when
  adding top-level tooling.
- **`bundle: command not found`**: use
  `pdk bundle exec rake -f Rakefile ...`.
- **`v<version>` already exists**: that version was already released. Bump
  the version; do not reuse it.
- **`gh: command not found`**: use the web-interface fallback, or let the
  release workflow run on `main`.
- **Verifier errors**: fix `metadata.json` or the build inputs and rebuild.
  Never patch the tarball after verification.

## Sources

- Publishing modules:
  <https://help.puppet.com/core/current/Content/PuppetCore/modules_publishing.htm>
- Module metadata:
  <https://help.puppet.com/core/current/Content/PuppetCore/modules_metadata.htm>
- `pdk build`: `pdk help build`
