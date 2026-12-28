///|
async fn main {
  let args = @env.args()
  if args.length() != 4 {
    @stdio.stderr.text.write(
      "usage: sampling-clock-audit PERIOD_MS TOLERANCE_MS INPUT.csv\n",
    )
    @env.exit(2)
  }
  try {
    let period = @string.parse_int64(args[1])
    let tolerance = @string.parse_int64(args[2])
    let data = @fs.read_text(args[3])
    match
      @audit.audit_csv(data, { period_ms: period, tolerance_ms: tolerance, }) {
      Ok(report) => println(report.json())
      Err(e) => {
        @stdio.stderr.text.write(e + "\n")
        @env.exit(2)
      }
    }
  } catch {
    _ => {
      @stdio.stderr.text.write(
        "Could not read input or parse command-line numbers.\n",
      )
      @env.exit(2)
    }
  }
}
