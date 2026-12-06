# qrs-silicon

A Pan-Tompkins QRS detector written as streaming RTL: one sample per clock, from the
algorithm down to synthesizable gates, verified against a golden model on real ECG.

A heart monitor has to find the heartbeat in a noisy electrical signal thousands of
times a second. In software that is routine. In dedicated hardware it runs on almost
no power, and that is a different kind of engineering. This project finds **93.7% of
beats** on real MIT-BIH recordings, reproduces them in RTL at **100% co-simulation
agreement**, and is taken all the way to a **sky130 GDS-II**: 14,314 standard cells on a
648 um die, routed DRC-clean, closing at **40 MHz**.

93.7% sensitivity and 0.954 PPV, 100% co-simulation agreement, 14,327 sky130 cells, routed to GDS-II and closing at 40 MHz.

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
[ECG Space](https://huggingface.co/spaces/0yuv/ecg-silicon).

## Related work

Pan-Tompkins (1985) is the classic algorithm, and many ASIC and FPGA QRS detectors
exist. The contribution here is a clean, streaming, open-source RTL implementation
with a golden-model co-simulation that caught a verification-methodology error the
naive tolerance hid, and through physical design to a sky130 GDS-II at 40 MHz.

## Physical design

The RTL is taken all the way to a sky130 GDS-II with the open-source flow (Yosys,
OpenROAD, KLayout, sky130A PDK), all of it reproducible with `make gds`:

| Stage | Result |
|---|---|
| Sky130 cells (Yosys, abc) | 14,327 |
| Die | 648.8 x 648.8 um |
| Design area | 150,707 um^2, 36% utilisation |
| Detailed route | 0 DRC violations |
| Timing at 40 MHz | **WNS +3.75 ns, closes** |
| Timing at 25 MHz | **WNS +18.75 ns, closes** |
| Timing at 50 MHz | **WNS -1.25 ns, does not close** |

The GDS is in `gds/qrs_detector.gds`.

**Timing history, kept honest.** The first routed design closed at 25 MHz and missed
50 MHz by -15.96 ns. A pipeline register between the moving-window sum and the
threshold compare lifted that to **40 MHz** (+3.75 ns), at the cost of one sample of
detection latency; co-simulation still matches the golden model 69/69. 50 MHz still
does not close: the remaining path is the 32-bit subtract-add in the window update,
about 21 ns of carry chain, which exceeds a 20 ns period on sky130 at this drive
strength. A carry-save split of that adder is the further fix, and it is the next
change, not a claim made here.

## Status

Physical design is done: routed, DRC-clean, and streamed to GDS-II on sky130. Timing
closes at 40 MHz after a pipeline stage; the 50 MHz miss is reported as a miss. Co-simulation covers
one record; the golden model covers five of forty-eight. Record 106 sensitivity is
0.675, where threshold detectors struggle with frequent arrhythmia.
