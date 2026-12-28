# Sampling Clock Audit / 多通道采样时钟质量审计

**Status:** local competition candidate, not submitted, not published. The MoonBit namespace `local-prototype/sampling_clock_audit` is a placeholder, not an existing GitHub organization. The accompanying Apache-2.0 license is proposed; the participant should confirm rights and the intended license before the first public push. All examples and tests use invented data.

## Why this exists / 为什么需要

Regularly sampled streams can contain duplicates, jitter, missing slots, and events delivered out of order. Merely counting log lines or checking whether a CSV column is numeric cannot explain these clock anomalies. This is a focused, deterministic, offline auditor for independently sampled channels. It diagnoses acquisition or export quality without changing the data.

Examples: (1) inspect synthetic environmental telemetry before dashboard analysis, (2) check timestamps of simulated sensor streams before time-series aggregation, (3) validate an exported measurement CSV from a generic experiment before plotting. No special instrument, cloud account, paid API or user project's data is needed to run the example. Actual production measurement validity is outside this tool's scope.

## Run from the project root

Free MoonBit toolchain: https://www.moonbitlang.com/download .
Verified on Linux x86-64 with `moon 0.1.20261218 (6ec65ea 2026-12-18)`. All analysis logic is MoonBit using its core libraries. Native CLI requires supported native toolchain (for Windows, see MoonBit's official MSVC toolchain guidance). JavaScript and Wasm test the pure library; native CLI was tested on Linux, not directly tested on Windows.

```sh
moon version
moon check --target wasm --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon check --target native --deny-warn
moon test --target native --deny-warn
moon run -q --target native cmd/main -- 100 5 examples/synthetic.csv
```

The arguments are **period in integer milliseconds**, **permitted absolute grid residual in milliseconds**, and **path to a local CSV**. The native CLI reads the file without editing or uploading it. Success prints JSON to stdout; invalid arguments, missing file, wrong header, unsupported quoting, a repeated header or invalid configuration produce exit code 2 with a diagnostic on stderr and no report. Other row-level anomalies are data results, not process errors. Successful parsing is not a guarantee of valid acquisition; review input issues and coverage, including empty reports. A result is only as useful as the supplied reference period.

Use `examples/expected.json` to reproduce the demonstrator. On Linux, optionally run an independent Python-standard-library test oracle (the auditor itself never needs Python):

```sh
moon run -q --target native cmd/main -- 100 5 examples/synthetic.csv > /tmp/sampling-report.json
python3 tools/verify_cli.py --exe _build/native/debug/build/cmd/main/main.exe
python3 verify_csv_boundaries.py --exe _build/native/debug/build/cmd/main/main.exe
```

The actual executable location depends on the toolchain/build target. Supply the built native executable path to the verifier. The checked fixture is included in the repo.

## Input contract

UTF-8 text, optionally UTF-8 BOM; LF or CRLF. A mandatory header:

```csv
timestamp_ms,channel,value
0,sim_A,0
100,sim_A,1.25
300,sim_A,1.4
```

- This initial version deliberately supports simple **unquoted** 3-column CSV. A quote anywhere in a data line rejects the entire file because quoted fields can span physical lines. A repeated schema header also rejects the file because it may mark another acquisition. Supply a separately exported file for each acquisition; unmarked concatenations cannot be detected reliably. Extra columns, blank interior lines and other bad records are flagged with physical line numbers.
- Timestamps: integer milliseconds, 0–9,000,000,000,000,000 inclusive; channel label nonempty; measurement parsed as finite double. A non-finite measurement is flagged separately but the timestamp still establishes that a sample was recorded. No measurement values appear in the report.
- Each channel has its own independently inferred phase, first valid observed timestamp. Same period and tolerance for every channel in this version. Period 1–1e12 ms; tolerance nonnegative and strictly below half a period.
- Off-grid timestamps and duplicates do not silently acquire slots. Out-of-order but in-grid rows can fill a slot. Multiple event labels may apply to one row.

## How the audit works (可解释的技术路径)

1. Keep original input order and physical line number. For each channel, maintain a timestamp-to-first-row index, a slot-to-first-row index, and the greatest timestamp observed so far.
2. Given first observed timestamp T0, period P, timestamp t, compute nearest integer slot k to (t-T0)/P with exact integer arithmetic and ties rounded away from zero. The residual is t - (T0 + k*P); only abs(residual) <= tolerance may occupy a slot. Tolerance < P/2 prevents two acceptable neighboring slots. Negative k supports late arrival of a timestamp before the first observation.
3. Flag exact duplicate timestamps, different timestamps competing for one accepted slot, out-of-order arrivals relative to the high water mark, and excessive residual. These indicators can overlap; they are not counts of mutually exclusive rows. A duplicate cannot increase occupancy.
4. Sort **only** occupied grid indices, preserving each first source row. For neighboring indices a,b with b>a+1, report a compressed gap of b-a-1 missing slots. The inferred interval is strictly from the first to last occupied grid slot; the program makes no assertion about unobserved time before/after that range.
5. Report observed span slots, unique occupied slots and missing slots with invariant occupied + missing = span. Coverage fraction is occupied/span (undefined for empty span); it can be derived exactly from the output, rather than using an opaque health score. JSON encodes Int64 as decimal strings to preserve precision; row counts are integers. Omitted `related_line` means not applicable.

Input text is currently read in memory and maps retain distinct timestamps and slots. Runtime O(n + sum(k_c log k_c)), linear memory in input and represented events. Long missing intervals are compressed, not enumerated. The tool **does not** interpolate, impute, calibrate a device, infer the physical sample rate, or certify any acquisition hardware. It is a software audit utility, not a measurement safety or diagnosis system.

## Validation

- 14/14 tests on linear Wasm; 14/14 on JavaScript; 14/14 native.
- The fixture contains two interleaved channels; A expected 5 occupied of 6 slots (1 gap), 2 slot collisions, 1 exact duplicate, 3 out-of-order rows, 1 excessive residual. B is independent with 3/3 occupied and one exact duplicate. Reports invalid timestamp, interior blank line and non-finite measurement explicitly.
- Includes exhaustive 31 nonempty five-slot occupancy subsets, empty/single input, timestamps arriving before anchor, tolerance boundary, huge gap compression, malformed CSV and BOM, and rejected invalid inputs including integer overflow edge.
- Independent CLI oracle executes 100 seeded synthetic datasets, checks every per-channel aggregate and gap, exact fixture output, byte-for-byte determinism, and five invalid invocations/input paths; the separate CSV boundary verifier checks four additional failure paths with no partial JSON, including multiline quoted content and repeated headers.

## What would distinguish this package

Related public MoonBit packages inspected in scoped research include [loglens](https://mooncakes.io/docs/Nazmi25689/loglens%400.3.0), [moon-loglens](https://mooncakes.io/docs/sundaysebasidian-byte/moon-loglens), [wayfarer](https://mooncakes.io/docs/2515050242/wayfarer%400.1.0), [frictionless](https://mooncakes.io/docs/Kleinrat/frictionless%400.44.0), and [moonmcap](https://mooncakes.io/docs/DWS-ai-nb/moonmcap%400.18.1). This implementation is purpose-built for per-channel integer sample grids in simple CSV, explicit accepted-slot occupancy, compressed hole spans and traceable row evidence. These are differentiation hypotheses, not a guarantee no competing library exists. Reassess the ecosystem and scope with the organizer before public submission. No code was copied from the related packages.

## Honest participation / AI assistance

This local pre-research, implementation, fixtures, documentation and automated test work was prepared with AI coding assistance (Dot and a cooperating AI researcher). It has not been submitted to MoonBit or published. The participant must review the project choice, be able to explain its use cases and algorithm, make and record genuine contributions or decisions, confirm the proposed license, and follow the organizer's integrity declaration. Do not describe AI-generated work as written entirely by hand or manufacture a development timeline. Prospective new work and improvements should be committed at the actual times they occur.

