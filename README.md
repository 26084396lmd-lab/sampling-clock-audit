# Sampling Clock Audit · 多通道采样时钟质量审计

[License: Apache-2.0](LICENSE)

An offline MoonBit utility for auditing regular sampling grids with deterministic, source-line evidence. It reports exact repeated timestamps, collisions between timestamps in the same slot, out-of-order delivery, excessive grid residual, and compressed missing-slot intervals. No input is changed, reconstructed, or uploaded.

## 状态 / Status

This is a public **pre-registration prototype** prepared with AI coding assistance. It has not been submitted to the MoonBit contest, reviewed by its organizers, or awarded a prize. The commits show the actual publication process, not a fabricated development history. The current local-build module namespace `local-prototype/sampling_clock_audit` is kept deliberately to reproduce the previously tested package; it is not a Mooncakes registry publication or another person's account.

发布于此仓库的代码和全部演示数据均为独立构建的合成材料，无客户日志、私有工程文件或个人信息。参赛者仍需亲自理解技术选择、确认项目方向，遵守真实参与与开源承诺，并根据初审反馈继续实质开发。

## Run / 运行

Install the free [official MoonBit toolchain](https://www.moonbitlang.com/download). The standalone native CLI was tested on Linux x86-64 with MoonBit `0.1.20261218`; Windows native toolchain setup has not been independently verified.

```sh
moon check --target wasm --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon check --target native --deny-warn
moon test --target native --deny-warn
moon run -q --target native cmd/main -- 100 5 examples/synthetic.csv
```

Arguments: expected period in milliseconds, absolute tolerance in milliseconds, and a local CSV path. The input format is `timestamp_ms,channel,value` with exact integer timestamps; this prototype rejects entire files with quoted content or repeated schema headers and reports other malformed rows with physical line numbers. Supply one acquisition per file; unmarked concatenations cannot be detected reliably. Channels are audited independently. Out-of-order but aligned samples can still occupy a slot, and a gap is counted only inside the observed occupied span.

## Verification / 验证

The local candidate was tested from a clean re-extraction: Wasm, JS and native each **14/14 tests**; exact native output against the [expected report](examples/expected.json); an independent [100-case seeded regression oracle](tools/verify_cli.py) and five invalid-input/invocation cases. The additional [CSV boundary verifier](verify_csv_boundaries.py) checks four rejection cases, including multiline quotes and repeated headers, with no partial JSON output. These are local software checks, not contest acceptance.

Review the detailed algorithm, limits, input contract, differentiation and AI assistance disclosure in the [pre-publication engineering design record](README.mbt.md).

## License

Apache-2.0. See [LICENSE](LICENSE).
