"""Independent CLI regression oracle, standard-library-only; no private data."""
import argparse
import csv
import json
import random
import subprocess
import tempfile
from pathlib import Path

def run(exe, period, tolerance, source):
    return subprocess.run([str(exe), str(period), str(tolerance), str(source)],
                          capture_output=True, check=False, text=True, timeout=10)

def oracle(rows, period, tolerance):
    by_channel = {}
    for line, (t, label, _) in enumerate(rows, 2):
        by_channel.setdefault(label, []).append((line, t))
    results = []
    for label, r in by_channel.items():
        origin = r[0][1]
        high = origin
        seen = {}
        occupied = {}
        out_of_order = dup = collisions = off = max_residual = 0
        # Independent bounded search across all plausible grid positions.
        # Inputs use a deliberately small time interval, unlike production.
        for line, timestamp in r:
            if timestamp < high:
                out_of_order += 1
            high = max(high, timestamp)
            d = timestamp - origin
            nearest = min(range(-200, 201), key=lambda s: (abs(d - s * period), -abs(s)))
            residual = abs(d - nearest * period)
            max_residual = max(max_residual, residual)
            off += residual > tolerance
            if timestamp in seen:
                dup += 1
                continue
            seen[timestamp] = line
            if residual <= tolerance:
                if nearest in occupied:
                    collisions += 1
                else:
                    occupied[nearest] = line
        slots = sorted(occupied)
        missing = []
        for a, b in zip(slots, slots[1:]):
            if b - a > 1:
                missing.append(dict(after_slot=str(a), before_slot=str(b),
                                    after_line=occupied[a], before_line=occupied[b],
                                    missing_slots=str(b - a - 1)))
        span = slots[-1] - slots[0] + 1
        results.append(dict(
            channel=label, first_observed_ms=str(origin), row_count=len(r),
            unique_occupied_slots=len(slots), observed_span_slots=str(span),
            missing_slots=str(span - len(slots)), duplicate_rows=dup,
            out_of_order_rows=out_of_order, slot_collision_rows=collisions,
            off_grid_rows=off, max_abs_residual_ms=str(max_residual), gaps=missing))
    return results

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--exe", type=Path, required=True)
    args = parser.parse_args()
    exe = args.exe.resolve()
    source = Path(__file__).resolve().parent.parent / "examples" / "synthetic.csv"
    expected = json.loads(source.with_name("expected.json").read_text())
    result = run(exe, 100, 5, source)
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout) == expected
    again = run(exe, 100, 5, source)
    assert again.stdout == result.stdout
    assert subprocess.run([str(exe)], capture_output=True).returncode == 2
    assert run(exe, 0, 5, source).returncode == 2
    assert run(exe, 100, 50, source).returncode == 2

    rng = random.Random(20261228)
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "random.csv"
        assert run(exe, 100, 5, path).returncode == 2
        path.write_text("wrong,header\n")
        assert run(exe, 100, 5, path).returncode == 2
        for i in range(100):
            period = rng.randrange(25, 101)
            tolerance = rng.randrange(0, (period + 1) // 2)
            channels = ["sim_A", "sim_B", "sim_C"]
            rows = [(rng.randrange(0, 3500), rng.choice(channels), rng.randrange(-10, 11))
                    for _ in range(rng.randrange(0, 65))]
            if rows and i % 2 == 0:
                rows.insert(rng.randrange(len(rows) + 1), rng.choice(rows))
            with path.open("w", newline="", encoding="utf-8") as f:
                writer = csv.writer(f)
                writer.writerow(["timestamp_ms", "channel", "value"])
                writer.writerows(rows)
            result = run(exe, period, tolerance, path)
            assert result.returncode == 0, (i, result.stderr)
            actual = json.loads(result.stdout)
            assert actual["input_issues"] == [], (i, actual["input_issues"])
            assert actual["clock"]["channels"] == oracle(rows, period, tolerance), i
    print("PASS: exact fixture, deterministic stdout, 5 invalid invocation/input paths, 100 seeded independent CLI oracle cases.")

if __name__ == "__main__":
    main()

