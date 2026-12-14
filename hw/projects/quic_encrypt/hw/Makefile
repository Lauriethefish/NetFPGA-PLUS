# This file also runs when nf_test.py copies it into the project's test directory.
PROJ := quic_encrypt
PROJECT_KIND := ip
PROJECT_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
SIM_PARAMETERS := 1
CHECK_SINGLE_STREAM := 1
include $(NFPLUS_FOLDER)/tools/make/project.mk
