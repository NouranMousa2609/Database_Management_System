#!/usr/bin/bash


C_NAMES=(); C_TYPES=(); C_PKS=()     
PK_IDX=-1                            
T_NAME=""; T_META=""; T_DATA=""     
VALUE_OUT=""; COL_IDX=-1
ROWS=(); EDIT_IDX=-1

join_fields() {
    local IFS=:
    printf '%s' "$*"
}


load_meta() {
    local n t p
    C_NAMES=(); C_TYPES=(); C_PKS=(); PK_IDX=-1

    while IFS=: read -r n t p || [[ -n "$n" ]]; do
        [[ -z "$n" ]] && continue
        C_NAMES+=("$n"); C_TYPES+=("$t"); C_PKS+=("$p")
        [[ "$p" == "yes" ]] && PK_IDX=$(( ${#C_NAMES[@]} - 1 ))
    done < "$1"

    (( ${#C_NAMES[@]} > 0 ))
}


load_rows() {
    local r
    ROWS=()
    while IFS= read -r r || [[ -n "$r" ]]; do
        [[ -z "$r" ]] && continue
        ROWS+=("$r")
    done < "$1"
}

ask_table() {
    local real
    while true; do
        read_name "$1" || return 1

        if real=$(resolve_table "$NAME_OUT" .meta); then
            T_NAME="$real"
            T_META="$DB_ROOT/$selectedDb/$real.meta"
            T_DATA="$DB_ROOT/$selectedDb/$real.data"

            if [[ ! -s "$T_META" ]] || ! load_meta "$T_META"; then
                echo "Error: table '$real' is damaged (its .meta file is empty). Choose another table."
                continue
            fi
            if [[ ! -f "$T_DATA" ]] && ! : > "$T_DATA" 2>/dev/null; then
                echo "Error: table '$real' has no data file and it cannot be created. Choose another table."
                continue
            fi
            return 0
        fi
        echo "Error: table '$NAME_OUT' does not exist in '$selectedDb'. Choose one of the tables listed above."
    done
}


ask_column() {
    local i want
    while true; do
        ask "$1 (or /q to cancel): " || return 1
        if [[ "$ANSWER" == "/q" ]]; then
            echo "Cancelled."
            return 1
        fi
        want="${ANSWER,,}"
        for ((i=0; i<${#C_NAMES[@]}; i++)); do
            if [[ "${C_NAMES[i],,}" == "$want" ]]; then
                COL_IDX=$i
                return 0
            fi
        done
        echo "Error: column '$ANSWER' does not exist. Available columns: ${C_NAMES[*]}"
    done
}

_pk_free_in_file() { validate_pk "$T_DATA" $(( $2 + 1 )) "$1"; }

_pk_free_in_rows() {
    local k
    local -a f=()
    for ((k=0; k<${#ROWS[@]}; k++)); do
        [[ $k -eq $EDIT_IDX ]] && continue
        IFS=: read -r -a f <<< "${ROWS[k]}"
        [[ "${f[$2]:-}" != "" && "${f[$2],,}" == "${1,,}" ]] && return 1
    done
    return 0
}

read_value() {
    local i="$1" prompt="$2" checker="${3:-}" cancel="${4:-}"
    local type="${C_TYPES[i]}" name="${C_NAMES[i]}" pk="no" check v

    (( i == PK_IDX )) && pk="yes"

    while true; do
        ask "$prompt" || return 1

        if [[ "$cancel" == "q" && "$ANSWER" == "/q" ]]; then
            echo "Cancelled."
            return 2
        fi


        if [[ "$pk" == "no" && -z "$ANSWER" ]]; then
            VALUE_OUT="NULL"
            return 0
        fi

        validate_value "$type" "$ANSWER" "$pk"
        check=$?
        if (( check != 0 )); then
            value_error "$check" "$name" "$type"
            continue
        fi

        v=$(normalize_value "$type" "$ANSWER")

        if [[ "$pk" == "yes" && -n "$checker" ]] && ! "$checker" "$v" "$i"; then
            echo "Error: '$v' already exists in primary key column '$name'. Primary key values must be unique (not case-sensitive). Please enter a different value."
            continue
        fi

        VALUE_OUT="$v"
        return 0
    done
}

value_prompt() {
    local i="$1" p
    p="Enter ${C_NAMES[i]} (${C_TYPES[i]})"
    if (( i == PK_IDX )); then
        p+=" [Primary Key]"
    else
        p+=" [empty or NULL for no value]"
    fi
    printf '%s: ' "$p"
}

createTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name real col_count col_name col_type i k rc dup tmp
    local pk_set="no" pk_flag meta="" meta_file data_file
    local -a seen=()

    # table name: valid + not already used (any letter case)
    while true; do
        read_name "Enter table name" || return
        table_name="$NAME_OUT"

        if real=$(resolve_table "$table_name" .meta) || real=$(resolve_table "$table_name" .data); then
            echo "Error: table '$real' already exists in '$selectedDb' (names are not case-sensitive). Please choose another name."
            continue
        fi
        break
    done


    while true; do
        ask "Enter number of columns (1-$MAX_COLUMNS, or /q to cancel): " || return
        if [[ "$ANSWER" == "/q" ]]; then
            echo "Cancelled."
            return
        fi
        valid_column_count "$ANSWER" && break
        count_error "$ANSWER"
    done
    col_count="$ANSWER"

    # columns (nothing is written to disk until everything is valid)
    for ((i=1; i<=col_count; i++)); do
        while true; do
            read_name "Column $i name" || return
            col_name="$NAME_OUT"

            dup="no"
            for k in "${seen[@]}"; do
                [[ "${k,,}" == "${col_name,,}" ]] && dup="yes"
            done
            if [[ "$dup" == "yes" ]]; then
                echo "Error: column '$col_name' already exists in '$table_name' (names are not case-sensitive). Choose a different name."
                continue
            fi
            break
        done

        while true; do
            ask "Column '$col_name' datatype (int/string): " || return
            col_type="$(trim "$ANSWER")"
            col_type="${col_type,,}"
            valid_datatype "$col_type" && break
            echo "Error: '$ANSWER' is not a valid datatype. Type int or string (any letter case)."
        done

        pk_flag="no"
        if [[ "$pk_set" == "no" ]]; then
            ask_yn "Set '$col_name' as Primary Key? (optional, only one column can be)" n
            rc=$?
            (( rc == 2 )) && return
            if (( rc == 0 )); then
                pk_flag="yes"
                pk_set="yes"
            fi
        fi

        seen+=("$col_name")
        meta+="$col_name:$col_type:$pk_flag"$'\n'
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

    if [[ ! -d "$db_dir" ]]; then
        echo "Error: database '$selectedDb' no longer exists."
        return 1
    fi

    tmp=$(mktemp "$db_dir/.tmp.XXXXXX") || {
        echo "Error: cannot create files in '$selectedDb'. Check the folder permissions."
        return 1
    }

    if printf '%s' "$meta" > "$tmp" && mv -- "$tmp" "$meta_file"; then
        if ! : > "$data_file"; then
            rm -f -- "$meta_file"
            echo "Error: cannot create the data file. The table was not created."
            return 1
        fi
        chmod 644 "$meta_file" "$data_file" 2>/dev/null
    else
        rm -f -- "$tmp"
        echo "Error: cannot save the table definition. The table was not created."
        return 1
    fi

    echo "Table '$table_name' created successfully in '$selectedDb'."
    if [[ "$pk_set" == "no" ]]; then
        echo "Note: this table has no Primary Key (it is optional)."
    fi
}

listTables() {
    local f name found=0

    for f in "$DB_ROOT/$selectedDb"/*.meta; do
        [[ -e "$f" ]] || continue
        if (( found == 0 )); then
            echo "Existing tables:"
        fi
        name="${f##*/}"
        echo "  ${name%.meta}"
        found=1
    done

    if (( found == 0 )); then
        echo "There are no tables yet. Choose Create Table to make one."
        return 1
    fi
    return 0
}

insert_one_row() {
    local i row=""

    for ((i=0; i<${#C_NAMES[@]}; i++)); do
        read_value "$i" "$(value_prompt "$i")" _pk_free_in_file || return 1
        row+="${row:+:}$VALUE_OUT"
    done

    if ! append_row "$T_DATA" "$row"; then
        echo "Error: could not write to the table file."
        return 1
    fi
    return 0
}

insertTable() {
    local count=0 rc

    listTables || return
    ask_table "Enter table name to insert into" || return

    while true; do
        echo
        echo "--- New row for '$T_NAME' (Ctrl-D cancels this row) ---"

        if insert_one_row; then
            count=$((count + 1))
            echo "Row inserted successfully into '$T_NAME'."
        else
            echo "Row was not inserted."
            break
        fi

        ask_yn "Insert another row into '$T_NAME'?" n
        rc=$?
        (( rc == 0 )) || break
    done

    echo "$count row(s) inserted into '$T_NAME'."
}

_render_table() {
    awk -F: '
    length($0) == 0 { next }
    {
        n++
        for (i = 1; i <= NF; i++) {
            c[n, i] = $i
            if (length($i) > w[i]) w[i] = length($i)
        }
        if (NF > m) m = NF
    }
    END {
        for (r = 1; r <= n; r++) {
            line = ""
            for (i = 1; i <= m; i++)
                line = line sprintf("%-" (w[i] + 2) "s", c[r, i])
            print line

            if (r == 1) {
                sep = ""
                for (i = 1; i <= m; i++) {
                    s = ""
                    for (k = 1; k <= w[i]; k++) s = s "-"
                    sep = sep sprintf("%-" (w[i] + 2) "s", s)
                }
                print sep
            }
        }
        printf "(%d rows)\n", n - 1
    }'
}


printTable() {
    local header="$1" numbered="${2:-}"

    if [[ "$numbered" == "numbered" ]]; then
        { echo "#:$header"; awk 'length($0) { print ++n ":" $0 }'; } | _render_table
    else
        { echo "$header"; cat; } | _render_table
    fi
}

selectFromTable() {
    local mode header matches rc

    listTables || return
    ask_table "Enter table name to select from" || return

    header=$(join_fields "${C_NAMES[@]}")

    while true; do
        echo
        echo "1) Whole table"
        echo "2) Row by Primary Key"
        echo "3) Specific column"
        echo "0) Back"

        ask "Choose 0, 1, 2 or 3: " || return
        mode="$(trim "$ANSWER")"

        case "$mode" in
            0)
                return
                ;;
            1)
                printTable "$header" < "$T_DATA"
                return
                ;;
            2)
                if (( PK_IDX < 0 )); then
                    echo "Error: table '$T_NAME' has no Primary Key. Choose option 1 or 3."
                    continue
                fi

                read_value "$PK_IDX" "Enter ${C_NAMES[PK_IDX]} value (or /q to go back): " "" q
                rc=$?
                (( rc == 2 )) && continue
                (( rc != 0 )) && return

                matches=$(VAL="$VALUE_OUT" awk -F: -v c=$((PK_IDX + 1)) \
                    'tolower($c) == tolower(ENVIRON["VAL"])' "$T_DATA")

                if [[ -z "$matches" ]]; then
                    echo "No record found with ${C_NAMES[PK_IDX]} = $VALUE_OUT."
                    continue
                fi
                printf '%s\n' "$matches" | printTable "$header"
                return
                ;;
            3)
                ask_column "Enter column name" || continue
                cut -d: -f"$((COL_IDX + 1))" "$T_DATA" | printTable "${C_NAMES[COL_IDX]}"
                return
                ;;
            *)
                echo "Error: '$ANSWER' is not valid. Choose 0, 1, 2 or 3."
                ;;
        esac
    done
}

_update_write_rows() {
    local data_file="$1"
    shift
    local tmp_file row

    tmp_file=$(mktemp "${data_file}.XXXXXX") || {
        echo "Error: Cannot create temporary file."
        return 1
    }

    for row in "$@"; do
        printf '%s\n' "$row" >> "$tmp_file"
    done

    chmod --reference="$data_file" "$tmp_file" 2>/dev/null || chmod 644 "$tmp_file" 2>/dev/null

    if ! mv -- "$tmp_file" "$data_file"; then
        rm -f -- "$tmp_file"
        echo "Error: Cannot save changes."
        return 1
    fi
    return 0
}

update_record() {
    local idx=-1 k j choice rc header new_row changed=0
    local -a fields=() updated=()

    listTables || return
    ask_table "Enter table name to update" || return

    load_rows "$T_DATA"
    if (( ${#ROWS[@]} == 0 )); then
        echo "No records available to update."
        return
    fi

    header=$(join_fields "${C_NAMES[@]}")

    echo
    echo "Current table:"
    if (( PK_IDX >= 0 )); then
        printf '%s\n' "${ROWS[@]}" | printTable "$header"
    else
        printf '%s\n' "${ROWS[@]}" | printTable "$header" numbered
    fi


    if (( PK_IDX >= 0 )); then
        while true; do
            read_value "$PK_IDX" "Enter Primary Key value (${C_NAMES[PK_IDX]}) of the record to update (or /q to cancel): " "" q
            rc=$?
            (( rc != 0 )) && return

            idx=-1
            for ((k=0; k<${#ROWS[@]}; k++)); do
                IFS=: read -r -a fields <<< "${ROWS[k]}"
                if [[ "${fields[$PK_IDX]:-}" != "" && "${fields[$PK_IDX],,}" == "${VALUE_OUT,,}" ]]; then
                    idx=$k
                    break
                fi
            done
            (( idx >= 0 )) && break
            echo "Error: no record has ${C_NAMES[PK_IDX]} = '$VALUE_OUT'. Please try again."
        done
    else
        echo "This table has no Primary Key, so records are chosen by their number."
        while true; do
            ask "Enter record number (1-${#ROWS[@]}, or /q to cancel): " || return
            if [[ "$ANSWER" == "/q" ]]; then
                echo "Cancelled."
                return
            fi
            if valid_index "$ANSWER" "${#ROWS[@]}"; then
                idx=$((ANSWER - 1))
                break
            fi
            echo "Error: '$ANSWER' is not a valid record number. Enter a whole number from 1 to ${#ROWS[@]}."
        done
    fi

    IFS=: read -r -a fields <<< "${ROWS[idx]}"
    if (( ${#fields[@]} != ${#C_NAMES[@]} )); then
        echo "Error: this record does not match the table definition (damaged data file)."
        return 1
    fi

    updated=("${fields[@]}")
    EDIT_IDX=$idx


    while true; do
        echo
        echo "Select column to update:"
        for ((k=0; k<${#C_NAMES[@]}; k++)); do
            echo "$((k + 1))) ${C_NAMES[k]} = ${updated[k]}"
        done
        echo "0) Finish editing"

        ask "Choose column number: " || { EDIT_IDX=-1; return; }
        choice="$(trim "$ANSWER")"

        if [[ "$choice" == "0" ]]; then
            break
        fi
        if ! valid_index "$choice" "${#C_NAMES[@]}"; then
            echo "Error: '$ANSWER' is not valid. Enter a number from 0 to ${#C_NAMES[@]}."
            continue
        fi

        j=$((choice - 1))
        read_value "$j" "Enter new value for ${C_NAMES[j]} (${C_TYPES[j]}) [current: ${updated[j]}]: " _pk_free_in_rows || continue
        updated[j]="$VALUE_OUT"
        changed=1
        echo "Value updated temporarily."
    done
    EDIT_IDX=-1

    if (( changed == 0 )); then
        echo "Nothing was changed."
        return
    fi

    new_row=$(join_fields "${updated[@]}")

    echo
    echo "Updated record preview:"
    printf '%s\n' "$new_row" | printTable "$header"

    ask_yn "Save changes?" y
    rc=$?

    if (( rc == 0 )); then
        ROWS[idx]="$new_row"
        if _update_write_rows "$T_DATA" "${ROWS[@]}"; then
            echo "Record updated successfully."
        else
            echo "Update failed."
            return 1
        fi
    else
        echo "Update cancelled. No changes were saved."
    fi
}

update_table() {
    update_record "$@"
}


split_rows() {
    local ci="$1" value="$2" row
    local -a f=()
    matching=(); remaining=()
    for row in "${ROWS[@]}"; do
        IFS=: read -r -a f <<< "$row"
        if [[ "${f[$ci]:-}" != "" && "${f[$ci],,}" == "${value,,}" ]]; then
            matching+=("$row")
        else
            remaining+=("$row")
        fi
    done
}

delete_record() {
    local mode rc header
    local -a matching=() remaining=()

    listTables || return
    ask_table "Enter table name to delete from" || return

    load_rows "$T_DATA"
    if (( ${#ROWS[@]} == 0 )); then
        echo "No records available to delete."
        return
    fi

    header=$(join_fields "${C_NAMES[@]}")

    echo
    echo "Current table:"
    printf '%s\n' "${ROWS[@]}" | printTable "$header"

    while true; do
        matching=(); remaining=()

        echo
        echo "Choose delete method:"
        if (( PK_IDX >= 0 )); then
            echo "1) Delete by Primary Key (${C_NAMES[PK_IDX]})"
        else
            echo "1) Delete by Primary Key (not available: no Primary Key)"
        fi
        echo "2) Delete by column value"
        echo "3) Delete all records"
        echo "0) Cancel"

        ask "Choose an option: " || return
        mode="$(trim "$ANSWER")"

        case "$mode" in
            0)
                echo "Delete cancelled. No changes were saved."
                return
                ;;
            1)
                if (( PK_IDX < 0 )); then
                    echo "This table has no Primary Key. Choose another option."
                    continue
                fi
                read_value "$PK_IDX" "Enter ${C_NAMES[PK_IDX]} value to delete (or /q to go back): " "" q
                rc=$?
                (( rc == 2 )) && continue
                (( rc != 0 )) && return
                split_rows "$PK_IDX" "$VALUE_OUT"
                ;;
            2)
                ask_column "Enter column name" || continue
                read_value "$COL_IDX" "Enter value to delete (or /q to go back): " "" q
                rc=$?
                (( rc == 2 )) && continue
                (( rc != 0 )) && return
                split_rows "$COL_IDX" "$VALUE_OUT"
                ;;
            3)
                matching=("${ROWS[@]}")
                ;;
            *)
                echo "Error: '$ANSWER' is not valid. Choose 0, 1, 2 or 3."
                continue
                ;;
        esac

        if (( ${#matching[@]} == 0 )); then
            echo "No matching records found. Nothing was deleted."
            continue
        fi
        break
    done

    echo
    echo "Records that will be deleted:"
    printf '%s\n' "${matching[@]}" | printTable "$header"

    ask_yn "Confirm deletion of ${#matching[@]} record(s)?" n
    rc=$?

    if (( rc == 0 )); then
        if _update_write_rows "$T_DATA" "${remaining[@]}"; then
            echo "${#matching[@]} record(s) deleted successfully."
        else
            echo "Delete failed. No changes were saved."
            return 1
        fi
    else
        echo "Delete cancelled. No changes were saved."
    fi
}



_rows_match_meta() {
    local k
    local -a f=()
    for ((k=0; k<${#ROWS[@]}; k++)); do
        IFS=: read -r -a f <<< "${ROWS[k]}"
        (( ${#f[@]} == ${#C_NAMES[@]} )) || return 1
    done
    return 0
}


_meta_text() {
    local skip="${1:--1}" i
    for ((i=0; i<${#C_NAMES[@]}; i++)); do
        (( i == skip )) && continue
        printf '%s:%s:%s\n' "${C_NAMES[i]}" "${C_TYPES[i]}" "${C_PKS[i]}"
    done
}



_save_table() {
    local meta="$1" row tmp_meta tmp_data
    shift

    tmp_meta=$(mktemp "${T_META}.XXXXXX") || {
        echo "Error: Cannot create temporary file."
        return 1
    }
    tmp_data=$(mktemp "${T_DATA}.XXXXXX") || {
        rm -f -- "$tmp_meta"
        echo "Error: Cannot create temporary file."
        return 1
    }

    printf '%s\n' "$meta" > "$tmp_meta"
    for row in "$@"; do
        printf '%s\n' "$row" >> "$tmp_data"
    done
    chmod 644 "$tmp_meta" "$tmp_data" 2>/dev/null

    if mv -- "$tmp_data" "$T_DATA" && mv -- "$tmp_meta" "$T_META"; then
        return 0
    fi

    rm -f -- "$tmp_meta" "$tmp_data"
    echo "Error: Cannot save changes."
    return 1
}

add_column() {
    local name type k dup row meta rc pk_flag="no"
    local -a new_rows=()

    load_meta "$T_META"
    load_rows "$T_DATA"
    if ! _rows_match_meta; then
        echo "Error: some records do not match the table definition (damaged data file). Nothing was changed."
        return 1
    fi

    while true; do
        read_name "New column name" || return
        name="$NAME_OUT"

        dup="no"
        for k in "${C_NAMES[@]}"; do
            [[ "${k,,}" == "${name,,}" ]] && dup="yes"
        done
        if [[ "$dup" == "yes" ]]; then
            echo "Error: column '$name' already exists in '$T_NAME' (names are not case-sensitive). Choose a different name."
            continue
        fi
        break
    done

    while true; do
        ask "Column '$name' datatype (int/string): " || return
        type="$(trim "$ANSWER")"
        type="${type,,}"
        valid_datatype "$type" && break
        echo "Error: '$ANSWER' is not a valid datatype. Type int or string (any letter case)."
    done


    if (( PK_IDX < 0 && ${#ROWS[@]} == 0 )); then
        ask_yn "Set '$name' as Primary Key? (optional)" n
        rc=$?
        (( rc == 0 )) && pk_flag="yes"
    fi

    ask_yn "Add column '$name' ($type) to '$T_NAME'? The ${#ROWS[@]} existing row(s) will get NULL in it" y
    rc=$?
    if (( rc != 0 )); then
        echo "Cancelled. No changes were saved."
        return
    fi

    meta="$(_meta_text)"$'\n'"${name}:${type}:${pk_flag}"
    for row in "${ROWS[@]}"; do
        new_rows+=("$row:NULL")
    done

    if _save_table "$meta" "${new_rows[@]}"; then
        echo "Column '$name' was added to '$T_NAME'."
    else
        echo "Add column failed. No changes were saved."
        return 1
    fi
}

drop_column() {
    local target rc row
    local -a f=() new_rows=()

    load_meta "$T_META"
    load_rows "$T_DATA"
    if ! _rows_match_meta; then
        echo "Error: some records do not match the table definition (damaged data file). Nothing was changed."
        return 1
    fi

    if (( ${#C_NAMES[@]} == 1 )); then
        echo "Error: '$T_NAME' has only one column, so it cannot be dropped. Use Drop Table to remove the whole table."
        return
    fi

    echo "Columns: ${C_NAMES[*]}"
    ask_column "Enter column name to drop" || return
    target=$COL_IDX

    if (( target == PK_IDX )); then
        echo "Warning: '${C_NAMES[target]}' is the Primary Key. The table will have no Primary Key after this."
    fi

    ask_yn "Drop column '${C_NAMES[target]}' and its data in ${#ROWS[@]} row(s)? This cannot be undone" n
    rc=$?
    if (( rc != 0 )); then
        echo "Cancelled. No changes were saved."
        return
    fi

    for row in "${ROWS[@]}"; do
        IFS=: read -r -a f <<< "$row"
        unset 'f[target]'
        new_rows+=("$(join_fields "${f[@]}")")
    done

    if _save_table "$(_meta_text "$target")" "${new_rows[@]}"; then
        echo "Column '${C_NAMES[target]}' was dropped from '$T_NAME'."
    else
        echo "Drop column failed. No changes were saved."
        return 1
    fi
}

alterTable() {
    local choice

    listTables || return
    ask_table "Enter table name to alter" || return

    while true; do
        echo
        echo "Altering table '$T_NAME'"
        echo "1) Add Column"
        echo "2) Drop Column"
        echo "0) Back"

        ask "Choose 0, 1 or 2: " || return
        choice="$(trim "$ANSWER")"

        case "$choice" in
            0)
                return
                ;;
            1)
                add_column
                ;;
            2)
                drop_column
                ;;
            *)
                echo "Error: '$ANSWER' is not valid. Choose 0, 1 or 2."
                ;;
        esac
    done
}

dropTable() {
    local rc

    listTables || return
    ask_table "Enter table name to drop" || return

    ask_yn "Are you sure you want to delete table '$T_NAME' and all its data?" n
    rc=$?

    if (( rc == 0 )); then
        if rm -f -- "$T_META" "$T_DATA"; then
            echo "Table '$T_NAME' was dropped successfully."
        else
            echo "Error: could not drop table '$T_NAME'. Check the folder permissions."
        fi
    else
        echo "Drop cancelled. Table '$T_NAME' was not deleted."
    fi
}
tableMenu() {
    local choice
    local -a tableOptions=(
        "Create Table"
        "List Tables"
        "Insert into Table"
        "Select From Table"
        "Update Table"
        "Delete Records"
        "Alter Table"
        "Drop Table"
        "Back To Main Menu"
    )

    PS3="Table menu> "

    select choice in "${tableOptions[@]}"
    do
        if [[ ! -d "$DB_ROOT/$selectedDb" ]]; then
            echo "Error: database '$selectedDb' no longer exists. Going back to the main menu."
            break
        fi

        if [[ -z "$choice" ]]; then
            choice=$(match_option "$REPLY" "${tableOptions[@]}")
        fi

        case $choice in
            "Create Table")      createTable ;;
            "List Tables")       listTables ;;
            "Insert into Table") insertTable ;;
            "Select From Table") selectFromTable ;;
            "Update Table")      update_table ;;
            "Delete Records")    delete_record ;;
            "Alter Table")       alterTable ;;
            "Drop Table")        dropTable ;;
            "Back To Main Menu") break ;;
            *)
                echo "Error: '$REPLY' is not a valid choice. Enter a number from 1 to 8 (or the option name)."
                ;;
        esac

        echo
        REPLY=
    done

    PS3="Main menu> "
}
