PROJ = ${NF_PROJECT_NAME}
PYTHON_BNRY ?= python3
AES_GCM_DIR = "$(NFPLUS_FOLDER)/aes-gcm"

.PHONY: all clean aes_gcm sim simgui simclean

all: clean aes_gcm
	vivado -mode batch -source tcl/quic_header_protect_ip.tcl

clean:
	rm -rf ip_*  vivado*.* *.xml xgui/ .Xil* *.*~ *.zip

aes_gcm:
	cd "$(AES_GCM_DIR)/config" && "$(PYTHON_BNRY)" gcm_config.py --mode 128 --size M --pipe 0
	rm -rf "$(AES_GCM_DIR)/src/gen_rtl_medium"
	cp -r "$(AES_GCM_DIR)/src/gen_rtl" "$(AES_GCM_DIR)/src/gen_rtl_medium"

sim:	simclean aes_gcm
	vivado -mode batch -source ../../../projects/${PROJ}/hw/tcl/${NF_PROJECT_NAME}_sim.tcl -tclargs ${TESTNAME}
	test -s ../test/single_expected.axi -a -s ../test/single_log.axi
	cd ../test && $(PYTHON_BNRY) $(NFPLUS_FOLDER)/tools/scripts/nf_sim_reconcile_axi_logs.py


simgui: simclean aes_gcm
	vivado -mode gui -source ../../../projects/${PROJ}/hw/tcl/$(NF_PROJECT_NAME)_sim.tcl -tclargs ${TESTNAME}
	test -s ../test/single_expected.axi -a -s ../test/single_log.axi
	cd ../test && $(PYTHON_BNRY) $(NFPLUS_FOLDER)/tools/scripts/nf_sim_reconcile_axi_logs.py

simclean:
	rm -rf proj_* vivado*.* *.*~ .Xil* $(NF_DESIGN_DIR)/hw/ip_repo/ $(NF_DESIGN_DIR)/hw/project/
	rm -rf *[0-9]_{stim,expected,log}.axi
	rm -f *.axi
	rm -f portconfig.sim
	rm -f seed
	rm -f *.log
	rm -f ../test/Makefile
	rm -rf ../test/*.log
	rm -rf ../test/*.axi
	rm -rf ../test/seed
	rm -rf ../test/*.sim
	rm -rf ../test/proj_*
	rm -rf ../test/ip_repo
	rm -f ../test/vivado*.*
	rm -f ../test/*_*_*/reg_defines_${NF_PROJECT_NAME}.py
	rm -f ../test/*_*_*/reg_defines_${NF_PROJECT_NAME}.pyc
