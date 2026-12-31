#!/usr/bin/env bash
# SWE4303 Computing Infrastructure - Assessment 2
# Student ID: 38107
# Electronics repair and support company
#
# Purpose: Check the storage and expected support records of an IT workstation.
# The script does not modify or read the contents of business records.
#
# Usage: bash SWE4303_System_Monitor_38107.sh [support_directory]
# Without an argument, it checks $HOME/electronics_support.
# Optional environment variable: MONITOR_LOG_DIR (location of log reports).
# Exit codes: 0 = checks passed, 1 = warnings, 2 = script/setup error.
#
# Example cron entry (replace the paths with real absolute paths):
# 0 9 * * * /bin/bash /home/student/SWE4303_System_Monitor_38107.sh /home/student/electronics_support
#
# No live cron job is installed by this script.

set -u
umask 077

if [[ ${1-} == "--help" || ${1-} == "-h" ]]; then
    printf '%s\n' 'Usage: bash SWE4303_System_Monitor_38107.sh [support_directory]' \
        'Expected directories: repair_records, support_tickets, backups' \
        'Expected file: inventory.csv (readable regular file)' \
        'Default support directory: $HOME/electronics_support' \
        'Set MONITOR_LOG_DIR to change the log directory.' \
        'Exit codes: 0 = passed, 1 = warnings, 2 = setup error.'
    exit 0
fi
if (( $# > 1 )); then
    printf 'Error: provide at most one support directory.\n' >&2
    exit 2
fi

# Variables and configuration.
SUPPORT_DIR="${1:-$HOME/electronics_support}"
LOG_DIR="${MONITOR_LOG_DIR:-$HOME/.local/state/swe4303-monitor}"
DISK_WARNING=90
WARNING_COUNT=0
PASS_COUNT=0
EXPECTED_DIRS=("repair_records" "support_tickets" "backups")
EXPECTED_FILES=("inventory.csv")

# Create only the log location, never the files being monitored.
if ! mkdir -p -- "$LOG_DIR"; then
    printf 'Error: cannot create log directory: %s\n' "$LOG_DIR" >&2
    exit 2
fi
RUN_TIME=$(date '+%Y%m%d_%H%M%S') || exit 2
LOG_FILE=$(mktemp "$LOG_DIR/health_${RUN_TIME}_XXXXXX.log") || exit 2

# Functions: log messages, record results and perform checks.
log_message() {
    local level="$1"
    local message="$2"
    local timestamp line
    timestamp=$(date '+%Y-%m-%d %H:%M:%S %z') || exit 2
    printf -v line '[%s] %-5s %s' "$timestamp" "$level" "$message"
    if ! printf '%s\n' "$line" >> "$LOG_FILE"; then
        printf 'Error: cannot write log file.\n' >&2
        exit 2
    fi
    printf '%s\n' "$line"
}

record_pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    log_message "PASS" "$1"
}

record_warning() {
    WARNING_COUNT=$((WARNING_COUNT + 1))
    log_message "WARN" "$1"
}

check_disk() {
    local target="$1"
    local output usage
    if ! output=$(LC_ALL=C df -P -- "$target" 2>&1); then
        record_warning "Unable to check disk usage for $target: $output"
        return
    fi
    usage=$(awk 'NR == 2 {gsub(/%/, "", $5); print $5}' <<< "$output")
    if [[ ! $usage =~ ^[0-9]+$ ]]; then
        record_warning "Disk usage could not be interpreted for $target."
    elif (( usage >= DISK_WARNING )); then
        record_warning "Disk usage is ${usage}% on the monitored filesystem (threshold: ${DISK_WARNING}%)."
    else
        record_pass "Disk usage is ${usage}% on the monitored filesystem (threshold: ${DISK_WARNING}%)."
    fi
}

check_directory() {
    local path="$1"
    if [[ -d "$path" && -r "$path" && -x "$path" ]]; then
        record_pass "Directory is available: $path"
    else
        record_warning "Directory missing or inaccessible: $path"
    fi
}

check_file() {
    local path="$1"
    if [[ -f "$path" && -r "$path" ]]; then
        record_pass "File exists and is readable: $path"
    else
        record_warning "File missing or unreadable: $path"
    fi
}

# Main execution.
log_message "INFO" "Electronics Repair and Support - system health check"
log_message "INFO" "Support directory: $SUPPORT_DIR"
log_message "INFO" "Host: $(hostname) | User: $(id -un)"
log_message "INFO" "Log report: $LOG_FILE"

# Check the relevant filesystem; if the support directory is absent,
# use HOME for the storage check and report the missing directory.
if [[ -d "$SUPPORT_DIR" ]]; then
    record_pass "Support workspace exists: $SUPPORT_DIR"
    check_disk "$SUPPORT_DIR"
else
    record_warning "Support workspace does not exist: $SUPPORT_DIR"
    log_message "INFO" "Checking the home filesystem instead."
    check_disk "$HOME"
fi

# Loops check each expected business directory and file.
for directory in "${EXPECTED_DIRS[@]}"; do
    check_directory "$SUPPORT_DIR/$directory"
done
for file in "${EXPECTED_FILES[@]}"; do
    check_file "$SUPPORT_DIR/$file"
done

# Summarise results and return a meaningful status for repeatable automation.
log_message "INFO" "Summary: $PASS_COUNT passed; $WARNING_COUNT warnings."
if (( WARNING_COUNT > 0 )); then
    log_message "WARN" "Overall result: ATTENTION REQUIRED (exit 1)."
    exit 1
else
    log_message "INFO" "Overall result: HEALTHY (exit 0)."
    exit 0
fi
