#!/usr/bin/env python3
"""Export a MIT-BIH record to plain integer samples for the Verilator testbench.

Writes one int16 per line. The RTL expects integer samples; we scale the float
signal to the int16 range the same way the golden model does after normalisation.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

DATA_ROOT = Path("/tmp/mitdb/mit-bih-arrhythmia-database-1.0.0")


def export(record: str, out_path: Path, n: int | None = None) -> None:
    import wfdb

    r = wfdb.rdrecord(str(DATA_ROOT / record), channels=[0])
    sig = r.p_signal[:, 0].astype(np.float64)
    if n:
        sig = sig[:n]
    # Scale to int16, preserving relative amplitude.
    peak = np.max(np.abs(sig)) or 1.0
    scaled = np.clip(sig / peak * 30000.0, -32768, 32767).astype(np.int16)
    out_path.write_text("\n".join(str(int(v)) for v in scaled) + "\n")
    print(f"{record}: {len(scaled)} samples -> {out_path}")


if __name__ == "__main__":
    rec = sys.argv[1] if len(sys.argv) > 1 else "100"
    n = int(sys.argv[2]) if len(sys.argv) > 2 else None
    out = Path(sys.argv[3]) if len(sys.argv) > 3 else Path(f"/tmp/{rec}_samples.txt")
    export(rec, out, n)
