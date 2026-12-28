"""CLI boundary regressions; standard library only, synthetic data only.

Usage: python3 verify_csv_boundaries.py --exe path/to/native/executable
"""
import argparse
import subprocess
import tempfile
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--exe", type=Path, required=True)
    exe = parser.parse_args().exe.resolve()
    ambiguous_records = [
        ('timestamp_ms,channel,value\n0,"a,b",1\n20,A,1\n',
         "unsupported quoted CSV at line 2"),
        ('timestamp_ms,channel,value\n0,A,1\n100,A,"note\n200,A,2\nend"\n300,A,3\n',
         "unsupported quoted CSV at line 3"),
        ('timestamp_ms,channel,value\n0,A,1\n100,A,2\n'
         'timestamp_ms,channel,value\n0,A,1\n100,A,2\n',
         "repeated CSV header at line 4"),
        ('timestamp_ms,channel,value\r\n0,A,1\r\n100,A,2\r\n'
         '\ufefftimestamp_ms, channel, value \r\n0,A,1\r\n100,A,2\r\n',
         "repeated CSV header at line 4"),
    ]
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "boundary.csv"
        for text, message in ambiguous_records:
            path.write_text(text, encoding="utf-8")
            result = subprocess.run(
                [str(exe), "100", "5", str(path)],
                capture_output=True, text=True, check=False, timeout=10,
            )
            assert result.returncode == 2 and result.stdout == "", result
            assert message in result.stderr, result.stderr
    print("PASS: 4 CSV boundary rejection cases; no partial JSON reports.")


if __name__ == "__main__":
    main()
