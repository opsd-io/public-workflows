#!/usr/bin/env bash
# Exercise the release commit step with a local remote. No GitHub token or API required.
set -euo pipefail

cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
ruby -ryaml -e '
  workflow = YAML.load_file(ARGV[0])
  abort "Coverage must be opt-in" unless workflow.fetch(true).dig("workflow_call", "inputs", "update-cli-coverage", "default") == false
  steps = workflow.dig("jobs", "release", "steps")
  puts steps.find { |step| step["name"] == "Update source version file" }.fetch("run")
' .github/workflows/release-please.yml > "$tmp/update.sh"

export RUNNER_TEMP="$tmp" VERSION_FILE=version.rb GIT_ALLOW_PROTOCOL=file
export RELEASE_PR='{"headBranchName":"release-please--branches--main","title":"chore(main): release 0.5.0"}'
branch=release-please--branches--main
git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/work"
cd "$tmp/work"
git config user.name Test
git config user.email test@example.test
git remote add origin "$tmp/origin.git"
mkdir -p scripts/ci/coverage "$tmp/cli-coverage"
echo 'VERSION = "0.4.1"' > version.rb
echo 'original' > README.md
cat > scripts/ci/coverage/release.rb <<'RUBY'
report, readme, version = ARGV
abort "missing coverage" unless File.read(report).strip == "passed"
File.write(readme, "coverage for #{version}\n")
RUBY
git add .
git commit -qm base
export GITHUB_SHA
GITHUB_SHA="$(git rev-parse HEAD)"
git push -q origin main

prepare() {
  git checkout -q --detach "$GITHUB_SHA"
  git branch -f "$branch" HEAD
  git push -q --force origin "$branch"
}

prepare
UPDATE_CLI_COVERAGE=false bash "$tmp/update.sh"
test "$(git show "origin/$branch:README.md")" = original
test "$(git show "origin/$branch:version.rb")" = 'VERSION = "0.5.0"'

prepare
export UPDATE_CLI_COVERAGE=true
if bash "$tmp/update.sh" >"$tmp/log" 2>&1; then exit 1; fi
test "$(git rev-parse "origin/$branch")" = "$GITHUB_SHA"

echo passed > "$tmp/cli-coverage/coverage.json"
bash "$tmp/update.sh"
commit="$(git rev-parse "origin/$branch")"
test "$(git rev-parse "$commit^")" = "$GITHUB_SHA"
test "$(git show "$commit:README.md")" = 'coverage for 0.5.0'
test "$(git show "$commit:version.rb")" = 'VERSION = "0.5.0"'
git checkout -q --detach "$GITHUB_SHA"
bash "$tmp/update.sh"
test "$(git rev-parse "origin/$branch")" = "$commit"

git checkout -q main
git commit -qm newer --allow-empty
git push -q origin main
git checkout -q --detach "$GITHUB_SHA"
if bash "$tmp/update.sh" >"$tmp/log" 2>&1; then exit 1; fi
grep -q 'current qualified main commit' "$tmp/log"
test "$(git rev-parse "origin/$branch")" = "$commit"
echo "PASS release coverage, opt-out, missing input, retry and stale main"
