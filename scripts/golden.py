#!/usr/bin/env python3
"""Golden model: Pan-Tompkins QRS detector in floating point.

This is the reference the RTL must match. The algorithm, as published:

  1. Band-pass filter 5-15 Hz (we use a simple second-order difference form that
     matches the RTL integer arithmetic).
  2. Derivative (5-point).
  3. Square.
  4. Moving-window integration over ~150 ms (54 samples at 360 Hz).
  5. Adaptive threshold with a refractory period.

The RTL implementation uses fixed-point; this model uses the same structure so the
co-simulation can compare detections sample-for-sample.

Input: MIT-BIH records via wfdb (MLII lead), 360 Hz.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np

DATA_ROOT = Path("/tmp/mitdb/mit-bih-arrhythmia-database-1.0.0")
FS = 360
WINDOW = 54          # integration window (~150 ms)
REFRACTORY = 72      # samples (~200 ms)


@dataclass
class DetectResult:
    peaks: np.ndarray      # detected R-peak sample indices
    integrated: np.ndarray # the integrated signal (for plotting / RTL comparison)


def bandpass(x: np.ndarray) -> np.ndarray:
    """Cascaded first/second-order stages approximating 5-15 Hz.

    Chosen so the integer RTL can implement the same transfer function with
    fixed-point coefficients. Coefficients are scaled by 64 in the RTL.
    """
    # Simple two-pole high-pass followed by two-pole low-pass, integer-friendly.
    hp_a = 1.0
    hp_b = -1.0
    y1 = np.zeros_like(x)
    prev_x = 0.0
    prev_y = 0.0
    for i, v in enumerate(x):
        y = hp_a * v + hp_b * prev_x + 0.98 * prev_y
        y1[i] = y
        prev_x = v
        prev_y = y
    # Low-pass (moving average of 5) smooths the high-frequency residue.
    kernel = np.ones(5) / 5.0
    return np.convolve(y1, kernel, mode="same")


def derivative(x: np.ndarray) -> np.ndarray:
    """Five-point derivative, as in Pan-Tompkins."""
    k = np.array([-1, -2, 0, 2, 1], dtype=float) / 8.0
    return np.convolve(x, k, mode="same")


def square(x: np.ndarray) -> np.ndarray:
    return x * x


def integrate(x: np.ndarray, window: int = WINDOW) -> np.ndarray:
    """Moving-window sum (boxcar) of length `window`."""
    c = np.cumsum(np.insert(x, 0, 0.0))
    out = np.zeros_like(x)
    for i in range(len(x)):
        lo = max(0, i - window + 1)
        out[i] = (c[i + 1] - c[lo]) / (i + 1 - lo)
    return out


def detect(x: np.ndarray) -> DetectResult:
    """Full pipeline, mirroring rtl/qrs_detector.v stage for stage.

    The threshold and refractory logic here match the RTL exactly (adaptive
    threshold that rises toward the observed peak and decays slowly), so a
    co-simulation compares two implementations of one algorithm rather than two
    different algorithms. This is what makes the RTL-vs-golden comparison
    meaningful.
    """
    bp = bandpass(x)
    der = derivative(bp)
    sq = square(der)
    integ = integrate(sq)

    peaks = []
    thresh = 0.0
    peak_est = 0.0
    refractory = 0

    for i in range(2, len(integ)):
        cur = integ[i]
        prev = integ[i - 1]
        prev2 = integ[i - 2]

        if refractory > 0:
            refractory -= 1
        if cur > peak_est:
            peak_est = cur

        # local maximum above threshold, outside the refractory window
        if refractory == 0 and prev > thresh and prev >= prev2 and prev >= cur:
            peaks.append(i - 1)
            refractory = REFRACTORY
            thresh = thresh * 0.5 + peak_est * 0.5
        elif thresh > peak_est / 8.0:
            thresh -= thresh / 64.0

    return DetectResult(peaks=np.array(peaks, dtype=np.int64), integrated=integ)


def load_signal(rec: str) -> np.ndarray:
    import wfdb
    r = wfdb.rdrecord(str(DATA_ROOT / rec), channels=[0])
    return r.p_signal[:, 0].astype(np.float64)


def score(detected: np.ndarray, truth: np.ndarray, tol: int = 36) -> dict:
    """Sensitivity and positive predictive value within a tolerance window."""
    tp = 0
    used = set()
    for d in detected:
        near = [j for j, t in enumerate(truth) if abs(int(t) - int(d)) <= tol and j not in used]
        if near:
            used.add(min(near, key=lambda j: abs(int(truth[j]) - int(d))))
            tp += 1
    fp = len(detected) - tp
    fn = len(truth) - tp
    sens = tp / (tp + fn) if (tp + fn) else 0.0
    ppv = tp / (tp + fp) if (tp + fp) else 0.0
    return {"tp": tp, "fp": fp, "fn": fn, "sensitivity": sens, "ppv": ppv}


if __name__ == "__main__":
    recs = ["100", "101", "103", "105", "106"]
    tot_tp = tot_fp = tot_fn = 0
    for rec in recs:
        sig = load_signal(rec)
        import wfdb
        ann = wfdb.rdann(str(DATA_ROOT / rec), "atr")
        truth = ann.sample[[s == "N" for s in ann.symbol]]
        res = detect(sig)
        sc = score(res.peaks, truth)
        tot_tp += sc["tp"]; tot_fp += sc["fp"]; tot_fn += sc["fn"]
        print(f"{rec}: det={len(res.peaks):4d} truth={len(truth):4d} "
              f"sens={sc['sensitivity']:.3f} ppv={sc['ppv']:.3f}")
    sens = tot_tp / (tot_tp + tot_fn)
    ppv = tot_tp / (tot_tp + tot_fp)
    print(f"\noverall: sensitivity {sens:.4f}  PPV {ppv:.4f}  "
          f"(TP {tot_tp}, FP {tot_fp}, FN {tot_fn})")
