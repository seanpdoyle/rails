# frozen_string_literal: true

# Usage: ruby bench.rb LABEL PATH/TO/RAILS/CHECKOUT [scenario,...]
#
# Loads Action View from the given checkout (everything else from the
# current bundle) and reports, per scenario:
#   ips         iterations per second (benchmark-ips)
#   objs/call   Ruby objects allocated per call
#   malloc/call bytes malloc'ed per call with GC disabled (libxml2 allocates
#               through ruby_xmalloc, so this includes Nokogiri's C memory)
#   mp_bytes    bytes allocated per call as reported by memory_profiler

label, root, only = ARGV
abort "usage: bench.rb LABEL RAILS_ROOT [scenarios]" unless label && root

require "bundler/setup"
gems = ENV.fetch("BENCH_GEMS", File.expand_path("../gems", __dir__)) # dir holding benchmark-ips + memory_profiler
Dir["#{gems}/gems/*/lib"].each { |dir| $LOAD_PATH.unshift(dir) }
$LOAD_PATH.unshift File.join(root, "actionview/lib")

require "bigdecimal"
require "action_view"
require "action_view/testing/resolvers"
require "benchmark/ips"
require "memory_profiler"
require "json"


PARTIAL = <<~ERB
  <%= tag.table class: "table" do %>
    <% rows.each do |row| %>
      <%= tag.tr id: "row_\#{row[:id]}", class: ["row", { active: row[:active] }] do %>
        <%= tag.td row[:name] %>
        <%= tag.td tag.a(row[:email], href: "mailto:\#{row[:email]}", data: { turbo: false }) %>
        <%= tag.td tag.input(type: "checkbox", name: "active[]", value: row[:id], checked: row[:active]) %>
      <% end %>
    <% end %>
  <% end %>
ERB

resolver = ActionView::FixtureResolver.new("bench/_table.html.erb" => PARTIAL)
VIEW_CLASS = ActionView::Base.with_empty_template_cache
# Model a request: a view context (and so its TagBuilder) renders a page's
# worth of elements, then is thrown away.
ELEMENTS_PER_VIEW = 200
$calls = 0
def view
  $calls += 1
  $view = nil if $calls % ELEMENTS_PER_VIEW == 0
  $view ||= VIEW_CLASS.with_view_paths([RESOLVER])
end
RESOLVER = resolver
VIEW = view
ROWS = Array.new(25) { |i| { id: i, name: "Person <#{i}> & Co", email: "person#{i}@example.com", active: i.even? } }
TAG = VIEW.tag
def tag = view.tag

loaded = $LOADED_FEATURES.grep(%r{action_view/helpers/tag_helper\.rb}).first.to_s
abort "loaded wrong Action View: #{loaded}" unless loaded.start_with?(File.realpath(root)) || loaded.start_with?(root)

def nested(depth)
  depth.zero? ? "leaf & text" : tag.div(nested(depth - 1), class: "level-#{depth}")
end

SCENARIOS = {
  "void" => proc { tag.input(type: "text", name: "q", value: "foo") },
  "text" => proc { tag.p("Hello & <world>", class: "lead") },
  "attributes" => proc { tag.div(class: ["a", { b: true, c: false }], data: { controller: "x", action: "click->x#y" }, aria: { label: "Label" }) },
  "tag.attributes" => proc { tag.attributes(type: :text, aria: { label: "Search" }, disabled: true) },
  "legacy tag()" => proc { view.tag("br", class: "clear") },
  "nested x10" => proc { nested(10) },
  "erb table x25" => proc { VIEW_CLASS.with_view_paths([RESOLVER]).render(partial: "bench/table", locals: { rows: ROWS }) },
}
SCENARIOS.select! { |name, _| only.split(",").include?(name) } if only

def per_call_allocations(n)
  GC.start
  before = GC.stat(:total_allocated_objects)
  n.times { yield }
  (GC.stat(:total_allocated_objects) - before) / n.to_f
end

def per_call_malloc(n)
  GC.start
  GC.disable
  before = GC.stat(:malloc_increase_bytes)
  n.times { yield }
  (GC.stat(:malloc_increase_bytes) - before) / n.to_f
ensure
  GC.enable
end

results = {}
SCENARIOS.each do |name, block|
  10.times(&block) # warm caches (compiled template, method definitions)
  n = name.start_with?("erb") ? 50 : 1000
  report = MemoryProfiler.report { n.times(&block) }
  ips = Benchmark.ips(quiet: true) do |x|
    x.config(warmup: 1, time: 3)
    x.report(name, &block)
  end.entries.first
  results[name] = {
    ips: ips.ips.round(1),
    ips_error: ips.error_percentage.round(1),
    objs_per_call: per_call_allocations(n, &block).round(1),
    malloc_per_call: per_call_malloc(n, &block).round(0),
    mp_bytes_per_call: (report.total_allocated_memsize / n.to_f).round(0),
  }
  warn format("%-14s %-16s %12.1f i/s (±%4.1f%%) %9.1f objs %10d malloc B %9d mp B",
    label, name, *results[name].values_at(:ips, :ips_error, :objs_per_call, :malloc_per_call, :mp_bytes_per_call))
end

sample = SCENARIOS.transform_values { |b| b.call.to_s[0, 300] }
out = File.expand_path("results/#{label}.json", __dir__)
Dir.mkdir(File.dirname(out)) unless Dir.exist?(File.dirname(out))
File.write(out, JSON.pretty_generate(label: label, ruby: RUBY_DESCRIPTION, nokogiri: (defined?(Nokogiri) ? Nokogiri::VERSION : nil), results: results, sample: sample))
