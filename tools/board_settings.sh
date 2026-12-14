# Source once to configure the board; settings.sh reuses these exports.
BOARD_NAME=${BOARD_NAME:-au280}
case "$BOARD_NAME" in
    au280) DEVICE=xcu280-fsvh2892-2L-e ;;
    au250) DEVICE=xcu250-figd2104-2L-e ;;
    au200) DEVICE=xcu200-fsgd2104-2-e ;;
    au50) DEVICE=xcu50-fsvh2104-2-e ;;
    vcu1525) DEVICE=xcvu9p-fsgd2104-2L-e ;;
    *) echo "Error: unsupported board $BOARD_NAME (au280, au250, au200, au50, vcu1525)."; return 1 ;;
esac
BOARD=$(echo "puts [get_board_parts -quiet -latest_file_version \"*:${BOARD_NAME}:*\"]" | vivado -nolog -nojournal -mode tcl | grep xilinx) || {
    unset BOARD_NAME
    return 1
}
export BOARD_NAME BOARD DEVICE
export BOARD_FILE_PATH="$NFPLUS_FOLDER/hw/lib/xilinx/xilinx_shell_v1_0_0/open-nic-shell/board_files"
