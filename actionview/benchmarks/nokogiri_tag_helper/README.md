# Nokogiri-backed tag helpers: benchmarks

Exploratory. Not meant to be merged; drop this directory before opening a PR.

`bench.rb` loads Action View from a given Rails checkout (everything else from
the current bundle) and measures seven scenarios. Each scenario uses a fresh
view context per ERB render, or every 200 elements, to model one request. The
scenarios:

| name           | call                                                                     |
|----------------|--------------------------------------------------------------------------|
| void           | `tag.input(type: "text", name: "q", value: "foo")`                       |
| text           | `tag.p("Hello & <world>", class: "lead")`                                |
| attributes     | `tag.div(class: [...], data: {...}, aria: {...})`                        |
| tag.attributes | `tag.attributes(type: :text, aria: { label: "Search" }, disabled: true)` |
| legacy tag()   | `tag("br", class: "clear")`                                              |
| nested x10     | ten `tag.div`s, each passed the next as its content                      |
| erb table x25  | an ERB partial: `tag.table` > 25 × `tag.tr do` > 3 × `tag.td`            |

Columns: iterations/s, Ruby objects allocated per call, bytes malloc'ed per call
with GC disabled, and memory_profiler bytes per call. libxml2 allocates through
`ruby_xmalloc`, so the malloc column includes Nokogiri's C memory.

```sh
# benchmark-ips and memory_profiler aren't in the Rails bundle:
gem install --install-dir /tmp/bench-gems benchmark-ips memory_profiler
BENCH_GEMS=/tmp/bench-gems bundle exec ruby actionview/benchmarks/nokogiri_tag_helper/bench.rb LABEL PATH/TO/RAILS
bundle exec ruby actionview/benchmarks/nokogiri_tag_helper/profile.rb PATH/TO/RAILS "erb table x25" 1500
```

## Results

Ruby 3.3.8 (aarch64-linux), Nokogiri 1.19.6 (libxml2 2.13.9). Each stage is
one commit on this branch. The numbers are iterations per second, with the
fraction of main's rate in parentheses.

| scenario       | main    | rebased       | +shared doc   | +direct serialize | +attribute text | +splice markup |
|----------------|--------:|--------------:|--------------:|------------------:|----------------:|---------------:|
| void           | 392,829 | 107,222 (.27) | 132,878 (.34) |     182,001 (.46) |   215,207 (.55) |  217,819 (.55) |
| text           | 592,601 | 133,228 (.22) | 168,238 (.28) |     261,725 (.44) |   287,556 (.49) |  295,454 (.50) |
| attributes     | 156,364 |  67,275 (.43) |  81,346 (.52) |      98,388 (.63) |   120,025 (.77) |  121,141 (.77) |
| tag.attributes | 342,498 |  83,454 (.24) | 109,300 (.32) |     141,042 (.41) |   159,637 (.47) |  161,155 (.47) |
| legacy tag()   | 809,822 | 146,130 (.18) | 200,764 (.25) |     337,097 (.42) |   377,335 (.47) |  383,791 (.47) |
| nested x10     |  56,673 |   5,288 (.09) |   5,476 (.10) |       6,368 (.11) |     6,542 (.12) |   30,421 (.54) |
| erb table x25  |   2,414 |     373 (.15) |     400 (.17) |         476 (.20) |       501 (.21) |    1,469 (.61) |

Bytes malloc'ed per call:

| scenario      |   main |   rebased | +shared doc | +direct serialize | +attribute text | +splice markup |
|---------------|-------:|----------:|------------:|------------------:|----------------:|---------------:|
| void          |     72 |    13,039 |       5,376 |             1,078 |           1,078 |          1,078 |
| text          |      0 |    12,716 |       5,024 |               721 |             723 |            722 |
| nested x10    |    404 |   154,902 |      75,118 |            31,385 |          31,384 |          6,588 |
| erb table x25 | 34,294 | 2,276,890 |   1,094,882 |           435,612 |         435,640 |        148,562 |

The raw numbers for every stage are in `results/`.
