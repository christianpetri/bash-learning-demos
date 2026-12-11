#!/usr/bin/env bash
# TSV writer. This is the only TSV code the container needs: docker cp it into
# the container together with run_testcases.sh and source it. The host reads and
# validates the result with lib/tsv.sh, which sources this file so the columns
# and the escaping are defined in exactly one place.
#
# Rules (IANA text/tab-separated-values plus common practice):
#   - first line is a header with the column names; columns are defined once in TSV_COLUMNS
#   - every record has exactly the same number of fields (checked on write)
#   - fields are separated by a single TAB; no quoting
#   - tab, newline, CR and backslash inside a field are escaped as \t \n \r \\ (lossless)
#   - empty string is the only "null"; empty fields (also trailing) keep their TAB
#   - LF line endings, UTF-8, no BOM, file ends with a newline
#   - write to a temp file and mv it, so readers never see a partial file

TSV_COLUMNS=(version test status artifact)

# tsv_escape <value>  -> escaped value in REPLY
tsv_escape() {
    local bs=$'\\' s=$1
    s=${s//"$bs"/"$bs$bs"}
    s=${s//$'\t'/"${bs}t"}
    s=${s//$'\n'/"${bs}n"}
    s=${s//$'\r'/"${bs}r"}
    REPLY=$s
}

# tsv_header  -> prints the header line
tsv_header() {
    local IFS=$'\t'
    printf '%s\n' "${TSV_COLUMNS[*]}"
}

# tsv_row <field>...  -> prints one escaped record; exactly one argument per column
tsv_row() {
    if (( $# != ${#TSV_COLUMNS[@]} )); then
        echo "tsv_row: expected ${#TSV_COLUMNS[@]} fields, got $#" >&2
        return 1
    fi
    local line="" f first=1
    for f in "$@"; do
        tsv_escape "$f"
        if (( first )); then line=$REPLY; first=0; else line+=$'\t'$REPLY; fi
    done
    printf '%s\n' "$line"
}
