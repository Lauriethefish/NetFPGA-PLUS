Main-project Make recipes
=========================

The four hw/Makefiles set project identity and include project.mk. They also
work when nf_test.py copies them into the project's test directory: PROJECT_DIR
is derived from the calling Makefile, and all recipe paths are absolute.
NF_PROJECT_NAME/NF_DESIGN_DIR are exported for the selected project. Other tool
settings still come from settings.sh. VIVADO defaults to vivado.

Targets
-------
all: package for ip projects; project for quic_accel.
libraries: package quic_common through the shared Tcl driver.
design-ips: libraries, then checksum and encryption packages for quic_accel.
package: package the selected IP using hw/tcl/project.tcl.
project/projectgui: build the device bitstream in batch/GUI mode.
prepare-test: clear old simulation artifacts, copy register definitions where
  needed, and run test/<TESTNAME>/run.py from test/. Only quic_encrypt receives
  NFTEST_SIM_PARAMETERS; simclean removes any stale parameter file first.
sim/simgui: prepare dependencies and test inputs, invoke the shared simulation
  driver, and reconcile packets (plus register transactions for quic_accel).
reg: retain quic_accel's register-export flow; no work for standalone IPs.
clean/simclean: remove generated artifacts owned by this project. Preserve the
  copied test/Makefile so repeated nf_test.py invocations remain usable.

The device explicitly invokes the two dependent IP Makefiles. Each is told to
skip rebuilding quic_common, which was already packaged by the parent target.
Tcl does not schedule dependencies. Standard library cores must already exist,
as in the previous build flow. AES-GCM generation now runs through encryption's
Tcl generate_sources hook, rather than a duplicate Makefile generator target.

Examples (after loading the Vivado environment and tools/settings.sh)
------------------------------------------------------------------
  make -C "$NFPLUS_FOLDER/hw/projects/quic_encrypt/hw" package
  make -C "$NFPLUS_FOLDER/hw/projects/quic_segment/hw" sim TESTNAME=both_segment_random
Use the project's actual test directory name. nf_test.py can continue selecting
tests and invoking make sim/simgui TESTNAME=... in the copied test Makefile.

Validation
----------
  python3 tools/make/tests/test_projects.py
  tclsh tools/tcl/tests/build.test.tcl

The Make tests use isolated fixtures and a Vivado command double. They exercise
all four projects from hw/ and copied test/ Makefiles, parallel dependency
ordering, prepared overrides, output reconciliation, and failure propagation.
They do not validate actual Vivado packaging, XSim or FPGA implementation.
