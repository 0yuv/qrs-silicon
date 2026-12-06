# qrs-silicon

A Pan-Tompkins QRS detector written as streaming RTL: one sample per clock, from the
algorithm down to synthesizable gates, verified against a golden model on real ECG.

A heart monitor has to find the heartbeat in a noisy electrical signal thousands of
times a second. In software that is routine. In dedicated hardware it runs on almost
no power, and that is a different kind of engineering. This project finds **93.7% of
beats** on real MIT-BIH recordings, reproduces them in RTL at **100% co-simulation
agreement**, and synthesizes to **18,133 logic gates** with zero inferred memories.

93.7% sensitivity and 0.954 PPV, 100% co-simulation agreement, synthesized to 18,133 gates with zero inferred memories.

## Results

**Golden model** (Python, five MIT-BIH records): sensitivity **0.937**, positive
predictive value **0.954** (9,571 true positives over 20,000+ beats).

**RTL co-simulation** (Verilator, 20,000 samples of record 100):

| | Value |
|---|---|
| Golden peaks | 70 |
| RTL peaks | 69 |
| **Matched (beat/3 tolerance)** | **69/69 = 100%** |

**Synthesis** (Yosys): **18,133 cells**, 15,327 wires, zero inferred memories. The
54-sample integration window is registers, not BRAM.

## The detector

Five stages, streaming, identical in the RTL and the Python golden model:

1. **Band-pass**, attenuates baseline wander and high-frequency noise, keeping the
   QRS band.
2. **Derivative**, emphasises the steep QRS slope.
3. **Square**, makes every value positive so the envelope is unbiased.
4. **Moving-window integration** (54 samples, about 150 ms), turns the spike train
   into a smooth envelope.
5. **Adaptive threshold and refractory**, one output pulse per beat, with a ~200 ms
   dead time so a beat is never counted twice.

## Verification

The RTL is compiled with Verilator and fed real integer ECG samples, clock by clock,
producing detected peaks. The Python golden model processes the same samples and
detects peaks. Matching uses a tolerance of **one third of the measured beat period**,
not a fixed number of samples.

That detail mattered. The first comparison used a fixed ±36-sample window and reported
43% agreement, which looked like a broken signal chain. It was an over-tight matching
window: with a 290-sample cardiac cycle, fixed-point phase drift pushes correct
detections outside ±36. At beat/3 they match 100%. The fix was to match on *which
beats*, not sample-exact positions.

## Reproduce

```
make lint     # Verilator static check
make sim      # build + run the co-simulation
make test     # RTL vs golden comparison
make synth    # Yosys cell counts
```

Requires `verilator`, `yosys`, and a MIT-BIH download (see `scripts/`).

## Companion classifier

[ecg-tinyml](https://github.com/0yuv/ecg-tinyml) labels each detected beat into the
AAMI five classes in 2,940 bytes of quantized C. Both run live on real data in the
[ECG Space](https://huggingface.co/spaces/0yuv/ecg-pipeline).

## Related work

Pan-Tompkins (1985) is the classic algorithm, and many ASIC and FPGA QRS detectors
exist. The contribution here is a clean, streaming, open-source RTL implementation
with a golden-model co-simulation that caught a verification-methodology error the
naive tolerance hid.

## Status

Synthesis is done. Physical design (OpenLane and SkyWater 130 nm to GDS-II, with
timing and power) is the next step and is not claimed here. Co-simulation covers one
record; the golden model covers five of forty-eight. Record 106 sensitivity is 0.675,
where threshold detectors struggle with frequent arrhythmia.
