Shared NetFPGA Tcl build driver
==============================

Build one project
-----------------
Load the Vivado environment and source tools/settings.sh first. The driver uses
DEVICE, BOARD, PYTHON_BNRY and NFPLUS_FOLDER from that environment.
NF_DESIGN_DIR must match the project selected by the definition.

From the repository root:
  vivado -mode batch -source tools/tcl/build_project.tcl \
      -tclargs PATH/TO/project.tcl package
  vivado -mode batch -source tools/tcl/build_project.tcl \
      -tclargs PATH/TO/project.tcl sim
  vivado -mode batch -source tools/tcl/build_project.tcl \
      -tclargs PATH/TO/project.tcl bitstream

Project types are ip (reusable block), library (shared RTL), and device (complete
FPGA design). Use package for ip/library, sim for projects with a testbench,
and bitstream for device. Each invocation builds one project; Make must build
its dependencies first. The four main Makefiles do this automatically. Make
also runs the selected Python test before invoking the simulation driver.

Definitions are available at hw/projects/<name>/hw/tcl/project.tcl for
quic_encrypt, quic_segment, udp_checksum_calculator and quic_accel. The library
definition is hw/quic_common/project.tcl.

Files
-----
  build_project.tcl       Vivado command-line entry point
  netfpga_build.tcl       shared build and packaging implementation
  netfpga_simulation.tcl  simulation and source-generation helpers
  tests/build.test.tcl    local Tcl tests
  REFERENCE.txt           source structure, definition format, hooks and every
                          procedure's arguments, behavior and results

Production RTL belongs in hw/hdl and simulation RTL in hw/sim. Source paths
inside a definition are relative to that definition file. Generated Vivado
projects go under hw/project/<mode>.

Status and checks
-----------------
The four main project Makefiles invoke this driver. Older per-project Tcl
entry points remain available but are not used by these Make targets. Local control-flow tests pass. Real Vivado packaging and integrated
simulation, including duplicate-package handling, still need validation.

Run the local tests:
  tclsh tools/tcl/tests/build.test.tcl
