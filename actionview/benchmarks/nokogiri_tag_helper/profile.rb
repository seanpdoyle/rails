# frozen_string_literal: true

# Usage: ruby profile.rb RAILS_ROOT SCENARIO [ITERATIONS]
# Prints a StackProf (cpu, wall-free) summary for one bench.rb scenario.
root, scenario, iterations = ARGV
ARGV.replace(["profile", root, scenario])

require "stackprof"
# Load bench.rb's setup without running its benchmarks.
src = File.read(File.expand_path("bench.rb", __dir__), encoding: "UTF-8")
setup = src[/\A.*?^SCENARIOS\.select!.*?\n/m]
eval(setup, TOPLEVEL_BINDING, File.expand_path("bench.rb", __dir__))

block = SCENARIOS.fetch(scenario)
100.times(&block)
profile = StackProf.run(mode: :wall, interval: 20, raw: false) do
  (iterations || 20_000).to_i.times(&block)
end
StackProf::Report.new(profile).print_text(false, 25)
