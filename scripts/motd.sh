#!/bin/sh
# ========================================================
# ASCII MOTD with colors for Embedded Linux / TV consoles
# BusyBox-safe
# ========================================================

clear

BAR_WIDTH=20

# --- Colors ---
RED="\033[31m"
YELLOW="\033[33m"
GREEN="\033[32m"
BLUE="\033[34m"
CYAN="\033[36m"
MAGENTA="\033[35m"
WHITE="\033[37m"
BOLD="\033[1m"
DIM="\033[2m"
RESET="\033[0m"

# Color scheme
HEADER_COLOR="${BOLD}${CYAN}"      # Headers and labels
VALUE_COLOR="${BOLD}${WHITE}"      # Values (bright white)
SEPARATOR_COLOR="${BOLD}${YELLOW}" # Separators (bright yellow)
LABEL_COLOR="${BOLD}${CYAN}"       # Field labels

bar() {
    perc=$1
    [ "$perc" -gt 100 ] && perc=100  # Limit to 100%
    filled=$(( perc * BAR_WIDTH / 100 ))
    [ "$filled" -gt "$BAR_WIDTH" ] && filled=$BAR_WIDTH  # Safety limit
    empty=$(( BAR_WIDTH - filled ))
    [ "$empty" -lt 0 ] && empty=0  # Safety limit
    printf '%0.s#' $(seq 1 $filled 2>/dev/null)
    printf '%0.s-' $(seq 1 $empty 2>/dev/null)
}

color_by_percentage() {
    if [ "$1" -ge 90 ]; then
        echo "${BOLD}${RED}"      # Bright red for high usage
    elif [ "$1" -ge 70 ]; then
        echo "${BOLD}${YELLOW}"   # Bright yellow for medium usage
    else
        echo "${BOLD}${GREEN}"    # Bright green for low usage
    fi
}

# Calculate CPU usage per core using /proc/stat
get_cpu_usage_per_core() {
    # First snapshot
    grep '^cpu[0-9]' /proc/stat > /tmp/cpu_stat1.$$ 2>/dev/null || return 1
    sleep 0.2  # Small delay for calculation
    # Second snapshot
    grep '^cpu[0-9]' /proc/stat > /tmp/cpu_stat2.$$ 2>/dev/null || return 1

    core=0
    while [ $core -lt $CPU_CORES ]; do
        # Get stats for this core from both snapshots
        line1=$(grep "^cpu${core} " /tmp/cpu_stat1.$$)
        line2=$(grep "^cpu${core} " /tmp/cpu_stat2.$$)

        if [ -n "$line1" ] && [ -n "$line2" ]; then
            # Extract values: user nice system idle iowait irq softirq steal
            set -- $line1
            u1=$2; n1=$3; s1=$4; i1=$5; io1=$6; irq1=$7; sirq1=$8; st1=$9

            set -- $line2
            u2=$2; n2=$3; s2=$4; i2=$5; io2=$6; irq2=$7; sirq2=$8; st2=$9

            # Calculate used and total time
            used1=$((u1 + n1 + s1 + irq1 + sirq1 + st1))
            total1=$((u1 + n1 + s1 + i1 + io1 + irq1 + sirq1 + st1))

            used2=$((u2 + n2 + s2 + irq2 + sirq2 + st2))
            total2=$((u2 + n2 + s2 + i2 + io2 + irq2 + sirq2 + st2))

            # Calculate percentage
            used_diff=$((used2 - used1))
            total_diff=$((total2 - total1))

            if [ $total_diff -gt 0 ]; then
                perc=$((used_diff * 100 / total_diff))
                [ "$perc" -gt 100 ] && perc=100
                echo "$perc"
            else
                echo "0"
            fi
        else
            echo "0"
        fi
        core=$((core + 1))
    done

    rm -f /tmp/cpu_stat1.$$ /tmp/cpu_stat2.$$ 2>/dev/null
}
HOSTNAME=$(hostname)
KERNEL=$(uname -r)
OS=$(cat /etc/os-release 2>/dev/null | grep "^PRETTY_NAME" | cut -d= -f2 | tr -d '"')
ARCH=$(uname -m)
UPTIME=$(uptime -p)
SYSINFO=$(luna-send -n 1 -f luna://com.webos.service.tv.systemproperty/getSystemInfo '{"keys":["modelName","firmwareVersion","serialNumber"]}')
MODEL=$(echo "$SYSINFO" | sed -n 's/.*"modelName"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
FIRMWARE=$(echo "$SYSINFO" | sed -n 's/.*"firmwareVersion"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
SERIAL=$(echo "$SYSINFO" | sed -n 's/.*"serialNumber"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')

CPU_CORES=$(grep -c '^processor' /proc/cpuinfo)
CPU_LOAD=$(awk '{print $1}' /proc/loadavg)
# Calculate load average as percentage per core (load / cores * 100)
CPU_LOAD_PERC=$(awk -v l="$CPU_LOAD" -v c="$CPU_CORES" 'BEGIN{perc=(l/c)*100; printf "%.1f", (perc>100)?100:perc}')
CPU_LOAD_AVG=$(awk -v l="$CPU_LOAD" -v c="$CPU_CORES" 'BEGIN{avg=l/c; printf "%.2f", avg}')

# Get per-core CPU usage
CPU_USAGE_PER_CORE=$(get_cpu_usage_per_core)

MEM_TOTAL=$(awk '/MemTotal/ {printf "%.0f", $2/1024}' /proc/meminfo)
MEM_FREE=$(awk '/MemFree/ {printf "%.0f", $2/1024}' /proc/meminfo)
MEM_USED=$((MEM_TOTAL - MEM_FREE))
MEM_PERC=$((MEM_USED * 100 / MEM_TOTAL))

DISK_INFO=$(df -h | awk 'NR>1 {if($6=="/" || $1 ~ /mmcblk/) {if(!seen[$1]++) print $1,$3,$2,$5}}' | sort | grep -v "/dev/root")

IP_ADDR=$(ip -4 addr show scope global | grep inet | awk '{print $2}' | paste -s -d ", ")

# --- Output ---
echo -e "${SEPARATOR_COLOR}==================================================${RESET}"
echo -e "${HEADER_COLOR}Model:${RESET}        ${VALUE_COLOR}${MODEL}${RESET}"
echo -e "${HEADER_COLOR}Firmware:${RESET}     ${VALUE_COLOR}${FIRMWARE}${RESET}"
echo -e "${HEADER_COLOR}SerialNumber:${RESET} ${VALUE_COLOR}${SERIAL}${RESET}"
echo -e "${HEADER_COLOR}Device:${RESET}       ${VALUE_COLOR}$HOSTNAME${RESET}"
echo -e "${LABEL_COLOR}OS:${RESET}           ${VALUE_COLOR}$OS${RESET}"
echo -e "${LABEL_COLOR}Kernel:${RESET}       ${VALUE_COLOR}$KERNEL${RESET}"
echo -e "${LABEL_COLOR}Architecture:${RESET} ${VALUE_COLOR}$ARCH${RESET}"
echo -e "${LABEL_COLOR}Uptime:${RESET}       ${VALUE_COLOR}$UPTIME${RESET}"
echo -e "${SEPARATOR_COLOR}--------------------------------------------------${RESET}"

CPU_LOAD_PERC_INT=$(echo "$CPU_LOAD_PERC" | awk '{printf "%d", $1}')
CPU_BAR=$(bar $CPU_LOAD_PERC_INT)
CPU_COLOR=$(color_by_percentage $CPU_LOAD_PERC_INT)
echo -e "${LABEL_COLOR}CPU:${RESET}          ${VALUE_COLOR}$CPU_CORES cores${RESET}"
echo -e "${LABEL_COLOR}Load avg:${RESET}     [${CPU_COLOR}$CPU_BAR${RESET}] ${VALUE_COLOR}$CPU_LOAD_AVG${RESET} ${YELLOW}($CPU_LOAD / $CPU_CORES cores)${RESET}"

# Show per-core usage
if [ -n "$CPU_USAGE_PER_CORE" ]; then
    core=0
    for perc in $CPU_USAGE_PER_CORE; do
        CORE_BAR=$(bar $perc)
        CORE_COLOR=$(color_by_percentage $perc)
        echo -e "${LABEL_COLOR}CPU${core}:${RESET}         [${CORE_COLOR}$CORE_BAR${RESET}] ${VALUE_COLOR}$perc%${RESET}"
        core=$((core + 1))
    done
fi

MEM_BAR=$(bar $MEM_PERC)
MEM_COLOR=$(color_by_percentage $MEM_PERC)
echo -e "${LABEL_COLOR}Memory:${RESET}       [${MEM_COLOR}$MEM_BAR${RESET}] ${VALUE_COLOR}$MEM_USED / $MEM_TOTAL MB${RESET} ${MEM_COLOR}($MEM_PERC%)${RESET}"

echo -e "${SEPARATOR_COLOR}--------------------------------------------------${RESET}"
echo -e "${LABEL_COLOR}Disk usage:${RESET}"
echo "$DISK_INFO" | while read fs used total perc; do
    PERC_NUM=$(echo $perc | tr -d '%')
    COLOR=$(color_by_percentage $PERC_NUM)
    BAR=$(bar $PERC_NUM)
    echo -e "  ${VALUE_COLOR}$fs:${RESET} [${COLOR}$BAR${RESET}] ${COLOR}$perc${RESET} ${CYAN}($used / $total)${RESET}"
done

echo -e "${SEPARATOR_COLOR}--------------------------------------------------${RESET}"
echo -e "${LABEL_COLOR}IP Address:${RESET}   ${VALUE_COLOR}$IP_ADDR${RESET}"
echo -e "${SEPARATOR_COLOR}==================================================${RESET}"
