# Results

Produced by the scripts in `scripts/vivado/` on 19 Dec 2026, Vivado 2026.1.

| Path | Content |
| --- | --- |
| `regression_20261219_144509/` | All 32 simulations: one log per test and `summary.txt` (32 / 32 pass) |
| `fpga_build_20261219_1436/` | Bitstream and the timing, utilization, power, DRC and route reports |
| `coverage_20261219_1437/` | UVM functional coverage and scoreboard summary |
| `board_demo_baselined/` | Board photos of each demonstration step and a serial capture |
| `gui_run_20261117_baseline/` | Vivado screenshots (waveforms, device, timing, utilization, power, DRC, schematic) |

The board photos and serial capture (19 and 20 Nov) and the screenshots
(17 Nov) were taken at tag `baselined`, before the files and modules were
renamed. The design is the same: the 19 Dec build has the same utilization,
timing and power as the 17 Nov one.

The 19 Dec runs were made on the working tree that was then committed as
`72751d3`, so `summary.txt` and `BUILD_INFO.txt` show the previous commit,
`cf299ee`. The bitstream was built before an unused wire that the SoC
testbench probes was put back; the hardware is the same.
