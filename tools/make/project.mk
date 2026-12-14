# Shared recipes for the four main projects. Make owns dependency scheduling,
# NFTest input generation and output reconciliation; Tcl builds one definition.
.DEFAULT_GOAL := all
PYTHON_BNRY ?= python3
VIVADO ?= vivado
export NF_PROJECT_NAME := $(PROJ)
export NF_DESIGN_DIR := $(PROJECT_DIR)
HW_DIR := $(PROJECT_DIR)/hw
TEST_DIR := $(PROJECT_DIR)/test
BUILD_SCRIPT := $(NFPLUS_FOLDER)/tools/tcl/build_project.tcl
DEFINITION := $(HW_DIR)/tcl/project.tcl
SCRIPTS_DIR := $(NFPLUS_FOLDER)/tools/scripts
SIM_VIVADO_MODE = $(if $(filter simgui,$(MAKECMDGOALS)),gui,batch)

.PHONY: all libraries design-ips package project projectgui sim simgui prepare-test simclean clean reg

ifeq ($(PROJECT_KIND),device)
all: project
else
all: package
endif

libraries:
ifneq ($(SKIP_SHARED_LIBRARY),1)
	cd "$(NFPLUS_FOLDER)/hw/quic_common" && NF_PROJECT_NAME=quic_common NF_DESIGN_DIR="$(NFPLUS_FOLDER)/hw/quic_common" $(VIVADO) -mode batch -source "$(BUILD_SCRIPT)" -tclargs "$(NFPLUS_FOLDER)/hw/quic_common/project.tcl" package
endif

# Explicit device dependencies; there is no dependency scheduler inside Tcl.
design-ips: libraries
ifeq ($(PROJECT_KIND),device)
	$(MAKE) -C "$(NFPLUS_FOLDER)/hw/projects/udp_checksum_calculator/hw" package SKIP_SHARED_LIBRARY=1
	$(MAKE) -C "$(NFPLUS_FOLDER)/hw/projects/quic_encrypt/hw" package SKIP_SHARED_LIBRARY=1
endif

package: libraries
	cd "$(HW_DIR)" && $(VIVADO) -mode batch -source "$(BUILD_SCRIPT)" -tclargs "$(DEFINITION)" package

project: design-ips
	cd "$(HW_DIR)" && $(VIVADO) -mode batch -source "$(BUILD_SCRIPT)" -tclargs "$(DEFINITION)" bitstream

projectgui: design-ips
	cd "$(HW_DIR)" && $(VIVADO) -mode gui -source "$(BUILD_SCRIPT)" -tclargs "$(DEFINITION)" bitstream

prepare-test: simclean
	test -n "$(TESTNAME)" && test -f "$(TEST_DIR)/$(TESTNAME)/run.py"
ifeq ($(PROJECT_KIND),device)
	cp -f "$(TEST_DIR)/reg_defines_$(PROJ).py" "$(TEST_DIR)/$(TESTNAME)/reg_defines_$(PROJ).py"
endif
ifeq ($(SIM_PARAMETERS),1)
	cd "$(TEST_DIR)" && env -u PYTHONHOME PYTHONPATH="$(SCRIPTS_DIR):$(SCRIPTS_DIR)/NFTest:$(TEST_DIR)" NFTEST_SIM_PARAMETERS="$(TEST_DIR)/sim_parameters.sim" "$(PYTHON_BNRY)" "$(TEST_DIR)/$(TESTNAME)/run.py"
else
	cd "$(TEST_DIR)" && env -u PYTHONHOME -u NFTEST_SIM_PARAMETERS PYTHONPATH="$(SCRIPTS_DIR):$(SCRIPTS_DIR)/NFTest:$(TEST_DIR)" "$(PYTHON_BNRY)" "$(TEST_DIR)/$(TESTNAME)/run.py"
endif

sim simgui: design-ips prepare-test
	cd "$(TEST_DIR)" && $(VIVADO) -mode $(SIM_VIVADO_MODE) -source "$(BUILD_SCRIPT)" -tclargs "$(DEFINITION)" sim
ifeq ($(CHECK_SINGLE_STREAM),1)
	test -s "$(TEST_DIR)/single_expected.axi" -a -s "$(TEST_DIR)/single_log.axi"
endif
	cd "$(TEST_DIR)" && "$(PYTHON_BNRY)" "$(SCRIPTS_DIR)/nf_sim_reconcile_axi_logs.py"
ifeq ($(PROJECT_KIND),device)
	cd "$(TEST_DIR)" && "$(PYTHON_BNRY)" "$(SCRIPTS_DIR)/nf_sim_registers_axi_logs.py"
endif

simclean:
	rm -rf "$(HW_DIR)/project/sim"
	rm -f "$(TEST_DIR)"/*.axi "$(TEST_DIR)"/*.sim "$(TEST_DIR)/seed" "$(TEST_DIR)"/*.log "$(TEST_DIR)"/vivado*.jou

clean: simclean
	rm -rf "$(HW_DIR)/project" "$(HW_DIR)/xgui" "$(HW_DIR)/.Xil" "$(HW_DIR)/ip_repo"
	rm -f "$(HW_DIR)/component.xml" "$(HW_DIR)"/vivado*.log "$(HW_DIR)"/vivado*.jou

reg:
ifeq ($(PROJECT_KIND),device)
	cd "$(HW_DIR)" && $(VIVADO) -mode batch -source "$(HW_DIR)/tcl/export_registers.tcl"
	cd "$(TEST_DIR)" && cp "$(SCRIPTS_DIR)/xparam2regdefines.py" . && "$(PYTHON_BNRY)" xparam2regdefines.py
	cd "$(TEST_DIR)" && cp "$(SCRIPTS_DIR)/python_parser.py" . && "$(PYTHON_BNRY)" python_parser.py && mv reg_defines.py "reg_defines_$(PROJ).py"
	rm -f "$(TEST_DIR)/xparam2regdefines.py" "$(TEST_DIR)/python_parser.py"
endif
