#
# Copyright (c) 2021 University of Cambridge
# All rights reserved.
#
# This software was developed by the University of Cambridge Computer
# Laboratory under EPSRC EARL Project EP/P025374/1 alongside support 
# from Xilinx Inc.
#
# @NETFPGA_LICENSE_HEADER_START@

# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#  http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# @NETFPGA_LICENSE_HEADER_END@
#
### User defined
export NFPLUS_FOLDER=${HOME}/NetFPGA-PLUS
# Pass a project name for scripts, or choose interactively when sourcing.
if [ -n "${1:-}" ]; then
    NF_PROJECT_NAME="$1"
elif [ -t 0 ]; then
    _nf_projects=()
    for _nf_project in "$NFPLUS_FOLDER"/hw/projects/*; do
        [ -f "$_nf_project/hw/Makefile" ] && _nf_projects+=("${_nf_project##*/}")
    done
    echo "Select a project:"
    select NF_PROJECT_NAME in "${_nf_projects[@]}"; do
        [ -n "$NF_PROJECT_NAME" ] && break
    done
    unset _nf_projects _nf_project
fi
export NF_PROJECT_NAME
export PYTHON_BNRY=/home/lf540/NetFPGA-PLUS/.venv/bin/python3

### Don't change
export VERSION=2023.2
export PROJECTS=${NFPLUS_FOLDER}/projects
export CONTRIB_PROJECTS=${NFPLUS_FOLDER}/contrib-projects
export NF_DESIGN_DIR=${NFPLUS_FOLDER}/hw/projects/${NF_PROJECT_NAME}
export NF_WORK_DIR=/tmp/${USER}
export PYTHONPATH=.:${NFPLUS_FOLDER}/tools/scripts/:${NF_DESIGN_DIR}/lib/Python:${NFPLUS_FOLDER}/tools/scripts/NFTest
export DRIVER_FOLDER=${NFPLUS_FOLDER}/lib/sw/std/driver/${DRIVER_NAME}
export APPS_FOLDER=${NFPLUS_FOLDER}/lib/sw/std/apps/${DRIVER_NAME}


# Check sequence
if [ ! -d ${NFPLUS_FOLDER} ] ; then
	echo "Error: ${NFPLUS_FOLDER} is not found."
	return -1
fi

if [ ! -d ${NF_DESIGN_DIR} ] ; then
	echo "Error: ${NF_PROJECT_NAME} cannot be found."
	return -1
fi

echo "[ok]    All parameters has been checked."

vivado_version=`echo $XILINX_VIVADO | awk -F "/" 'NF>1{print $NF}'`
if [ -z ${vivado_version} ]; then
	echo "Error: please source vivado scripts. e.g.) /tools/Xilinx/Vivado/2019.2/settings64.sh"
	return -1
fi
if [ ${VERSION} != ${vivado_version} -a \
     ${VERSION}* != ${vivado_version} ] ; then
	echo "Error: you don't have proper Vivado version (${VERSION})."
	return -1
fi

if [ -z "${BOARD_NAME:-}" ]; then
    source "$NFPLUS_FOLDER/tools/board_settings.sh" || return 1
fi

source $NFPLUS_FOLDER/.venv/bin/activate

echo "[ok]    Vivado Version (${VERSION}) has been checked."
echo "     NFPLUS_FOLDER  :   ${NFPLUS_FOLDER}"
echo "     BOARD_NAME     :   ${BOARD_NAME}"
echo "     NF_PROJECT_NAME:   ${NF_PROJECT_NAME}"

echo "Done..."
