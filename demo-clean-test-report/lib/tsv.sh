#!/usr/bin/env bash
# TSV helpers for the host: read and validate (writing lives in
# container/tsv_write.sh, which is sourced here so host and container share the
# columns and the escaping; see that file for the format rules).
# Reading splits manually: `IFS=$'\t' read` treats tab as whitespace and would
# collapse consecutive empty fields.

# shellcheck source=container/tsv_write.sh
source "$(dirname "${BASH_SOURCE[0]}")/../container/tsv_write.sh"

# tsv_unescape <escaped value>  -> value in REPLY
tsv_unescape() {
    local bs=$'\\' s=$1 out="" c
    while [[ $s == *"$bs"* ]]; do
        out+=${s%%"$bs"*}
        s=${s#*"$bs"}
        c=${s:0:1}
        s=${s:1}
        case $c in
            t) out+=$'\t' ;;
            n) out+=$'\n' ;;
            r) out+=$'\r' ;;
            "$bs") out+=$bs ;;
            *) out+="$bs$c" ;;
        esac
    done
    REPLY=$out$s
}

# tsv_split <escaped line>  -> unescaped fields in TSV_FIELDS
tsv_split() {
    local rest=$1 f
    TSV_FIELDS=()
    while :; do
        if [[ $rest == *$'\t'* ]]; then
            f=${rest%%$'\t'*}
            rest=${rest#*$'\t'}
        else
            f=$rest
            rest=""
            tsv_unescape "$f"; TSV_FIELDS+=("$REPLY")
            break
        fi
        tsv_unescape "$f"; TSV_FIELDS+=("$REPLY")
    done
}

# tsv_read <file>
# Validates header, field counts, line endings and final newline.
# On success TSV_LINES holds the data records (still escaped; use tsv_split).
# On failure returns 1 and sets TSV_ERROR.
tsv_read() {
    local file=$1 line n=${#TSV_COLUMNS[@]} header last_byte lineno=0 tabs tabs_found
    local IFS=$'\t'
    TSV_LINES=(); TSV_ERROR=""
    header="${TSV_COLUMNS[*]}"

    if [[ ! -f $file ]]; then TSV_ERROR="missing file"; return 1; fi
    if [[ ! -r $file ]]; then TSV_ERROR="unreadable file"; return 1; fi
    if [[ ! -s $file ]]; then TSV_ERROR="empty file"; return 1; fi
    if ! last_byte=$(tail -c1 "$file"); then TSV_ERROR="failed to read last byte"; return 1; fi
    if [[ -n $last_byte ]]; then TSV_ERROR="no newline at end of file"; return 1; fi

    while IFS= read -r line; do
        lineno=$((lineno + 1))
        if [[ $line == *$'\r'* ]]; then TSV_ERROR="line $lineno: CR found (expected LF endings)"; return 1; fi
        if (( lineno == 1 )); then
            if [[ $line != "$header" ]]; then TSV_ERROR="unexpected header"; return 1; fi
            continue
        fi
        tabs=${line//[!$'\t']/}
        tabs_found=${#tabs}
        if (( tabs_found != n - 1 )); then
            # shellcheck disable=SC2034  # TSV_ERROR is the caller-visible error output
            TSV_ERROR="line $lineno: expected $n fields, got $((tabs_found + 1))"
            return 1
        fi
        TSV_LINES+=("$line")
    done < "$file"
    return 0
}
