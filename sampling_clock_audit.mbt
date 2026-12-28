// Independent, offline clock-quality kernel. No I/O and no external dependencies.

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct Sample {
  line : Int32
  channel : String
  timestamp_ms : Int64
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct Config {
  period_ms : Int64
  tolerance_ms : Int64
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct Event {
  line : Int32
  channel : String
  kind : String
  timestamp_ms : Int64
  related_line : Int32?
  residual_ms : Int64
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct Gap {
  after_slot : Int64
  before_slot : Int64
  after_line : Int32
  before_line : Int32
  missing_slots : Int64
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct ChannelReport {
  channel : String
  first_observed_ms : Int64
  row_count : Int32
  unique_occupied_slots : Int32
  observed_span_slots : Int64
  missing_slots : Int64
  duplicate_rows : Int32
  out_of_order_rows : Int32
  slot_collision_rows : Int32
  off_grid_rows : Int32
  max_abs_residual_ms : Int64
  gaps : Array[Gap]
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct Report {
  channels : Array[ChannelReport]
  events : Array[Event]
}

///|
priv struct State {
  origin : Int64
  mut high : Int64
  mut high_line : Int32
  timestamps : Map[Int64, Int32]
  slots : Map[Int64, (Int32, Int64)]
  mut row_count : Int32
  mut duplicate_rows : Int32
  mut out_of_order_rows : Int32
  mut slot_collision_rows : Int32
  mut off_grid_rows : Int32
  mut max_abs_residual_ms : Int64
}

///|
fn State::new(row : Sample) -> State {
  {
    origin: row.timestamp_ms,
    high: row.timestamp_ms,
    high_line: row.line,
    timestamps: Map([]),
    slots: Map([]),
    row_count: 0,
    duplicate_rows: 0,
    out_of_order_rows: 0,
    slot_collision_rows: 0,
    off_grid_rows: 0,
    max_abs_residual_ms: 0,
  }
}

///|
fn magnitude(a : Int64) -> Int64 {
  if a < 0 {
    -a
  } else {
    a
  }
}

///|
fn nearest_slot(delta : Int64, period : Int64) -> Int64 {
  let v = magnitude(delta)
  let q = v / period
  let r = v % period
  let rounded = if r * 2 >= period { q + 1 } else { q }
  if delta < 0 {
    -rounded
  } else {
    rounded
  }
}

///|
fn emit(
  events : Array[Event],
  row : Sample,
  kind : String,
  related : Int32?,
  residual : Int64,
) -> Unit {
  events.push({
    line: row.line,
    channel: row.channel,
    kind,
    timestamp_ms: row.timestamp_ms,
    related_line: related,
    residual_ms: residual,
  })
}

///|
fn add_sample(
  state : State,
  row : Sample,
  config : Config,
  events : Array[Event],
) -> Unit {
  state.row_count += 1
  let slot = nearest_slot(row.timestamp_ms - state.origin, config.period_ms)
  let residual = row.timestamp_ms - state.origin - slot * config.period_ms
  let abs_residual = magnitude(residual)
  if row.timestamp_ms < state.high {
    state.out_of_order_rows += 1
    emit(events, row, "out_of_order", Some(state.high_line), residual)
  }
  if row.timestamp_ms > state.high {
    state.high = row.timestamp_ms
    state.high_line = row.line
  }
  if abs_residual > state.max_abs_residual_ms {
    state.max_abs_residual_ms = abs_residual
  }
  match state.timestamps.get(row.timestamp_ms) {
    Some(previous) => {
      state.duplicate_rows += 1
      emit(events, row, "duplicate_timestamp", Some(previous), residual)
    }
    None => {
      state.timestamps.set(row.timestamp_ms, row.line)
      if abs_residual <= config.tolerance_ms {
        match state.slots.get(slot) {
          Some((first_line, _)) => {
            state.slot_collision_rows += 1
            emit(events, row, "slot_collision", Some(first_line), residual)
          }
          None => state.slots.set(slot, (row.line, row.timestamp_ms))
        }
      }
    }
  }
  if abs_residual > config.tolerance_ms {
    state.off_grid_rows += 1
    emit(events, row, "off_grid", None, residual)
  }
}

///|
fn finish_channel(channel : String, state : State) -> ChannelReport {
  let indices = Array::from_iter(state.slots.keys())
  indices.sort()
  let gaps : Array[Gap] = []
  let mut missing = 0L
  let mut span = 0L
  if indices.length() > 0 {
    span = indices[indices.length() - 1] - indices[0] + 1
    for i = 1; i < indices.length(); i = i + 1 {
      let a = indices[i - 1]
      let b = indices[i]
      if b - a > 1 {
        let n = b - a - 1
        missing += n
        match (state.slots.get(a), state.slots.get(b)) {
          (Some((line_a, _)), Some((line_b, _))) =>
            gaps.push({
              after_slot: a,
              before_slot: b,
              after_line: line_a,
              before_line: line_b,
              missing_slots: n,
            })
          _ => abort("internal occupied-slot invariant failed")
        }
      }
    }
  }
  {
    channel,
    first_observed_ms: state.origin,
    row_count: state.row_count,
    unique_occupied_slots: indices.length(),
    observed_span_slots: span,
    missing_slots: missing,
    duplicate_rows: state.duplicate_rows,
    out_of_order_rows: state.out_of_order_rows,
    slot_collision_rows: state.slot_collision_rows,
    off_grid_rows: state.off_grid_rows,
    max_abs_residual_ms: state.max_abs_residual_ms,
    gaps,
  }
}

///|
/// Validate config, and never silently coerce bad timestamps.
/// Anchors each channel to its first observed time (not to another channel).
/// Late but valid grid-aligned rows occupy a slot; duplicate timestamps and
/// collisions never increase occupancy. Reports gaps only between occupied slots.
pub fn audit(rows : Array[Sample], config : Config) -> Result[Report, String] {
  if config.period_ms < 1 ||
    config.period_ms > 1000000000000L ||
    config.tolerance_ms < 0 ||
    config.tolerance_ms >= (config.period_ms + 1) / 2 {
    return Err(
      "period must be 1..1e12 ms; tolerance nonnegative and strictly less than half a period",
    )
  }
  let states : Map[String, State] = Map([])
  let order : Array[String] = []
  let events : Array[Event] = []
  let mut prev_line = 0
  for row in rows {
    if row.channel == "" ||
      row.line <= prev_line ||
      row.timestamp_ms < 0 ||
      row.timestamp_ms > 9000000000000000L {
      return Err(
        "invalid sample: nonempty channel, strictly increasing positive line, timestamp in 0..9e15 ms required",
      )
    }
    prev_line = row.line
    let state = match states.get(row.channel) {
      Some(s) => s
      None => {
        let s = State::new(row)
        states.set(row.channel, s)
        order.push(row.channel)
        s
      }
    }
    add_sample(state, row, config, events)
  }
  let channels : Array[ChannelReport] = []
  for name in order {
    match states.get(name) {
      Some(state) => channels.push(finish_channel(name, state))
      None => abort("internal channel invariant failed")
    }
  }
  Ok({ channels, events, })
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct InputIssue {
  line : Int32
  kind : String
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct ParsedCsv {
  rows : Array[Sample]
  issues : Array[InputIssue]
}

///|
#derive(Eq, Debug, @json.ToJson)
pub(all) struct CsvReport {
  input_issues : Array[InputIssue]
  clock : Report
}

///|
fn integer(text : StringView) -> Int64? {
  try @string.parse_int64(text) catch {
    _ => None
  } noraise {
    v => Some(v)
  }
}

///|
fn finite_value(text : StringView) -> Bool {
  try @string.parse_double(text) catch {
    _ => false
  } noraise {
    v => v.is_finite()
  }
}

///|
/// Narrow documented unquoted CSV dialect: reject unsupported record boundaries.
/// Retain physical source line numbers and do not copy any measurement values to reports.
pub fn parse_csv(text : String) -> Result[ParsedCsv, String] {
  let lines = Array::from_iter(text.split("\n"))
  if lines.length() == 0 {
    return Err("expected header: timestamp_ms,channel,value")
  }
  let header = lines[0].trim().to_owned()
  if header != "timestamp_ms,channel,value" &&
    header != "\u{FEFF}timestamp_ms,channel,value" {
    return Err("expected header: timestamp_ms,channel,value")
  }
  let rows : Array[Sample] = []
  let issues : Array[InputIssue] = []
  for i = 1; i < lines.length(); i = i + 1 {
    let line = i + 1
    let row = lines[i].trim()
    if row == "" {
      if i != lines.length() - 1 {
        issues.push({ line, kind: "blank_line", })
      }
      continue
    }
    if row.to_owned().contains("\"") {
      // A quoted field may span multiple physical lines. Reject the file so
      // a line within that field can never be mistaken for a real sample.
      return Err("unsupported quoted CSV at line \{line}; use unquoted CSV")
    }
    let cells = Array::from_iter(row.split(","))
    if cells.length() != 3 {
      issues.push({ line, kind: "wrong_column_count", })
      continue
    }
    let timestamp = cells[0].trim()
    let channel = cells[1].trim().to_owned()
    if (timestamp == "timestamp_ms" || timestamp == "\u{FEFF}timestamp_ms") &&
      channel == "channel" &&
      cells[2].trim() == "value" {
      // A second header could mark a different acquisition. No frame splitter
      // or frame identifier is defined by this prototype.
      return Err("repeated CSV header at line \{line}; audit separate files")
    }
    match integer(timestamp) {
      Some(t) => {
        if t < 0 || t > 9000000000000000L || channel == "" {
          issues.push({ line, kind: "timestamp_or_channel_out_of_range", })
          continue
        }
        rows.push(Sample::{ line, channel, timestamp_ms: t, })
        if !finite_value(cells[2].trim()) {
          issues.push({ line, kind: "non_finite_measurement", })
        }
      }
      None => issues.push({ line, kind: "invalid_integer_timestamp", })
    }
  }
  Ok({ rows, issues, })
}

///|
pub fn audit_csv(text : String, config : Config) -> Result[CsvReport, String] {
  match parse_csv(text) {
    Err(e) => Err(e)
    Ok(parsed) =>
      match audit(parsed.rows, config) {
        Err(e) => Err(e)
        Ok(clock) => Ok({ input_issues: parsed.issues, clock, })
      }
  }
}

///|
pub fn CsvReport::json(report : CsvReport) -> String {
  @json.to_json(report).stringify(indent=2)
}
