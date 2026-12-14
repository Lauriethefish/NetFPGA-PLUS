# quic_segment editor support

Open `quic_segment.code-workspace` at the repository root. It selects this
project's `.slang/local/bin/slang-server` and checks `hw/hdl`, `hw/sim`, and the editor-only
simulation IP declarations under `stubs`.

The local Linux x64 slang-server v0.3.1 executable was copied from the working
`quic_encrypt` installation. The `local` directory is ignored by Git. On another
machine, install the same server in that location and update `slang.path` in the
workspace file and this project's `.vscode/settings.json` for its checkout path.
Use **slang: Restart Language Server** after changing it.

The `.slang/quic_segment.f` file lists all RTL in simulation compile order, with
`top_tb` as the top. `stubs/external_modules.sv` declares only the interfaces of
`quic_segment_axis_sim_stim_ip0` and `quic_segment_axis_sim_record_ip0`, matching
the generated 512-bit stream. Keep these declarations synchronized with their
Vivado configuration. They are for editing only and must not be added to Vivado
source lists.

Implicit widening, arithmetic operand mismatch and explicitly disconnected
output warnings are suppressed. Narrowing, sign conversion, and omitted-port
warnings remain enabled. Unused and undriven declarations are suppressed only
inside the editor stubs; the unused scaffold clock is explicitly annotated.
