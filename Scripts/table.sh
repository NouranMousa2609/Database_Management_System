shima@SHIMA:~/Desktop/Database_Management_System$ cat Scripts/table.sh

#!/usr/bin/bash

createTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file col_count col_name col_type pk_choice pk_flag check i default_pk pk_set

    while true; do
        read -rp "Enter table name: " table_name
        valid_name "$table_name"
        check=$?

        if [[ $check -ne 0 ]]; then
            name_error "$check" "$table_name"
            continue
        fi

        meta_file="$db_dir/${table_name}.meta"
        data_file="$db_dir/${table_name}.data"

        if [[ -e "$meta_file" || -e "$data_file" ]]; then
            echo "Error: Table '$table_name' already exists in '$selectedDb'."
            continue
        fi
        break
    done

    read -rp "Enter number of columns: " col_count
    if ! valid_positive_int "$col_count"; then
        echo "Error: Number of columns must be a positive integer."
        return 1
    fi

    : > "$meta_file"
    : > "$data_file"
    pk_set="no"

    for ((i=1; i<=col_count; i++)); do
        while true; do
            read -rp "Column $i name: " col_name
            valid_name "$col_name"
            check=$?

            if [[ $check -ne 0 ]]; then
                name_error "$check" "$col_name"
            elif grep -q "^${col_name}:" "$meta_file"; then
                echo "Column '$col_name' already exists in '$table_name'."
            else
                break
            fi
        done

        while true; do
            read -rp "Column '$col_name' datatype (int/string): " col_type
            valid_datatype "$col_type" && break
            echo "Invalid datatype. Choose 'int' or 'string'."
        done

        pk_flag="no"

        if [[ "$pk_set" == "no" ]]; then
            default_pk="n"
            [[ "$i" -eq 1 ]] && default_pk="y"

            while true; do
                read -rp "Set '$col_name' as Primary Key? (y/n) [default: $default_pk]: " pk_choice
                pk_choice="${pk_choice:-$default_pk}"

                if valid_yn "$pk_choice"; then
                    if [[ "$pk_choice" =~ ^[yY]$ ]]; then
                        pk_flag="yes"
                        pk_set="yes"
                    fi
                    break
                fi
                echo "Enter y or n."
            done
        fi

        printf "%s:%s:%s\n" "$col_name" "$col_type" "$pk_flag" >> "$meta_file"
    done

    echo "Table '$table_name' created successfully in '$selectedDb'."
}

listTables() {
    local t tablesFound=0

    for t in *.meta; do
        [[ -e "$t" ]] || continue

        if [[ $tablesFound -eq 0 ]]; then
            echo "Existing tables:"
        fi

        echo "${t%.meta}"
        tablesFound=1
    done

    if [[ $tablesFound -eq 0 ]]; then
        echo "There are no tables yet. Choose Create Table to make one."
    fi
}

insertTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file check col_name col_type col_pk pk_label value row col_index

    listTables

    if ! compgen -G "$db_dir/*.meta" > /dev/null; then
        return
    fi

    while true; do
        read -r -p "Enter table name to insert into: " table_name
        valid_name "$table_name"
        check=$?

        if [[ $check -eq 0 ]]; then
            break
        fi

        name_error "$check" "$table_name"
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

    if [[ ! -s "$meta_file" || ! -f "$data_file" ]]; then
        echo "Error: table '$table_name' does not exist in '$selectedDb'."
        return 1
    fi

    row=""
    col_index=0

    while IFS=: read -r -u 3 col_name col_type col_pk; do
        col_index=$((col_index+1))
        pk_label=""

        [[ "$col_pk" == "yes" ]] && pk_label=" [Primary Key]"

        while true; do
            read -r -p "Enter $col_name value ($col_type)$pk_label: " value

            validate_value "$col_type" "$value"
            check=$?

            if [[ $check -ne 0 ]]; then
                value_error "$check" "$col_name" "$col_type"
                continue
            fi

            if [[ "$col_pk" == "yes" ]] && ! validate_pk "$data_file" "$col_index" "$value"; then
                echo "Error: '$value' already exists in primary key column '$col_name'."
                continue
            fi

            break
        done

        if [[ $col_index -eq 1 ]]; then
            row="$value"
        else
            row="$row:$value"
        fi
    done 3< "$meta_file"

    echo "$row" >> "$data_file"
    echo "Row inserted successfully into '$table_name'."
}
<<<<<<< HEAD
=======
tableMenu() {
    PS3="Table menu> "
    select choice in "Create Table" "List Tables" "Insert into Table" "Select From Table" "Drop Table" "Back To Main Menu"
    do
        case $choice in
            "Create Table")      createTable ;;
            "List Tables")       listTables ;;
            "Insert into Table") insertTable ;;
            "Select From Table") selectFromTable ;;
            "Drop Table")        dropTable ;;
            "Back To Main Menu") break ;;
            *) echo "Error: '$REPLY' is not a valid choice. Please enter a number from 1 to 6 and try again." ;;
        esac
        echo
        REPLY=
    done
    PS3="#? "
}
>>>>>>> 929f0f8 (Add Drop Table)

printTable() {
    local header="$1"

    { echo "$header"; cat; } | awk -F: '
    {
        for (i = 1; i <= NF; i++) {
            c[NR, i] = $i
            if (length($i) > w[i]) w[i] = length($i)
        }
        if (NF > m) m = NF
    }
    END {
        for (r = 1; r <= NR; r++) {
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
        printf "(%d rows)\n", NR - 1
    }'
}

selectFromTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file check mode header col_name col_index pk_name pk_index value

    listTables

    if ! compgen -G "$db_dir/*.meta" > /dev/null; then
        return
    fi

    while true; do
        read -r -p "Enter table name to select from: " table_name
        valid_name "$table_name"
        check=$?

        if [[ $check -eq 0 ]]; then
            break
        fi

        name_error "$check" "$table_name"
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

    if [[ ! -s "$meta_file" || ! -f "$data_file" ]]; then
        echo "Error: table '$table_name' does not exist in '$selectedDb'."
        return 1
    fi

    header=$(cut -d: -f1 "$meta_file" | paste -sd: -)

    echo "1) Whole table"
    echo "2) Row by Primary Key"
    echo "3) Specific column"

    read -r -p "Choose 1, 2 or 3: " mode

    case $mode in
        1)
            printTable "$header" < "$data_file"
            ;;
        2)
            pk_index=$(awk -F: '$3 == "yes" { print NR }' "$meta_file")

            if [[ -z "$pk_index" ]]; then
                echo "Error: table '$table_name' has no Primary Key."
                return 1
            fi

            pk_name=$(awk -F: '$3 == "yes" { print $1 }' "$meta_file")
            read -r -p "Enter $pk_name value: " value

            VAL="$value" awk -F: -v c="$pk_index" '$c == ENVIRON["VAL"]' "$data_file" | printTable "$header"
            ;;
        3)
            while true; do
                read -r -p "Enter column name: " col_name

                if grep -q "^${col_name}:" "$meta_file"; then
                    break
                fi

                echo "Error: column '$col_name' does not exist."
            done

            col_index=$(awk -F: -v n="$col_name" '$1 == n { print NR }' "$meta_file")
            cut -d: -f"$col_index" "$data_file" | printTable "$col_name"
            ;;
        *)
            echo "Error: please choose 1, 2 or 3."
            ;;
    esac
}

<<<<<<< HEAD
# ==========================================
# UPDATE MODULE
# ==========================================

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

    chmod --reference="$data_file" "$tmp_file" 2>/dev/null || true

    if ! mv "$tmp_file" "$data_file"; then
        rm -f "$tmp_file"
        echo "Error: Cannot save changes."
        return 1
    fi

    return 0
}

update_record() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file
    local col_name col_type col_pk
    local pk_index=0 pk_count=0
    local target_key row_number row_index
    local choice new_value save_choice
    local i j check found duplicate header

    local -a col_names=()
    local -a col_types=()
    local -a rows=()
    local -a fields=()
    local -a updated_fields=()

    listTables

    if ! compgen -G "$db_dir/*.meta" > /dev/null; then
        return
    fi

    while true; do
        read -r -p "Enter table name to update: " table_name
        valid_name "$table_name"
        check=$?

        if [[ $check -eq 0 ]]; then
            break
        fi

        name_error "$check" "$table_name"
=======
dropTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file check confirm

    listTables
    if ! compgen -G "$db_dir/*.meta" > /dev/null
    then
        return
    fi

    while true
    do
        read -r -p "Enter table name to drop: " table_name
        valid_name "$table_name"
        check=$?

        if [ $check -ne 0 ]
        then
            name_error $check "$table_name"
        elif [ ! -f "$db_dir/${table_name}.meta" ]
        then
            echo "Error: table '$table_name' does not exist in '$selectedDb'. Please try again."
        else
            break
        fi
>>>>>>> 929f0f8 (Add Drop Table)
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

<<<<<<< HEAD
    if [[ ! -s "$meta_file" || ! -f "$data_file" ]]; then
        echo "Error: Table '$table_name' does not exist."
        return 1
    fi

    # Read metadata
    while IFS=: read -r col_name col_type col_pk; do
        col_names+=("$col_name")
        col_types+=("$col_type")

        if [[ "$col_pk" == "yes" ]]; then
            pk_index=${#col_names[@]}
            pk_count=$((pk_count + 1))
        fi
    done < "$meta_file"

    if [[ ${#col_names[@]} -eq 0 ]]; then
        echo "Error: Table has no columns."
        return 1
    fi

    if [[ $pk_count -gt 1 ]]; then
        echo "Error: Table has more than one Primary Key."
        return 1
    fi

    # Read records
    while IFS= read -r row || [[ -n "$row" ]]; do
        [[ -z "$row" ]] && continue
        rows+=("$row")
    done < "$data_file"

    if [[ ${#rows[@]} -eq 0 ]]; then
        echo "No records available to update."
        return
    fi

    header=$(IFS=:; echo "${col_names[*]}")

    echo
    echo "Current table:"
    printf '%s\n' "${rows[@]}" | printTable "$header"

    # Select record
    if [[ $pk_count -eq 1 ]]; then
        read -r -p "Enter Primary Key value (${col_names[$((pk_index-1))]}): " target_key

        found=-1

        for ((i=0; i<${#rows[@]}; i++)); do
            IFS=: read -r -a fields <<< "${rows[$i]}"

            if [[ "${fields[$((pk_index-1))],,}" == "${target_key,,}" ]]; then
                found=$i
                break
            fi
        done

        if [[ $found -eq -1 ]]; then
            echo "Error: Record not found."
            return 1
        fi

        row_index=$found
    else
        echo "This table has no Primary Key."

        read -r -p "Enter record number (1-${#rows[@]}): " row_number

        if ! valid_positive_int "$row_number" || (( row_number > ${#rows[@]} )); then
            echo "Error: Invalid record number."
            return 1
        fi

        row_index=$((row_number-1))
    fi

    IFS=: read -r -a fields <<< "${rows[$row_index]}"

    if [[ ${#fields[@]} -ne ${#col_names[@]} ]]; then
        echo "Error: Record structure does not match metadata."
        return 1
    fi

    updated_fields=("${fields[@]}")

    # Update columns
    while true; do
        echo
        echo "Select column to update:"

        for ((i=0; i<${#col_names[@]}; i++)); do
            echo "$((i+1))) ${col_names[$i]} = ${updated_fields[$i]}"
        done

        echo "0) Finish editing"

        read -r -p "Choose column number: " choice

        if [[ "$choice" == "0" ]]; then
            break
        fi

        if ! valid_positive_int "$choice" || (( choice > ${#col_names[@]} )); then
            echo "Invalid column number."
            continue
        fi

        j=$((choice-1))

        while true; do
            read -r -p "Enter new value for ${col_names[$j]} (${col_types[$j]}): " new_value

            validate_value "${col_types[$j]}" "$new_value"
            check=$?

            if [[ $check -ne 0 ]]; then
                value_error "$check" "${col_names[$j]}" "${col_types[$j]}"
                continue
            fi

            # Check Primary Key uniqueness
            if [[ $pk_count -eq 1 && $j -eq $((pk_index-1)) ]]; then
                duplicate=0

                for ((i=0; i<${#rows[@]}; i++)); do
                    [[ $i -eq $row_index ]] && continue

                    IFS=: read -r -a fields <<< "${rows[$i]}"

                    if [[ "${fields[$j],,}" == "${new_value,,}" ]]; then
                        duplicate=1
                        break
                    fi
                done

                if [[ $duplicate -eq 1 ]]; then
                    echo "Error: Primary Key already exists."
                    continue
                fi
            fi

            break
        done

        updated_fields[$j]="$new_value"
        echo "Value updated temporarily."
    done

    echo
    echo "Updated record preview:"
    printf '%s\n' "$(IFS=:; echo "${updated_fields[*]}")" | printTable "$header"

    echo "1) Save changes"
    echo "2) Cancel changes"

    read -r -p "Choose 1 or 2: " save_choice

    case $save_choice in
        1)
            rows[$row_index]="$(IFS=:; echo "${updated_fields[*]}")"

            if _update_write_rows "$data_file" "${rows[@]}"; then
                echo "Record updated successfully."
            else
                echo "Update failed."
                return 1
            fi
            ;;
        2)
            echo "Update cancelled. No changes were saved."
            ;;
        *)
            echo "Invalid choice. No changes were saved."
            ;;
    esac
}

update_table() {
    update_record "$@"
}


# ==========================================
# DELETE MODULE
# ==========================================

delete_record() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file
    local col_name col_type col_pk
    local pk_index=-1 pk_name=""
    local mode column_name column_index=-1 value
    local row field found check confirm_choice i j
    local header

    local -a col_names=()
    local -a col_types=()
    local -a rows=()
    local -a matching_rows=()
    local -a remaining_rows=()
    local -a fields=()

    listTables

    if ! compgen -G "$db_dir/*.meta" > /dev/null; then
        return
    fi

    while true; do
        read -r -p "Enter table name to delete from: " table_name
        valid_name "$table_name"
        check=$?

        if [[ $check -ne 0 ]]; then
            name_error "$check" "$table_name"
            continue
        fi

        meta_file="$db_dir/${table_name}.meta"
        data_file="$db_dir/${table_name}.data"

        if [[ ! -s "$meta_file" || ! -f "$data_file" ]]; then
            echo "Error: Table '$table_name' does not exist."
            continue
        fi
        break
    done

    while IFS=: read -r col_name col_type col_pk; do
        col_names+=("$col_name")
        col_types+=("$col_type")
        if [[ "$col_pk" == "yes" ]]; then
            pk_index=$((${#col_names[@]} - 1))
            pk_name="$col_name"
        fi
    done < "$meta_file"

    if [[ ${#col_names[@]} -eq 0 ]]; then
        echo "Error: Table has no columns."
        return 1
    fi

    while IFS= read -r row || [[ -n "$row" ]]; do
        [[ -z "$row" ]] && continue
        rows+=("$row")
    done < "$data_file"

    if [[ ${#rows[@]} -eq 0 ]]; then
        echo "No records available to delete."
        return
    fi

    header=$(IFS=:; echo "${col_names[*]}")

    echo
    echo "Current table:"
    printf '%s\n' "${rows[@]}" | printTable "$header"

    echo
    echo "Choose delete method:"
    if [[ $pk_index -ge 0 ]]; then
        echo "1) Delete by Primary Key ($pk_name)"
    else
        echo "1) Delete by Primary Key (not available: no Primary Key)"
    fi
    echo "2) Delete by column value"
    echo "3) Delete all records"
    echo "0) Cancel"

    while true; do
        read -r -p "Choose an option: " mode
        case "$mode" in
            0)
                echo "Delete cancelled. No changes were saved."
                return
                ;;
            1)
                if [[ $pk_index -lt 0 ]]; then
                    echo "This table has no Primary Key. Choose another option."
                    continue
                fi

                while true; do
                    read -r -p "Enter $pk_name value to delete: " value
                    validate_value "${col_types[$pk_index]}" "$value"
                    check=$?
                    if [[ $check -ne 0 ]]; then
                        value_error "$check" "$pk_name" "${col_types[$pk_index]}"
                        continue
                    fi
                    break
                done

                matching_rows=()
                remaining_rows=()
                for row in "${rows[@]}"; do
                    IFS=: read -r -a fields <<< "$row"
                    if [[ "${fields[$pk_index],,}" == "${value,,}" ]]; then
                        matching_rows+=("$row")
                    else
                        remaining_rows+=("$row")
                    fi
                done
                break
                ;;
            2)
                while true; do
                    read -r -p "Enter column name: " column_name
                    column_index=-1
                    for ((i=0; i<${#col_names[@]}; i++)); do
                        if [[ "${col_names[$i]}" == "$column_name" ]]; then
                            column_index=$i
                            break
                        fi
                    done

                    if [[ $column_index -ge 0 ]]; then
                        break
                    fi
                    echo "Error: Column '$column_name' does not exist."
                done

                while true; do
                    read -r -p "Enter value to delete: " value
                    validate_value "${col_types[$column_index]}" "$value"
                    check=$?
                    if [[ $check -ne 0 ]]; then
                        value_error "$check" "$column_name" "${col_types[$column_index]}"
                        continue
                    fi
                    break
                done

                matching_rows=()
                remaining_rows=()
                for row in "${rows[@]}"; do
                    IFS=: read -r -a fields <<< "$row"
                    if [[ "${fields[$column_index],,}" == "${value,,}" ]]; then
                        matching_rows+=("$row")
                    else
                        remaining_rows+=("$row")
                    fi
                done
                break
                ;;
            3)
                matching_rows=("${rows[@]}")
                remaining_rows=()
                break
                ;;
            *)
                echo "Invalid option. Choose 0, 1, 2 or 3."
                ;;
        esac
    done

    if [[ ${#matching_rows[@]} -eq 0 ]]; then
        echo "No matching records found. Nothing was deleted."
        return
    fi

    echo
    echo "Records that will be deleted:"
    printf '%s\n' "${matching_rows[@]}" | printTable "$header"

    while true; do
        read -r -p "Confirm deletion? (y/n): " confirm_choice
        if valid_yn "$confirm_choice"; then
            break
        fi
        echo "Please enter y or n."
    done

    if [[ "$confirm_choice" =~ ^[yY]$ ]]; then
        if _update_write_rows "$data_file" "${remaining_rows[@]}"; then
            echo "${#matching_rows[@]} record(s) deleted successfully."
        else
            echo "Delete failed. No changes were saved."
            return 1
        fi
    else
        echo "Delete cancelled. No changes were saved."
    fi
}

# ==========================================
# TABLE MENU
# ==========================================

tableMenu() {
    PS3="Table menu> "

    select choice in \
        "Create Table" \
        "List Tables" \
        "Insert into Table" \
        "Select From Table" \
        "Update Table" \
        "Delete Records" \
        "Back To Main Menu"
    do
        case $choice in
            "Create Table")
                createTable
                ;;
            "List Tables")
                listTables
                ;;
            "Insert into Table")
                insertTable
                ;;
            "Select From Table")
                selectFromTable
                ;;
            "Update Table")
                update_table
                ;;
            "Delete Records")
                delete_record
                ;;
            "Back To Main Menu")
                break
                ;;
            *)
                echo "Error: '$REPLY' is not a valid choice. Enter a number from 1 to 7."
                ;;
        esac

        echo
        REPLY=
    done

    PS3="#? "
}
=======
    read -r -p "Are you sure you want to delete table '$table_name' and all its data? (y/n): " confirm
    case $confirm in
        y|Y|yes)
            rm -f -- "$meta_file" "$data_file" && echo "Table '$table_name' was dropped successfully."
            ;;
        n|N|no)
            echo "Drop cancelled. Table '$table_name' was not deleted."
            ;;
        *)
            echo "Error: please answer y or n. Nothing was deleted."
            ;;
    esac
}
>>>>>>> 929f0f8 (Add Drop Table)
