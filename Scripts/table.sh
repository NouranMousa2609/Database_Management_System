#! /usr/bin/bash

createTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file col_count col_name col_type pk_choice pk_flag check i default_pk pk_set

    while true; do
        read -rp "Enter table name: " table_name
        valid_name "$table_name"
        check=$?
        if [[ $check -ne 0 ]]; then
            name_error $check "$table_name"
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

    for (( i = 1; i <= col_count; i++ )); do
        while true; do
            read -rp "Column $i name: " col_name
            valid_name "$col_name"
            check=$?
            if [[ $check -ne 0 ]]; then
                name_error $check "$col_name"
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
    for t in *.meta
    do
        [ -e "$t" ] || continue
        if [ $tablesFound -eq 0 ]
        then
            echo "Existing tables:"
        fi
        echo "${t%.meta}"
        tablesFound=1
    done
    if [ $tablesFound -eq 0 ]
    then
        echo "There are no tables yet. Choose Create Table to make one."
    fi
}
insertTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file check col_name col_type col_pk pk_label value row col_index

    listTables
    if ! compgen -G "$db_dir/*.meta" > /dev/null
    then
        return
    fi

    while true
    do
        read -r -p "Enter table name to insert into: " table_name
        valid_name "$table_name"
        check=$?
        if [ $check -eq 0 ]
        then
            break
        fi
        name_error $check "$table_name"
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

    if [ ! -s "$meta_file" ] || [ ! -f "$data_file" ]
    then
        echo "Error: table '$table_name' does not exist in '$selectedDb'."
        return 1
    fi

    row=""
    col_index=0

    while IFS=: read -r -u 3 col_name col_type col_pk
    do
        col_index=$((col_index+1))
        pk_label=""
        if [ "$col_pk" = "yes" ]
        then
            pk_label=" [Primary Key]"
        fi

        while true
        do
            read -r -p "Enter $col_name value ($col_type)$pk_label: " value

            validate_value "$col_type" "$value"
            check=$?
            if [ $check -ne 0 ]
            then
                value_error $check "$col_name" "$col_type"
                continue
            fi

            if [ "$col_pk" = "yes" ] && ! validate_pk "$data_file" "$col_index" "$value"
            then
                echo "Error: '$value' already exists in primary key column '$col_name'. Please enter a different value."
                continue
            fi

            break
        done

        if [ $col_index -eq 1 ]
        then
            row="$value"
        else
            row="$row:$value"
        fi
    done 3< "$meta_file"

    echo "$row" >> "$data_file"
    echo "Row inserted successfully into '$table_name'."
}
tableMenu() {
    PS3="Table menu> "
    select choice in "Create Table" "List Tables" "Insert into Table" "Select From Table" "Back To Main Menu"
    do
        case $choice in
            "Create Table")      createTable ;;
            "List Tables")       listTables ;;
            "Insert into Table") insertTable ;;
            "Select From Table") selectFromTable ;;
            "Back To Main Menu") break ;;
            *) echo "Error: '$REPLY' is not a valid choice. Please enter a number from 1 to 5 and try again." ;;
        esac
        echo
        REPLY=
    done
    PS3="#? "
}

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
            for (i = 1; i <= m; i++) line = line sprintf("%-" (w[i] + 2) "s", c[r, i])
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
    if ! compgen -G "$db_dir/*.meta" > /dev/null
    then
        return
    fi

    while true
    do
        read -r -p "Enter table name to select from: " table_name
        valid_name "$table_name"
        check=$?
        if [ $check -eq 0 ]
        then
            break
        fi
        name_error $check "$table_name"
    done

    meta_file="$db_dir/${table_name}.meta"
    data_file="$db_dir/${table_name}.data"

    if [ ! -s "$meta_file" ] || [ ! -f "$data_file" ]
    then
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
            if [ -z "$pk_index" ]
            then
                echo "Error: table '$table_name' has no Primary Key."
                return 1
            fi
            pk_name=$(awk -F: '$3 == "yes" { print $1 }' "$meta_file")
            read -r -p "Enter $pk_name value: " value

            VAL="$value" awk -F: -v c="$pk_index" '$c == ENVIRON["VAL"]' "$data_file" | printTable "$header"
            ;;
        3)
            while true
            do
                read -r -p "Enter column name: " col_name
                if grep -q "^${col_name}:" "$meta_file"
                then
                    break
                fi
                echo "Error: column '$col_name' does not exist in '$table_name'. Please try again."
            done

            col_index=$(awk -F: -v n="$col_name" '$1 == n { print NR }' "$meta_file")
            cut -d: -f"$col_index" "$data_file" | printTable "$col_name"
            ;;
        *)
            echo "Error: please choose 1, 2 or 3."
            ;;
    esac
}
