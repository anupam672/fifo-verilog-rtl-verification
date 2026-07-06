# Synchronous FIFO Design with Verification

A parameterizable synchronous FIFO (First-In-First-Out buffer) in Verilog, with full/empty flag logic, overflow/underflow protection, and a reference-model-based self-checking testbench.

## Overview

- **`sync_fifo.v`** — the FIFO design: a circular buffer with separate read/write pointers, a live element count, and `full`/`empty` status flags.
- **`fifo_tb.v`** — a self-checking testbench that mirrors every write/read against an independent reference queue model and cross-checks the FIFO's actual output against it.

## Design Details

- **Parameterizable:** `DATA_WIDTH` and `DEPTH` are both parameters — the same RTL scales to any word size or buffer depth (`DEPTH` should be a power of 2).
- **Full/empty via live count:** rather than the classic wrap-around-pointer-comparison trick, this design keeps an explicit `fifo_count` register, which makes the full/empty logic unambiguous and easy to verify: `full = (count == DEPTH)`, `empty = (count == 0)`.
- **Overflow/underflow protection:** writes are gated by `wr_en && !full`, reads by `rd_en && !empty`. Asserting `wr_en` while full, or `rd_en` while empty, is safely ignored rather than corrupting data or pointers.
- **Simultaneous read+write handling:** if both a valid read and a valid write happen in the same clock cycle, the count correctly stays unchanged instead of double-counting.

## Testbench Coverage

The testbench cross-checks the DUT against an independent reference queue model, running 141 checks across five categories:

1. **Basic write/read** — single item in, single item out, verifying data integrity and flag transitions.
2. **Fill to full + overflow protection** — writes exactly `DEPTH` items, confirms `full` asserts at the right count, then attempts one extra write while full and confirms it's silently dropped (not stored, doesn't corrupt existing data).
3. **Underflow protection** — attempts a read while empty and confirms it's safely ignored, then confirms the FIFO still operates normally afterward.
4. **Simultaneous read + write** — issues a read and a write in the same cycle and confirms the count and data ordering stay correct.
5. **Randomized stress test** — 200 pseudo-randomized interleaved read/write operations, cross-checked against a golden reference queue model that mirrors expected FIFO contents.

One real bug was caught and fixed during development of this testbench: the reference model was originally checking the `full` flag *after* a write completed rather than *before*, which caused the exact write that filled the FIFO to capacity to be silently mis-tracked. This is a good example of why testbench logic itself needs to be reasoned through carefully, not just the design under test.

## How to Run

Requires [Icarus Verilog](http://bleyer.org/icarus/) and [GTKWave](http://gtkwave.sourceforge.net/).

```bash
# Compile
iverilog -g2005-sv -o fifo_sim sync_fifo.v fifo_tb.v

# Run simulation
vvp fifo_sim

# View waveform
gtkwave fifo_tb.vcd
```

Expected output:
```
TOTAL: 141 passed, 0 failed
ALL TESTS PASSED
```

## Waveform

See `waveform.png` for a simulation screenshot showing `wr_en`, `rd_en`, `full`, `empty`, `count`, and `rd_data` across the test sequence.

## Tech Stack

Verilog, Parameterized Module Design, Icarus Verilog (simulation), GTKWave (waveform viewing)
