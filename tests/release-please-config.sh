#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ruby -ryaml -e '
  workflow = YAML.load_file(ARGV[0])
  workflow_call = workflow.fetch(true).fetch("workflow_call")
  inputs = workflow_call.fetch("inputs")
  abort "release type should remain a wrapper input" unless inputs.key?("release-type")
  abort "manifest config must be opt-in" unless inputs.dig("config-file", "default") == ""
  tag_output = workflow_call.dig("outputs", "released-tag", "value")
  quote = 39.chr
  expected_tag_output = "${{ jobs.release.outputs.release_created == #{quote}true#{quote} && jobs.release.outputs.tag_name || #{quote}#{quote} }}"
  abort "released-tag must be empty unless Release Please created a release" unless tag_output == expected_tag_output
  steps = workflow.fetch("jobs").fetch("release").fetch("steps")
  abort "workflow must not generate an ephemeral manifest config" if steps.any? { |step| step["name"] == "Create shared Release Please configuration" }

  action = steps.find { |step| step["uses"]&.start_with?("googleapis/release-please-action@") }
  with = action.fetch("with")
  abort "default mode must select standalone release-type" unless with["release-type"].include?("inputs.release-type")
  abort "custom config mode must suppress standalone release-type" unless with["release-type"].include?("inputs.config-file == ")
  abort "config-file must only be passed in manifest mode" unless with["config-file"].include?("inputs.config-file != ")
  abort "manifest-file must only be passed in manifest mode" unless with["manifest-file"].include?("inputs.config-file != ")
  puts "PASS Release Please selects standalone or committed manifest config mode"
' .github/workflows/release-please.yml
