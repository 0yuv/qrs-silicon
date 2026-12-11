#!/usr/bin/env python3
"""Compare RTL detections against the golden model.

Matching tolerance is one third of a cardiac cycle, not a fixed number of
samples: integer fixed-point drift in the RTL shifts peak positions relative to
the float golden model, but both must agree on *which beats* were detected. A
tolerance wider than a beat would let one detection match the wrong beat, so the
window is capped at one beat period.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import golden  # noqa: E402

SIG = Path(os.environ.get("QRS_SAMPLES", "build/rec100.txt"))
RTL = Path(os.environ.get("QRS_PEAKS", "build/rtl_peaks.txt"))


def main() -> None:
    ints = np.loadtxt(SIG).astype(float)
    res = golden.detect(ints)
    rtl = np.loadtxt(RTL).astype(int)

    beat = int(np.median(np.diff(res.peaks))) if len(res.peaks) > 1 else 300
    tol = beat // 3

    tp = 0
    used = set()
    for d in rtl:
        near = [j for j, t in enumerate(res.peaks)
                if abs(int(t) - int(d)) <= tol and j not in used]
        if near:
            used.add(min(near, key=lambda j: abs(int(res.peaks[j]) - int(d))))
            tp += 1

    print(f"golden peaks: {len(res.peaks)}")
    print(f"rtl peaks:    {len(rtl)}")
    print(f"beat period:  {beat} samples")
    print(f"tolerance:    ±{tol} samples (beat/3)")
    print(f"matched:      {tp}/{len(rtl)} = {tp/max(len(rtl),1)*100:.1f}%")


if __name__ == "__main__":
    main()
