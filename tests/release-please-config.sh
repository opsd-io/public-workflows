#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml -e '
  workflow = YAML.load_file(ARGV[0])
  workflow_call = workflow.fetch(true).fetch("workflow_call")
  inputs = workflow_call.fetch("inputs")
  abort "release type should remain a wrapper input" unless inputs.key?("release-type")
  steps = workflow.fetch("jobs").fetch("release").fetch("steps")
  generator = steps.find { |step| step["name"] == "Create shared Release Please configuration" }
  abort "default config generation should be conditional" unless generator.fetch("if").include?("inputs.config-file")
  abort "generated config should include the selected release type" unless generator.fetch("run").include?("${{ inputs.release-type }}")

  action = steps.find { |step| step["uses"]&.start_with?("googleapis/release-please-action@") }
  with = action.fetch("with")
  abort "action must use config-file" unless with["config-file"] == "${{ inputs.config-file }}"
  abort "action must use manifest-file" unless with["manifest-file"] == "${{ inputs.manifest-file }}"
  abort "standalone release-type bypasses manifest config" if with.key?("release-type")
  puts "PASS Release Please uses generated or custom config with manifest mode"
' .github/workflows/release-please.yml
