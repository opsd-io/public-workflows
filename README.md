<a href="https://opsd.io/">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://opsd.io/logo_white.svg">
    <img src="https://opsd.io/logo_dark.svg" alt="OPSd" width="136" height="44">
  </picture>
</a>

# Public GitHub Actions workflows

Reuse OPSd checks in your repository, prepare releases and publish CLI
bundles. Start with the [Terraform module checks](#terraform-module-checks)
or browse the [workflow definitions](.github/workflows).

## Terraform module checks

Use the reusable workflow from a repository workflow:

```yaml
name: Terraform module

on:
  push:
    branches: [main]
  pull_request:

jobs:
  checks:
    uses: opsd-io/public-workflows/.github/workflows/terraform-module.yml@main
    with:
      working-directory: .
```

The workflow runs the module checks in parallel with Terraform and OpenTofu: formatting, initialization without a backend, validation, TFLint, and Checkov security checks. Terraform and OpenTofu versions can be overridden through workflow inputs.

This repository also runs `actionlint` against its own GitHub Actions workflows to catch invalid syntax, expressions, action inputs, and reusable workflow interfaces.

For production use, prefer a versioned tag or commit SHA instead of `@main`.

## Runner requirements

Terraform module checks use GitHub-hosted `ubuntu-latest` runners with
`contents: read`. They run without a backend, cloud credentials or access
to the self-hosted pool used for private integration tests.

### Optional self-hosted bundle runners

CLI release bundles default to `ubuntu-latest` and `macos-latest`. When
overriding `linux-runner` or `macos-runner` with self-hosted labels, allow
the calling repository to use the selected runner group.

Both self-hosted runners need these tools for the runner service account.

- `rbenv`
- the `ruby-build` plugin for `rbenv`
- `git`, `curl`, and standard shell tools

The final upload job uses `gh` on GitHub-hosted Ubuntu. The native
build runners do not upload releases.

Ruby is selected from the repository's `.ruby-version` file. The runner should
have that version installed through `rbenv`, or the `ruby-build` plugin must be
able to build it. Ruby must not be installed separately through Homebrew.

#### Linux runner

The Linux runner needs a compiler toolchain and Ruby build dependencies. On
Ubuntu, install at least:

```text
build-essential libffi-dev libyaml-dev libssl-dev zlib1g-dev
```

The runner service user must own its `rbenv` directory and have the
`ruby-build` plugin under `${RBENV_ROOT}/plugins/ruby-build`.

#### macOS runner

The macOS runner needs Xcode Command Line Tools. `ruby-build` may use Homebrew
libraries such as `openssl@3` and `libyaml` as build dependencies, but Ruby
itself is installed and selected only through `rbenv`.

On macOS 26, the workflow applies a compatibility workaround for the macOS 27
SDK when compiling Ruby. macOS 27 and newer use the normal Ruby build path.

The workflow supplies `GH_TOKEN` automatically from the workflow token, so no
personal access token should be stored on the runner. The calling repository
must grant `contents: write` permission to the job.

## Release Please

Use the centralized release workflow from a repository workflow:

```yaml
name: Release

on:
  push:
    branches: [main]

permissions:
  contents: write
  issues: write
  pull-requests: write

jobs:
  release:
    uses: opsd-io/public-workflows/.github/workflows/release-please.yml@main
    with:
      release-type: terraform-module
```

The workflow creates or updates a release PR and, after that PR is merged, creates the version tag and GitHub release. It applies a shared release-notes layout with `🚀 Features` first, followed by fixes, performance, documentation, dependencies, refactoring, and maintenance. Repositories should use Conventional Commits, for example `feat: add ...` or `fix: correct ...`.

The reusable workflow runs Release Please in manifest mode. By default it writes
`release-please-config.json` from the inputs and passes that file together with
`.release-please-manifest.json` to the action. The `release-type` input configures
the generated package; it is not passed as the action's standalone `release-type`
option because that option selects a different mode and makes the config and
manifest files ineffective. For a deliberate repository-specific exception,
commit a custom config file and set `config-file` to its path. The workflow then
skips generating the shared config and still passes the selected manifest file.

Current callers use these settings:

| Caller workflow | Strategy and settings | Purpose |
| --- | --- | --- |
| `public-workflows/.github/workflows/opsd-release-please.yml` | `simple` | Releases this workflow repository. |
| `opsd-cli/.github/workflows/opsd-release-please.yml` | `ruby`, `lib/opsd/version.rb`, component `opsd`, initial version `0.1.0`; also candidate qualification, CLI coverage, and bundle publication | Keeps the gem source version, release and CLI artifacts aligned. |
| `modules-digitalocean/.github/workflows/opsd-release-please.yml` | `simple`, initial version `0.1.0` | Releases the DigitalOcean module. |
| `modules-kubernetes/.github/workflows/opsd-release-please.yml` | `simple`, initial version `0.1.0` | Releases the Kubernetes module. |

These callers use the generated shared config; none sets a custom `config-file`
or `manifest-file`. The module repositories reference this workflow at `main`;
the CLI currently pins a workflow commit and must update that pin before the
manifest-mode fix can affect its releases.

For repositories whose source contains a release version, pass the matching
strategy and version file. For example, a Ruby application can use:

```yaml
with:
  release-type: ruby
  version-file: lib/opsd/version.rb
```

Release Please will update that file in the release PR so the source version,
tag, changelog, and generated artifacts remain aligned.

### Optional CLI coverage

The `update-cli-coverage` input defaults to `false`. OPSd CLI enables it
with `version-file` after the Linux qualification uploads `cli-unit-coverage`
in the same workflow run. The release step downloads `coverage.json` and
runs the caller's `scripts/ci/coverage/release.rb` from the qualified `main`
checkout. It supplies the report path, a temporary copy of the release PR's
README and the candidate version. The step stages the updated README with
the version file and pushes once to `release-please--branches--main`.

A missing or rejected report or a stale release branch stops the update.
The option uses the existing runner, token permissions and outputs. No
additional secrets are required. Run `bash tests/release-coverage.sh` with
Git, Ruby and jq for an offline check.

### Merge policy

Repositories using this workflow must use squash merging for pull requests
targeting the release branch. Regular merge commits and rebase merges must be
disabled by the repository branch protection or ruleset configuration.

This is required because Release Please builds release notes from Conventional
Commits. A regular merge commit can contain both the pull request title and the
original commit message, causing the same change to appear twice in the
generated changelog. Squash merging produces one canonical release commit and
one changelog entry per pull request.

The OPSd repository rulesets are managed centrally and should set the allowed
pull request merge methods to `squash` for repositories using Release Please.

## CLI release bundles

Use the reusable CLI release workflow from a repository workflow triggered by a
version tag:

```yaml
name: Release bundle

on:
  push:
    tags:
      - 'v*.*.*'

permissions:
  contents: write

jobs:
  bundle:
    uses: opsd-io/public-workflows/.github/workflows/cli-release-bundle.yml@main
```

The workflow runs tests and builds Linux x64 and macOS ARM64 bundles in
parallel with read-only repository access. Each runner uses `.ruby-version`.
Both archives and SHA-256 files are staged as separate platform artifacts
for seven days. Only the final GitHub-hosted Ubuntu job has `contents: write`
and uses the built-in token for release uploads. No caller secrets are needed.

Both paths support `qualify-candidate`, which defaults to `false`.
Choose the inputs for the workflow you call.

- [Release Please](.github/workflows/release-please.yml) uses `publish-bundle: true`
  to build a bundle for a newly created release. It passes the tag to the
  bundle workflow automatically.
- [CLI release bundle](.github/workflows/cli-release-bundle.yml) accepts
  `release-tag` and `checkout-ref` directly. When qualifying a candidate,
  set `release-tag` to the exact tag. If supplied, `checkout-ref` must
  match the tag or its full tag ref.

The tagged repository must provide
`scripts/ci/qualify_candidate.rb`. The workflow runs it with the tag,
`linux_amd64` or `darwin_arm64`, and `dist` on each native runner. The final job
requires matching checkout revisions, verifies both artifact downloads and
runs the same script with `all` against the combined directory before upload.

To resume a partial upload, retry failed jobs in the same run while artifacts
are available. Identical assets are skipped. A conflicting asset stops the
upload without replacing published files. Run `bash tests/release-bundles.sh`
to check these paths offline with a simulated release.

See the [central OPSd contribution guide](https://github.com/opsd-io/.github/blob/main/CONTRIBUTING.md)
for workflow conventions, linting, security requirements, and validation
expectations.
