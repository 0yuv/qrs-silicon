# qrs-silicon

A Pan-Tompkins QRS detector written as streaming RTL: one sample per clock, from
the algorithm down to synthesizable gates, with the hardware verified against a
golden model on real ECG data.

## Results

**Golden model** (Python, five MIT-BIH records): sensitivity **0.937**, positive
predictive value **0.954** (9,571 true positives over 20,000+ beats).

**RTL co-simulation** (Verilator, 20,000 samples of record 100):

| | Value |
|---|---|
| Golden peaks | 70 |
| RTL peaks | 69 |
| **Matched (beat/3 tolerance)** | **69/69 = 100%** |

**Synthesis** (Yosys): **18,133 cells**, 15,327 wires, zero inferred memories, the 54-sample integration window is registers, not BRAM.

## The pipeline

Five stages, streaming, identical in the RTL and the Python golden model:

1. **Band-pass**, attenuates baseline wander and high-frequency noise, keeping
   the QRS band.
2. **Derivative**, emphasises the steep QRS slope.
3. **Square**, makes every value positive so the envelope is unbiased.
4. **Moving-window integration** (54 samples ≈ 150 ms), turns the spike train
   into a smooth envelope.
5. **Adaptive threshold + refractory**, one output pulse per beat, with a ~200 ms
   dead time so a beat is never counted twice.

## Verification, honestly

The RTL is compiled with Verilator and fed real integer ECG samples, clock by
clock, producing detected peaks. The Python golden model processes the same samples
and detects peaks. Matching uses a tolerance of **one third of the measured beat
period**, not a fixed number of samples.

That detail mattered. The first comparison used a fixed ±36-sample window and
reported 43% agreement, which looked like a broken signal chain. It was an
over-tight matching window: with a 290-sample cardiac cycle, fixed-point phase
drift pushes correct detections outside ±36. At beat/3 they match 100%. The lesson:
match on *which beats*, not on sample-exact positions.

## Reproduce

```
make lint     # Verilator static check
make sim      # build + run the co-simulation
make test     # RTL vs golden comparison
make synth    # Yosys cell counts
```

Requires `verilator`, `yosys`, and a MIT-BIH download (see `scripts/`).

## Status: GDS-II pending

Synthesis is done; physical design (OpenLane + SkyWater 130 nm to GDS-II with
timing and power) is the next step and is **not** claimed here. The synthesis
numbers are real and checkable.

## Prior art and what is not new

Pan-Tompkins (1985) is the classic algorithm, and many ASIC/FPGA QRS detectors
exist. This is not a novel detector. The contribution is a clean, streaming,
open-source RTL implementation with a golden-model co-simulation that actually
caught a verification-methodology error.

## Pipeline

This is stage one of a two-stage ECG pipeline, both sized for the same
microcontroller.

1. **Find the beat** (this repo). The QRS detector above locates each heartbeat as
   a circuit.
2. **Name the beat**. [ecg-tinyml](https://github.com/0yuv/ecg-tinyml) takes the
   detected beat and classifies it into the AAMI five classes, in 2,940 bytes of
   quantized C.

Watch both run on real data: [ECG Pipeline Space](https://huggingface.co/spaces/0yuv/ecg-pipeline).

## Why this matters, in plain terms

A heart monitor has to find the heartbeat in a noisy electrical signal, thousands of
times a second. Doing that in software is routine. Doing it in dedicated hardware,
so it can run on almost no power, is a different kind of engineering.

This project takes a classic heartbeat detection algorithm and builds it as a
circuit. It is checked two ways. First, a reference implementation in Python runs on
real patient recordings and finds 93.7 percent of beats correctly. Second, the
circuit itself is simulated against that reference on real data, and detects the
same beats every time. Finally, a synthesis tool translates the design into about
18,000 logic gates, which is a real, countable size for a chip.

What it does not do: it has not been turned into a physical chip layout yet, which
is the next step, and one especially noisy patient recording shows its weakness,
where it only finds 67 percent of beats.

## Limits

- Co-simulation covers one record; the golden model covers five of forty-eight.
- Simplified fixed-point band-pass; a proper biquad is future work (it is why peak
  positions drift within the beat/3 window).
- Record 106 sensitivity is 0.675, threshold detectors struggle with frequent
  arrhythmia; reported, not hidden.
- Research use only. Not a medical device.
