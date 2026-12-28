///|
fn config() -> Config {
  { period_ms: 100, tolerance_ms: 5, }
}

///|
fn unwrap(rows : Array[Sample], cfg : Config) -> Report raise {
  match audit(rows, cfg) {
    Ok(r) => r
    Err(e) => fail(e)
  }
}

///|
test "unaligned and reordered records, collision, exact duplicate, internal missing slot" {
  let rows : Array[Sample] = [
    { line: 2, channel: "A", timestamp_ms: 0, },
    { line: 3, channel: "A", timestamp_ms: 100, },
    { line: 4, channel: "B", timestamp_ms: 700, },
    { line: 5, channel: "A", timestamp_ms: 102, },
    { line: 6, channel: "A", timestamp_ms: 400, },
    { line: 7, channel: "A", timestamp_ms: 300, },
    { line: 8, channel: "A", timestamp_ms: 401, },
    { line: 9, channel: "A", timestamp_ms: 123, },
    { line: 10, channel: "A", timestamp_ms: 100, },
    { line: 11, channel: "B", timestamp_ms: 800, },
    { line: 12, channel: "B", timestamp_ms: 800, },
    { line: 13, channel: "B", timestamp_ms: 900, },
    { line: 16, channel: "A", timestamp_ms: 500, },
  ]
  let report = unwrap(rows, config())
  let a = report.channels[0]
  assert_eq(a.row_count, 9)
  assert_eq(a.unique_occupied_slots, 5)
  assert_eq(a.observed_span_slots, 6L)
  assert_eq(a.missing_slots, 1L)
  assert_eq(a.out_of_order_rows, 3)
  assert_eq(a.duplicate_rows, 1)
  assert_eq(a.slot_collision_rows, 2)
  assert_eq(a.off_grid_rows, 1)
  assert_eq(a.max_abs_residual_ms, 23L)
  assert_eq(a.gaps, [
    {
      after_slot: 1L,
      before_slot: 3L,
      after_line: 3,
      before_line: 7,
      missing_slots: 1L,
    },
  ])
  let b = report.channels[1]
  assert_eq(b.unique_occupied_slots, 3)
  assert_eq(b.observed_span_slots, 3L)
  assert_eq(b.duplicate_rows, 1)
  assert_eq(b.missing_slots, 0L)
  assert_eq(report.events.length(), 8)
}

///|
test "empty dataset is valid and no span inferred" {
  assert_eq(unwrap([], config()).channels.length(), 0)
}

///|
test "single observation does not imply a gap before or after it" {
  let r = unwrap([{ line: 2, channel: "A", timestamp_ms: 1000, }], config())
  assert_eq(r.channels[0].missing_slots, 0L)
  assert_eq(r.channels[0].observed_span_slots, 1L)
}

///|
test "late arrival before first observed timestamp fills negative grid slots" {
  let r = unwrap(
      [
        { line: 2, channel: "A", timestamp_ms: 200, },
        { line: 3, channel: "A", timestamp_ms: 0, },
        { line: 4, channel: "A", timestamp_ms: 100, },
      ],
      config(),
    ).channels[0]
  assert_eq(r.missing_slots, 0L)
  assert_eq(r.observed_span_slots, 3L)
  assert_eq(r.out_of_order_rows, 2)
}

///|
test "first candidate exactly at tolerance is accepted, next off-grid is rejected" {
  let r = unwrap(
      [
        { line: 2, channel: "A", timestamp_ms: 100, },
        { line: 3, channel: "A", timestamp_ms: 195, },
        { line: 4, channel: "A", timestamp_ms: 306, },
        { line: 5, channel: "A", timestamp_ms: 400, },
      ],
      config(),
    ).channels[0]
  assert_eq(r.unique_occupied_slots, 3)
  assert_eq(r.missing_slots, 1L)
  assert_eq(r.off_grid_rows, 1)
}

///|
test "gigantic empty span is compressed into a single gap" {
  let r = unwrap(
      [
        { line: 1, channel: "A", timestamp_ms: 0, },
        { line: 2, channel: "A", timestamp_ms: 9000000000000000L, },
      ],
      { period_ms: 1, tolerance_ms: 0, },
    ).channels[0]
  assert_eq(r.gaps.length(), 1)
  assert_eq(r.missing_slots, 8999999999999999L)
}

///|
test "invalid config and invalid rows return errors, including large tolerance" {
  assert_true(audit([], { period_ms: 0, tolerance_ms: 0, }) is Err(_))
  assert_true(audit([], { period_ms: 100, tolerance_ms: 50, }) is Err(_))
  assert_true(
    audit([], { period_ms: 100, tolerance_ms: 9223372036854775807L, }) is Err(_),
  )
  assert_true(
    audit([{ line: 1, channel: "", timestamp_ms: 0, }], config()) is Err(_),
  )
  assert_true(
    audit([{ line: 1, channel: "A", timestamp_ms: -1, }], config()) is Err(_),
  )
  assert_true(
    audit(
      [
        { line: 1, channel: "A", timestamp_ms: 1, },
        { line: 1, channel: "A", timestamp_ms: 2, },
      ],
      config(),
    )
    is Err(_),
  )
  assert_true(audit([], { period_ms: 5, tolerance_ms: 2, }) is Ok(_))
}

///|
test "odd period rounding is unambiguous" {
  let r = unwrap(
      [
        { line: 1, channel: "A", timestamp_ms: 0, },
        { line: 2, channel: "A", timestamp_ms: 3, },
        { line: 3, channel: "A", timestamp_ms: 7, },
      ],
      { period_ms: 5, tolerance_ms: 2, },
    ).channels[0]
  assert_eq(r.slot_collision_rows, 1)
  assert_eq(r.unique_occupied_slots, 2)
}

///|
test "malformed input and invalid measurement differ from a missing timestamp" {
  let src = "timestamp_ms,channel,value\r\n0,A,0\r\n100,A,NaN\r\nbad,A,2\r\n\r\n300,A,4\r\n"
  match audit_csv(src, config()) {
    Ok(r) => {
      assert_eq(r.input_issues, [
        { line: 3, kind: "non_finite_measurement", },
        { line: 4, kind: "invalid_integer_timestamp", },
        { line: 5, kind: "blank_line", },
      ])
      assert_eq(r.clock.channels[0].missing_slots, 1L)
      assert_eq(r.clock.channels[0].unique_occupied_slots, 3)
    }
    Err(e) => fail(e)
  }
}

///|
test "narrow CSV dialect flags wrong columns and missing channel explicitly" {
  match parse_csv("timestamp_ms,channel,value\n0,only\n0,,9\n20,A,1\n") {
    Ok(p) => {
      assert_eq(p.rows.length(), 1)
      assert_eq(p.rows[0].line, 4)
      assert_eq(p.issues, [
        { line: 2, kind: "wrong_column_count", },
        { line: 3, kind: "timestamp_or_channel_out_of_range", },
      ])
    }
    Err(e) => fail(e)
  }
  assert_true(parse_csv("wrong,header\n1,A,2\n") is Err(_))
}

///|
test "quotes cannot turn a multiline field into apparent sample rows" {
  let simple = "timestamp_ms,channel,value\n0,\"a,b\",1\n20,A,1\n"
  let multiline = "timestamp_ms,channel,value\n0,A,1\n100,A,\"note\n200,A,2\nend\"\n300,A,3\n"
  assert_eq(
    parse_csv(simple),
    Err("unsupported quoted CSV at line 2; use unquoted CSV"),
  )
  assert_eq(
    audit_csv(multiline, config()),
    Err("unsupported quoted CSV at line 3; use unquoted CSV"),
  )
}

///|
test "repeated header cannot merge independent acquisitions" {
  let first = "timestamp_ms,channel,value\r\n0,A,1\r\n100,A,2\r\n"
  let second = "0,A,1\r\n100,A,2\r\n"
  let expected = Err("repeated CSV header at line 4; audit separate files")
  assert_eq(
    audit_csv(first + "timestamp_ms,channel,value\r\n" + second, config()),
    expected,
  )
  assert_eq(
    audit_csv(
      first + "\u{FEFF}timestamp_ms, channel, value \r\n" + second,
      config(),
    ),
    expected,
  )
}

///|
test "deterministic JSON and invariant across all subsets of five slots" {
  for mask = 1; mask < 32; mask = mask + 1 {
    let rows : Array[Sample] = []
    let mut count = 0
    let mut lo = 5
    let mut hi = 0
    for i = 0; i < 5; i = i + 1 {
      if (mask & (1 << i)) != 0 {
        count += 1
        if i < lo {
          lo = i
        }
        if i > hi {
          hi = i
        }
        rows.push({
          line: i + 1,
          channel: "A",
          timestamp_ms: i.to_int64() * 100,
        })
      }
    }
    let r = unwrap(rows, config()).channels[0]
    assert_eq(r.unique_occupied_slots, count)
    assert_eq(r.observed_span_slots, (hi - lo + 1).to_int64())
    assert_eq(r.missing_slots, (hi - lo + 1 - count).to_int64())
  }
  let txt = "timestamp_ms,channel,value\n0,A,0\n300,A,1\n"
  match (audit_csv(txt, config()), audit_csv(txt, config())) {
    (Ok(a), Ok(b)) => assert_eq(a.json(), b.json())
    _ => fail("unexpected failure")
  }
}

///|
test "UTF-8 BOM header is accepted" {
  assert_true(
    parse_csv("\u{FEFF}timestamp_ms,channel,value\n100,labA,0.0\n") is Ok(_),
  )
}
