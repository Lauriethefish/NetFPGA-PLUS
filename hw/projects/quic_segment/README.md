# quic_segment

Standalone QUIC segmentation project, following the `quic_encrypt` layout.
The initial RTL is a pass-through scaffold: it preserves AXI-stream data,
byte enables, metadata and packet boundaries, propagates backpressure, and
disables transfers during reset. Segmentation is not implemented yet.

The default interface is 512-bit data, 64-bit `tkeep`, and 128-bit `tuser`.
The simulation harness uses the same approximately 344.8 MHz clock as
`quic_encrypt`. The scaffold has no AES-GCM or clock-converter dependencies.

## Editor

Open `quic_segment.code-workspace` from the repository root, or open this project
directory directly. The local Slang configuration checks the complete simulation
hierarchy using declarations for the two generated simulation IPs. It uses the
same warning policy as `quic_encrypt`, retaining narrowing and sign-conversion
warnings. See [.slang/README.md](.slang/README.md) for the server installation.

The repository-root Slang configuration remains focused on `quic_encrypt`;
use the dedicated workspace for this project.

## Build and simulation

On a machine with Vivado 2023.2, first load the normal Vivado and NetFPGA
environment, then select this project:

```bash
export NF_PROJECT_NAME=quic_segment
export NF_DESIGN_DIR="$NFPLUS_FOLDER/hw/projects/$NF_PROJECT_NAME"
make -C "$NF_DESIGN_DIR/hw" sim TESTNAME=both_passthrough
```

`simgui` opens the same simulation in the Vivado GUI. `all` packages
`NetFPGA:NetFPGA:quic_segment:1.0` for integration into another design.
Both the simulation and IP packaging scripts discover production RTL in `hw/hdl`.
Simulation additionally discovers its wrappers and testbench in `hw/sim`.
Editor stubs are never included in Vivado source lists.

The `test/both_passthrough/run.py` NFTest generates single- and multi-beat UDP
packets and expects identical output. The Makefile reconciles the recorded
AXI-stream output against those expected packets after simulation.

Python tests can set simulation-top parameters before elaboration:

```python
nftest_set_sim_parameters(CORE_PERIOD=2.9)
```

Additional design parameters must first be exposed by `top_tb` and forwarded
through `top_sim`. Each test starts with a fresh parameter override file.
