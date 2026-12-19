# Safety-Oriented RISC-V SoC

Dual-core lockstep RISC-V SoC with run-time selectable safety profiles,
prototyped on a Digilent Arty A7-100T (`xc7a100tcsg324-1`, 40 MHz).

Two unmodified [Ibex](https://github.com/lowRISC/ibex) cores run the same
firmware. Logic outside the cores compares their bus traffic every cycle,
watches a firmware heartbeat, latches the first fault with a code and puts the
SoC into a safe state. Faults can be injected from the board buttons.

M.Tech dissertation, BITS Pilani, 2026. Tools: Vivado 2026.1 / XSim.

## Architecture

```
 fw image --> [ Ibex A ]<-->[ RAM A ]          [ MMIO config x2 ]
                   |                            profile, injection auth,
                   | bus                        heartbeat, fault status
                   v
             [ lockstep comparator ] -----> [ fault manager ] --> safe state
             [ paired capture stage]            ^          \--> diagnostic log
                   ^                            |
                   | bus                  [ watchdog /     ]
 fw image --> [ Ibex B ]<-->[ RAM B ]     [ progress timer ]
                   ^
             fault injectors (Diagnostic profile only)
```

Each core has its own 16 KiB RAM at `0x0010_0000`, loaded from the same image.
The comparator only looks at what the cores drive and receive on their
instruction and data buses; nothing inside Ibex is changed or probed.

| Fault code | Detected by | Module |
| --- | --- | --- |
| `01` | instruction-bus mismatch | `dcls_comparator` |
| `02` | data-bus mismatch | `dcls_comparator`, `dcls_paired_data_capture_stage` |
| `03` | heartbeat too early, too late or missing | `safety_execution_supervisor` |
| `04` | Ibex double fault on either core | Ibex output |
| `05` | profile register does not match its stored complement | `safety_mmio_config` |
| `06` | the two MMIO config copies disagree | two `safety_mmio_config` instances |

The fault manager (`safety_fault_manager`) holds the fault until reset. In the
safe state both cores are held in reset and RAM and MMIO writes are blocked.
The diagnostic logger keeps the last four faults across resets.

### Profiles

| Profile | Lockstep | Watchdog, safe state, log | Fault injection |
| --- | --- | --- | --- |
| Basic `00` | off | on | no |
| Safety `01` | on | on | no |
| Diagnostic `10` | on | on | yes, after authorisation |

### Registers (base `0x0020_0000`)

| Offset | Name | |
| --- | --- | --- |
| `0x00` | `PROFILE_CTRL` | R/W |
| `0x04` | `INJECTION_AUTH` | R/W |
| `0x08` | `PROFILE_STATUS` | R |
| `0x0C` | `FAULT_STATUS` | R |
| `0x10` | `HEARTBEAT` | R/W |
| `0x14` | `BOARD_CTRL` (SW1:SW0) | R |

## Layout

```
rtl/soc/        safety_riscv_soc.v (top), core_channel.v (Ibex + RAM + guards)
rtl/safety/     comparator, capture stage, injectors, supervisor,
                fault manager, logger, MMIO config
rtl/board/      Arty A7 wrapper, MMCM, debounce, injection control, UART report
ip/ibex/        Ibex and lowRISC primitives (third party, unmodified)
constraints/    pins, clock, timing guard band
fw/src/         firmware: start-up, platform layer, apps, assembly tests
fw/images/      memory images used by simulation and the bitstream
tb/unit/        module tests
tb/soc/         SoC tests with firmware
tb/board/       board-level test (switches, buttons, LEDs, UART)
tb/sva/         assertions, attached with bind
tb/uvm/         UVM environment for fault manager + supervisor + logger
scripts/        Vivado flow (Tcl), firmware and code generators (Python)
results/        reports, logs and board captures
docs/           known limitations
```

All RTL in `rtl/` is Verilog (no SystemVerilog constructs). Testbenches,
assertions and the UVM environment are SystemVerilog.

## Running

Vivado Tcl console:

```
source <repo>/scripts/vivado/create_project.tcl    ;# project in build/vivado
source <repo>/scripts/vivado/run_regression.tcl    ;# all 32 simulations
source <repo>/scripts/vivado/freeze_run.tcl        ;# project, regression, bitstream, reports
```

`run_regression.tcl` writes one log per test and `summary.txt` to
`results/regression_<date>/`. A single test can be run from the GUI: make its
simulation set active and run a behavioural simulation. `board_demo` runs the
whole board sequence.

Firmware (only needed to change it; the images are checked in):

```
bash fw/build.sh             # build and compare with fw/images
bash fw/build.sh --install   # build and replace fw/images
```

The battery-monitor logic also has a host test (any C compiler):

```
cd fw/src/apps/battery_monitor
gcc -I. tests/test_battery_monitor.c battery_monitor.c battery_dataset.c -o /tmp/bm_test && /tmp/bm_test
```

## Board

Program the bitstream from `results/fpga_build_*/`, open the USB-UART at
115200 8N1.

| Control | |
| --- | --- |
| SW1:SW0 | profile: `00` Basic, `01` Safety, `10` Diagnostic |
| SW3 | arm the injection buttons |
| BTN0 | flip a bit in the instruction word going into Core B (code `01`) |
| BTN1 | flip a bit in the read data going into Core B (code `02`) |
| BTN2 | flip a Core B address bit at the comparator input; SW2 down instruction (`01`), up data (`02`) |
| BTN3 | stall both cores, the watchdog expires (code `03`) |
| RESET | leave the safe state |

| LED | |
| --- | --- |
| LD4 | heartbeat |
| LD5 | lockstep on |
| LD6 | fault latched |
| LD7 | safe state |
| LD0 | green ok, red fault |
| LD1 | blue injection allowed, red injected |
| LD2 | fault code: red bit 0, green bit 1, blue bit 2 |
| LD3 | profile: blue Basic, green Safety, red Diagnostic |

The UART prints `[BOOT]` and the stored fault log after every reset, a
`[STAT]` line every 1.7 s, and `[INJ ]` / `[FLT ]` lines with the fault code
and the detection latency in clock cycles.

## Results

| | |
| --- | --- |
| Regression | 32 / 32 pass |
| Timing at 40 MHz | met, 1.5 ns setup margin |
| Utilization | 8,350 LUT, 4,823 FF, 8 BRAM (13 % of the LUTs) |
| One core channel | about 3,670 LUT |
| Safety logic outside the cores | 336 LUT, 376 FF |
| Power (Vivado estimate) | 0.244 W |
| Battery workload | Basic 1,284 cycles, Safety 1,522 (+18.5 %) |
| Board | every injected fault detected; 1 to 7 cycles for a mismatch, < 256 for a hang |

Details and the board captures are in `results/`.

## Notes

- The clock is 40 MHz because the longest path (decode, ALU, branch,
  cross-core compare, data grant, about 23 ns) met 50 MHz only by a few
  tens of picoseconds.
- The two MMIO config instances carry `DONT_TOUCH`. Without it synthesis
  merges the identical copies and the replica check compares a block with
  itself.
- Memory images are padded to the full 4096 words. Block RAM starts at zero,
  but unwritten words are X in simulation and the Ibex prefetcher reads one
  word past the last instruction.

Limitations are listed in `docs/KNOWN_LIMITATIONS.md`.

## License

Apache-2.0, see `LICENSE`. `ip/ibex/` is lowRISC Ibex, also Apache-2.0,
used as published.
