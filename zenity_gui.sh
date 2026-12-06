#!/usr/bin/env bash
# Zenity GUI for the Bash DBMS.
# Reuses Validation/validate and the same .meta/.data file format as the CLI version.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_ROOT="$SCRIPT_DIR/databases"

if [ ! -f "$SCRIPT_DIR/Validation/validate" ]; then
    echo "Missing file: $SCRIPT_DIR/Validation/validate" >&2
    exit 1
fi
source "$SCRIPT_DIR/Validation/validate"

command -v zenity >/dev/null || { echo "zenity is not installed. Run: sudo dnf install zenity"; exit 1; }

mkdir -p "$DB_ROOT" || { echo "Cannot create $DB_ROOT" >&2; exit 1; }
cd "$DB_ROOT" || exit 1

TITLE="Bash DBMS"
selectedDb=""
NAME_OUT=""
ROW_OUT=""
VALUE_OUT=""
ROW_NEW=""
EDIT_IDX=-1
TABLE=""; META=""; DATA=""
PK_INDEX=-1
declare -a DBS=() TABLES=() COLS=() TYPES=() PKS=() ROWS=()

z_err()   { zenity --error    --no-markup --title="$TITLE" --width=380 --text="$1"; }
z_info()  { zenity --info     --no-markup --title="$TITLE" --width=380 --text="$1"; }
z_yesno() { zenity --question --no-markup --title="$TITLE" --width=380 --text="$1"; }
z_ask()   { zenity --entry    --title="$TITLE" --width=380 --text="$1" --entry-text="${2:-}"; }

# pick "text" item1 item2 ...  -> prints the chosen item, returns 1 on cancel
pick() {
    local text="$1" out h
    shift
    h=$(( 160 + $# * 30 ))
    (( h > 450 )) && h=450
    out=$(zenity --list --title="$TITLE" --text="$text" --column="Choose" \
          --hide-header --width=380 --height="$h" "$@") || return 1
    [ -n "$out" ] || return 1
    printf '%s\n' "$out"
}

# ask_name "prompt" -> sets NAME_OUT, loops until the name is valid, returns 1 on cancel
ask_name() {
    local v code
    while true; do
        v=$(z_ask "$1") || return 1
        valid_name "$v"
        code=$?
        if [ $code -eq 0 ]; then
            NAME_OUT="$v"
            return 0
        fi
        z_err "$(name_error "$code" "$v")"
    done
}

join_by() { local IFS=:; printf '%s' "$*"; }

list_dbs() {
    DBS=()
    local d
    for d in "$DB_ROOT"/*/; do
        if [ -d "$d" ]; then
            d="${d%/}"
            DBS+=("${d##*/}")
        fi
    done
}

list_tables() {
    TABLES=()
    local f
    for f in "$DB_ROOT/$selectedDb"/*.meta; do
        if [ -e "$f" ]; then
            f="${f##*/}"
            TABLES+=("${f%.meta}")
        fi
    done
}

# pick_table "text" -> sets TABLE, META, DATA
pick_table() {
    list_tables
    if [ ${#TABLES[@]} -eq 0 ]; then
        z_info "There are no tables yet. Choose Create Table to make one."
        return 1
    fi
    TABLE=$(pick "$1" "${TABLES[@]}") || return 1
    META="$DB_ROOT/$selectedDb/$TABLE.meta"
    DATA="$DB_ROOT/$selectedDb/$TABLE.data"
    if [ ! -s "$META" ]; then
        z_err "Table '$TABLE' does not exist or is damaged."
        return 1
    fi
    if [ ! -f "$DATA" ] && ! : > "$DATA" 2>/dev/null; then
        z_err "Table '$TABLE' has no data file and it cannot be created."
        return 1
    fi
    return 0
}

load_meta() {
    COLS=(); TYPES=(); PKS=(); PK_INDEX=-1
    local n t p
    while IFS=: read -r n t p || [ -n "$n" ]; do
        [ -z "$n" ] && continue
        COLS+=("$n"); TYPES+=("$t"); PKS+=("$p")
        if [ "$p" = "yes" ]; then
            PK_INDEX=$(( ${#COLS[@]} - 1 ))
        fi
    done < "$META"
    [ ${#COLS[@]} -gt 0 ]
}

load_rows() {
    ROWS=()
    local r
    while IFS= read -r r || [ -n "$r" ]; do
        [ -z "$r" ] && continue
        ROWS+=("$r")
    done < "$DATA"
}

write_rows() {
    local tmp r
    tmp=$(mktemp "$DATA.XXXXXX") || { z_err "Cannot create a temporary file."; return 1; }
    for r in "$@"; do
        printf '%s\n' "$r" >> "$tmp"
    done
    chmod 644 "$tmp" 2>/dev/null
    if ! mv -- "$tmp" "$DATA"; then
        rm -f -- "$tmp"
        z_err "Cannot save changes."
        return 1
    fi
}

# rows on stdin (colon separated) -> shown in a table window
# show_table "title" col1 col2 ...
show_table() {
    local title="$1" c row n
    shift
    local ncol=$#
    local -a args=() items=() f=()
    for c in "$@"; do
        args+=(--column="$c")
    done
    while IFS= read -r row || [ -n "$row" ]; do
        [ -z "$row" ] && continue
        IFS=: read -ra f <<< "$row"
        # pad / trim so every row has exactly one cell per column
        for ((n=0; n<ncol; n++)); do
            items+=("${f[n]:-}")
        done
    done
    if [ ${#items[@]} -eq 0 ]; then
        z_info "No records found."
        return
    fi
    zenity --list --title="$title" --width=700 --height=450 --ok-label="Close" "${args[@]}" -- "${items[@]}" >/dev/null
}

# lets the user click a row from ROWS -> sets ROW_OUT (colon separated)
pick_row() {
    local text="$1" c row out n
    local ncol=${#COLS[@]}
    local -a args=() items=() f=()
    for c in "${COLS[@]}"; do
        args+=(--column="$c")
    done
    for row in "${ROWS[@]}"; do
        IFS=: read -ra f <<< "$row"
        for ((n=0; n<ncol; n++)); do
            items+=("${f[n]:-}")
        done
    done
    out=$(zenity --list --title="$TITLE" --text="$text" --width=700 --height=450 \
          --print-column=ALL --separator=":" "${args[@]}" -- "${items[@]}") || return 1
    [ -n "$out" ] || return 1
    ROW_OUT="$out"
}

# ---------------------------------------------------------------- value helpers

_pk_free_file() { validate_pk "$DATA" $(( $2 + 1 )) "$1"; }

_pk_free_rows() {
    local k
    local -a f=()
    for ((k=0; k<${#ROWS[@]}; k++)); do
        [ $k -eq $EDIT_IDX ] && continue
        IFS=: read -ra f <<< "${ROWS[k]}"
        if [ -n "${f[$2]:-}" ] && [ "${f[$2],,}" = "${1,,}" ]; then
            return 1
        fi
    done
    return 0
}

# ask_value column_index "label" [initial_text] [uniqueness_checker]
# loops until the value is valid for the column, sets VALUE_OUT, returns 1 on cancel
ask_value() {
    local i="$1" label="$2" initial="${3:-}" checker="${4:-}" v code pk="no"
    [ "$i" -eq "$PK_INDEX" ] && pk="yes"
    while true; do
        v=$(z_ask "$label" "$initial") || return 1

        validate_value "${TYPES[i]}" "$v" "$pk"
        code=$?
        if [ $code -ne 0 ]; then
            z_err "$(value_error "$code" "${COLS[i]}" "${TYPES[i]}")"
            initial="$v"
            continue
        fi

        v=$(normalize_value "${TYPES[i]}" "$v")

        if [ "$pk" = "yes" ] && [ -n "$checker" ] && ! "$checker" "$v" "$i"; then
            z_err "'$v' already exists in primary key column '${COLS[i]}'. Primary key values must be unique (not case-sensitive)."
            initial="$v"
            continue
        fi

        VALUE_OUT="$v"
        return 0
    done
}

# ---------------------------------------------------------------- databases

create_db() {
    local real
    while true; do
        ask_name "Database name:" || return
        if real=$(resolve_db "$NAME_OUT"); then
            z_err "A database named '$real' already exists (names are not case-sensitive, so '$NAME_OUT' is the same). Please choose another name."
            continue
        fi
        break
    done
    if mkdir -- "$DB_ROOT/$NAME_OUT" 2>/dev/null; then
        z_info "Database '$NAME_OUT' was created successfully."
    else
        z_err "Could not create database '$NAME_OUT'. Check the folder permissions."
    fi
}

show_dbs() {
    list_dbs
    if [ ${#DBS[@]} -eq 0 ]; then
        z_info "There are no databases yet. Choose Create Database to make one."
        return
    fi
    z_info "Existing databases:"$'\n\n'"$(printf '%s\n' "${DBS[@]}")"
}

connect_db() {
    local sel
    list_dbs
    if [ ${#DBS[@]} -eq 0 ]; then
        z_info "There are no databases yet. Choose Create Database to make one."
        return
    fi
    sel=$(pick "Select a database:" "${DBS[@]}") || return
    if [ ! -d "$DB_ROOT/$sel" ]; then
        z_err "Database '$sel' does not exist."
        return
    fi
    selectedDb="$sel"
    table_menu
    selectedDb=""
}

drop_db() {
    local sel
    list_dbs
    if [ ${#DBS[@]} -eq 0 ]; then
        z_info "There are no databases yet."
        return
    fi
    sel=$(pick "Select a database to drop:" "${DBS[@]}") || return
    if z_yesno "Are you sure you want to delete '$sel' and all its tables?"; then
        if rm -r -- "$DB_ROOT/$sel"; then
            z_info "Database '$sel' was dropped successfully."
        else
            z_err "Could not drop database '$sel'. Check the folder permissions."
        fi
    else
        z_info "Drop cancelled. Database '$sel' was not deleted."
    fi
}

# ---------------------------------------------------------------- tables

create_table() {
    local name real count i k cname ctype dup pk_set=no pk_flag meta="" tmp
    local -a seen=()

    while true; do
        ask_name "Table name:" || return
        name="$NAME_OUT"
        if real=$(resolve_table "$name" .meta) || real=$(resolve_table "$name" .data); then
            z_err "Table '$real' already exists in '$selectedDb' (names are not case-sensitive). Please choose another name."
            continue
        fi
        break
    done

    while true; do
        count=$(z_ask "Number of columns (1-$MAX_COLUMNS):") || return
        valid_column_count "$count" && break
        z_err "$(count_error "$count")"
    done

    for ((i=1; i<=count; i++)); do
        while true; do
            ask_name "Column $i name:" || return
            cname="$NAME_OUT"
            dup=no
            for k in "${seen[@]}"; do
                [ "${k,,}" = "${cname,,}" ] && dup=yes
            done
            if [ "$dup" = yes ]; then
                z_err "Column '$cname' already exists in '$name' (names are not case-sensitive). Choose a different name."
                continue
            fi
            break
        done

        ctype=$(pick "Datatype of column '$cname':" int string) || return

        pk_flag=no
        if [ "$pk_set" = no ] && z_yesno "Set '$cname' as Primary Key? (optional, only one column can be)"; then
            pk_flag=yes
            pk_set=yes
        fi
        seen+=("$cname")
        meta+="$cname:$ctype:$pk_flag"$'\n'
    done

    if [ ! -d "$DB_ROOT/$selectedDb" ]; then
        z_err "Database '$selectedDb' no longer exists."
        return
    fi

    tmp=$(mktemp "$DB_ROOT/$selectedDb/.tmp.XXXXXX") || { z_err "Cannot create files in '$selectedDb'. Check the folder permissions."; return; }
    if printf '%s' "$meta" > "$tmp" && mv -- "$tmp" "$DB_ROOT/$selectedDb/$name.meta"; then
        if ! : > "$DB_ROOT/$selectedDb/$name.data"; then
            rm -f -- "$DB_ROOT/$selectedDb/$name.meta"
            z_err "Cannot create the data file. The table was not created."
            return
        fi
        chmod 644 "$DB_ROOT/$selectedDb/$name.meta" "$DB_ROOT/$selectedDb/$name.data" 2>/dev/null
    else
        rm -f -- "$tmp"
        z_err "Cannot save the table definition. The table was not created."
        return
    fi

    if [ "$pk_set" = no ]; then
        z_info "Table '$name' created successfully in '$selectedDb'."$'\n\n'"Note: it has no Primary Key (optional)."
    else
        z_info "Table '$name' created successfully in '$selectedDb'."
    fi
}

show_tables() {
    list_tables
    if [ ${#TABLES[@]} -eq 0 ]; then
        z_info "There are no tables yet. Choose Create Table to make one."
        return
    fi
    z_info "Existing tables:"$'\n\n'"$(printf '%s\n' "${TABLES[@]}")"
}

# read_new_row -> sets ROW_NEW; returns 1 if the user cancels
read_new_row() {
    local i label
    ROW_NEW=""
    for ((i=0; i<${#COLS[@]}; i++)); do
        label="${COLS[i]} (${TYPES[i]})"
        if [ $i -eq $PK_INDEX ]; then
            label+=" [Primary Key]"
        else
            label+=" [type NULL for no value]"
        fi
        ask_value "$i" "Enter $label:" "" _pk_free_file || return 1
        ROW_NEW+="${ROW_NEW:+:}$VALUE_OUT"
    done
}

insert_row() {
    local added=0
    pick_table "Insert into which table?" || return
    if ! load_meta; then
        z_err "Table '$TABLE' is damaged (no columns)."
        return
    fi

    while true; do
        if read_new_row; then
            if append_row "$DATA" "$ROW_NEW"; then
                added=$((added + 1))
            else
                z_err "Could not write to the table file."
                break
            fi
        else
            z_info "Row cancelled."
            break
        fi
        z_yesno "Row inserted successfully into '$TABLE'."$'\n\n'"Insert another row?" || break
    done

    z_info "$added row(s) inserted into '$TABLE'."
}

select_rows() {
    pick_table "Select from which table?" || return
    if ! load_meta; then
        z_err "Table '$TABLE' is damaged (no columns)."
        return
    fi
    local mode idx col matches

    while true; do
        mode=$(pick "What do you want to show?" "Whole table" "Row by Primary Key" "Specific column") || return

        case $mode in
            "Whole table")
                show_table "$TABLE" "${COLS[@]}" < "$DATA"
                return
                ;;
            "Row by Primary Key")
                if [ $PK_INDEX -lt 0 ]; then
                    z_err "Table '$TABLE' has no Primary Key. Choose another option."
                    continue
                fi
                ask_value "$PK_INDEX" "Enter ${COLS[PK_INDEX]} value:" || continue
                matches=$(VAL="$VALUE_OUT" awk -F: -v c=$((PK_INDEX+1)) \
                    'tolower($c) == tolower(ENVIRON["VAL"])' "$DATA")
                if [ -z "$matches" ]; then
                    z_info "No record found with ${COLS[PK_INDEX]} = $VALUE_OUT."
                    continue
                fi
                printf '%s\n' "$matches" | show_table "$TABLE" "${COLS[@]}"
                return
                ;;
            "Specific column")
                col=$(pick "Which column?" "${COLS[@]}") || continue
                for ((idx=0; idx<${#COLS[@]}; idx++)); do
                    [ "${COLS[idx]}" = "$col" ] && break
                done
                cut -d: -f$((idx+1)) "$DATA" | show_table "$TABLE" "$col"
                return
                ;;
        esac
    done
}

update_row() {
    pick_table "Update which table?" || return
    if ! load_meta; then
        z_err "Table '$TABLE' is damaged (no columns)."
        return
    fi
    load_rows
    if [ ${#ROWS[@]} -eq 0 ]; then
        z_info "No records available to update."
        return
    fi

    pick_row "Select the record to update:" || return

    local idx=-1 i j choice changed=0
    local -a cur=() items=()
    for ((i=0; i<${#ROWS[@]}; i++)); do
        if [ "${ROWS[i]}" = "$ROW_OUT" ]; then
            idx=$i
            break
        fi
    done
    if [ $idx -lt 0 ]; then
        z_err "Record not found."
        return
    fi

    IFS=: read -ra cur <<< "${ROWS[idx]}"
    if [ ${#cur[@]} -ne ${#COLS[@]} ]; then
        z_err "Record structure does not match the table definition (damaged data file)."
        return
    fi

    EDIT_IDX=$idx
    while true; do
        items=()
        for ((i=0; i<${#COLS[@]}; i++)); do
            items+=("${COLS[i]}" "${cur[i]}")
        done
        choice=$(zenity --list --title="$TITLE" --text="Pick a column to edit, or press Finish" \
                 --column="Column" --column="Value" --cancel-label="Finish" \
                 --width=450 --height=350 -- "${items[@]}") || break
        [ -n "$choice" ] || continue

        for ((j=0; j<${#COLS[@]}; j++)); do
            [ "${COLS[j]}" = "$choice" ] && break
        done

        ask_value "$j" "New value for ${COLS[j]} (${TYPES[j]}):" "${cur[j]}" _pk_free_rows || continue
        cur[j]="$VALUE_OUT"
        changed=1
    done
    EDIT_IDX=-1

    if [ $changed -eq 0 ]; then
        z_info "Nothing was changed."
        return
    fi

    if z_yesno "Updated record:"$'\n\n'"$(join_by "${cur[@]}")"$'\n\n'"Save changes?"; then
        ROWS[idx]="$(join_by "${cur[@]}")"
        write_rows "${ROWS[@]}" && z_info "Record updated successfully."
    else
        z_info "Update cancelled. No changes were saved."
    fi
}

delete_rows() {
    pick_table "Delete from which table?" || return
    if ! load_meta; then
        z_err "Table '$TABLE' is damaged (no columns)."
        return
    fi
    load_rows
    if [ ${#ROWS[@]} -eq 0 ]; then
        z_info "No records available to delete."
        return
    fi

    local mode j col r removed
    local -a keep=() gone=() f=()

    while true; do
        keep=(); gone=(); removed=0
        mode=$(pick "Delete method:" "Pick a record" "By column value" "All records") || return

        case $mode in
            "Pick a record")
                pick_row "Select the record to delete:" || continue
                for r in "${ROWS[@]}"; do
                    if [ $removed -eq 0 ] && [ "$r" = "$ROW_OUT" ]; then
                        gone+=("$r")
                        removed=1
                    else
                        keep+=("$r")
                    fi
                done
                ;;
            "By column value")
                col=$(pick "Which column?" "${COLS[@]}") || continue
                for ((j=0; j<${#COLS[@]}; j++)); do
                    [ "${COLS[j]}" = "$col" ] && break
                done
                ask_value "$j" "Delete records where $col =" || continue
                for r in "${ROWS[@]}"; do
                    IFS=: read -ra f <<< "$r"
                    if [ -n "${f[j]:-}" ] && [ "${f[j],,}" = "${VALUE_OUT,,}" ]; then
                        gone+=("$r")
                    else
                        keep+=("$r")
                    fi
                done
                ;;
            "All records")
                gone=("${ROWS[@]}")
                ;;
        esac

        if [ ${#gone[@]} -eq 0 ]; then
            z_info "No matching records found. Nothing was deleted."
            continue
        fi
        break
    done

    if z_yesno "Delete ${#gone[@]} record(s) from '$TABLE'?"; then
        write_rows "${keep[@]}" && z_info "${#gone[@]} record(s) deleted successfully."
    else
        z_info "Delete cancelled. No changes were saved."
    fi
}

drop_table() {
    pick_table "Select a table to drop:" || return
    if z_yesno "Are you sure you want to delete table '$TABLE' and all its data?"; then
        if rm -f -- "$META" "$DATA"; then
            z_info "Table '$TABLE' was dropped successfully."
        else
            z_err "Could not drop table '$TABLE'. Check the folder permissions."
        fi
    else
        z_info "Drop cancelled. Table '$TABLE' was not deleted."
    fi
}

table_menu() {
    local c
    while true; do
        if [ ! -d "$DB_ROOT/$selectedDb" ]; then
            z_err "Database '$selectedDb' no longer exists. Going back to the main menu."
            break
        fi
        c=$(pick "Database: $selectedDb" \
            "Create Table" "List Tables" "Insert into Table" "Select From Table" \
            "Update Table" "Delete Records" "Drop Table" "Back To Main Menu") || break
        case $c in
            "Create Table")      create_table ;;
            "List Tables")       show_tables ;;
            "Insert into Table") insert_row ;;
            "Select From Table") select_rows ;;
            "Update Table")      update_row ;;
            "Delete Records")    delete_rows ;;
            "Drop Table")        drop_table ;;
            "Back To Main Menu") break ;;
        esac
    done
}

while true; do
    choice=$(pick "Main Menu" \
        "Create Database" "List Databases" "Connect To Database" "Drop Database" "Exit") || break
    case $choice in
        "Create Database")      create_db ;;
        "List Databases")       show_dbs ;;
        "Connect To Database")  connect_db ;;
        "Drop Database")        drop_db ;;
        "Exit")                 break ;;
    esac
done
