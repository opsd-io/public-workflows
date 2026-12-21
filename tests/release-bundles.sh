#!/usr/bin/env bash
# Exercise the reusable workflow without contacting GitHub or publishing a tag.
set -euo pipefail

cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
ruby -ryaml - "$tmp" <<'RUBY'
dir = ARGV.fetch(0)
bundle, release = %w[cli-release-bundle release-please].map do |name|
  workflow = YAML.load_file(".github/workflows/#{name}.yml")
  flag = workflow.dig(true, "workflow_call", "inputs", "qualify-candidate")
  abort "Qualification must be opt-in" unless flag.fetch("default") == false && flag.fetch("type") == "boolean"
  workflow.fetch("jobs")
end
abort unless release.dig("bundle", "with", "qualify-candidate") == "${{ inputs.qualify-candidate }}"
publish = bundle.fetch("publish")
abort unless publish.fetch("needs").sort == %w[linux macos]
jobs = publish.fetch("steps")
%w[linux macos].zip(%w[linux_amd64 darwin_arm64]).each do |job, platform|
  abort unless bundle.dig(job, "permissions", "contents") == "read"
  steps = bundle.dig(job, "steps")
  check, stage = steps.last(2)
  abort unless check.fetch("if") == "inputs.qualify-candidate"
  abort unless check.fetch("run").include?(%Q[qualify_candidate.rb "$RELEASE_TAG" #{platform} dist])
  abort unless stage.fetch("uses").start_with?("actions/upload-artifact@")
  abort unless jobs.any? { |step| step.dig("with", "name") == stage.dig("with", "name") && step.dig("with", "digest-mismatch") == "error" }
  File.write(File.join(dir, job), check.fetch("run"))
end
abort unless jobs[-2].fetch("run").include?('qualify_candidate.rb "$RELEASE_TAG" all dist')
File.write(File.join(dir, "upload"), jobs.last.fetch("run"))
RUBY

cd "$tmp"
export PATH="$tmp:$PATH" RUNNER_TEMP="$tmp" RELEASE_TAG=v1.2.3 CHECKOUT_REF=refs/tags/v1.2.3
mkdir -p scripts/ci dist published
cat > scripts/ci/qualify_candidate.rb <<'RUBY'
abort unless ARGV == [ENV.fetch("RELEASE_TAG"), ENV.fetch("PLATFORM"), "dist"]
RUBY
PLATFORM=linux_amd64 bash -e linux
PLATFORM=darwin_arm64 bash -e macos
if CHECKOUT_REF=main PLATFORM=linux_amd64 bash -e linux > /dev/null; then exit 1; fi

cat > gh <<'GH'
#!/usr/bin/env bash
set -euo pipefail
test "$1" = release && test "$3" = "$RELEASE_TAG" || exit 1
case "$2" in
  view) ls -1 published ;;
  download) test "$4" = --pattern; cat "published/$5" ;;
  upload)
    shift 3
    for file in "$@"; do
      test ! -e "published/${file##*/}"
      cp "$file" published/
      echo "$file" >> uploads
    done ;;
  *) exit 1 ;;
esac
GH
chmod +x gh
for platform in linux_amd64 darwin_arm64; do
  echo "$platform" > "dist/$platform.tar.gz"
  echo checksum > "dist/$platform.tar.gz.sha256"
done

# An interrupted upload can resume, but a conflict must stop the entire batch.
cp dist/linux_amd64.tar.gz published/
echo changed > published/linux_amd64.tar.gz
if bash upload > conflict; then exit 1; fi
grep -q 'differs from the candidate' conflict
test ! -f uploads
cp dist/linux_amd64.tar.gz published/
bash upload
test "$(wc -l < uploads)" -eq 3
diff -r published dist
bash upload
test "$(wc -l < uploads)" -eq 3
echo "PASS bundle qualification, interrupted upload, conflict and retry"
