#!/usr/bin/env python3
import subprocess
import sys
from pathlib import Path

# Run the unit tests from the repository root.
result = subprocess.run(
    [sys.executable, '-m', 'unittest', 'discover', '-v'],
    cwd=str(Path(__file__).resolve().parent),
    capture_output=True,
    text=True
)
print(result.stdout)
if result.stderr:
    print("STDERR:", result.stderr, file=sys.stderr)
sys.exit(result.returncode)