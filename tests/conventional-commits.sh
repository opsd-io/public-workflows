#!/usr/bin/env bash
set -euo pipefail

# Run the actual workflow step against local GitHub API responses.
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).fetch("jobs").fetch("validate").fetch("steps").first.fetch("run")' \
  .github/workflows/conventional-commits.yml > "$tmp/validate.sh"

cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
set -eu
case "$*" in
  "api repos/test/repo/pulls/1") printf '%s\n' "$PR" ;;
  "api --paginate repos/test/repo/pulls/1/commits")
    printf '%s\n' "$PAGES"
    exit "${API_STATUS:-0}" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH" GH_REPO=test/repo PR_NUMBER=1 ALLOWED_SCOPES=ci,workflows
export PR='{"title":"fix(ci): validate commits","head":{"ref":"fix/validate"}}'
export PAGES
failures=0

check() {
  local result=0
  bash "$tmp/validate.sh" > "$tmp/output" 2>&1 || result=$?
  if [[ "$result" == "$2" ]] && grep -Fq "$3" "$tmp/output"; then
    echo "PASS $1"
  else
    echo "FAIL $1 (status $result)"
    cat "$tmp/output"
    failures=$((failures + 1))
  fi
}

PAGES='[{"parents":[{}],"commit":{"message":"fix(ci)!: validate subjects\n\nDetails\n\nRefs #226\nBREAKING CHANGE: new behavior"}}]'
check "body and trailers" 0 "Valid pull request title"
PAGES='[{"parents":[{},{}],"commit":{"message":"Merge branch main into fix/validate"}}]'
check "merge commit" 0 "Valid pull request title"
PAGES+=$'\n''[{"parents":[{}],"commit":{"message":"Merge fake\n\nfix(ci): valid body"}}]'
check "single-parent commit on page two" 1 "Invalid commit title: Merge fake"
PAGES='[{"parents":[],"commit":{"message":"bad root"}}]'
check "root commit" 1 "Invalid commit title: bad root"
PAGES='[{"parents":[{}],"commit":{"message":"\nfix(ci): missing subject"}}]'
check "empty subject" 1 "Invalid commit title:"
PAGES='[]'
API_STATUS=1 check "commit API failure" 1 "Valid pull request title"
PR='{"title":"invalid","head":{"ref":"fix/validate"}}' check "invalid PR title" 1 "Invalid pull request title"
PR='{"title":"fix(other): change","head":{"ref":"fix/validate"}}' check "PR scope" 1 "is not allowed"
PR='{"title":"chore(main): release 1.2.3","head":{"ref":"release-please--branches--main"}}' \
  check "release PR" 0 "Release Please pull request accepted"
exit "$failures"
