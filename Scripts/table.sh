#! /usr/bin/bash

createTable() {
    local db_dir="$DB_ROOT/$selectedDb"
    local table_name meta_file data_file col_count col_name col_type pk_choice pk_flag check i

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
        if [[ "$i" -eq 1 ]]; then
            while true; do
                read -rp "Set '$col_name' as Primary Key? (y/n) [default: y]: " pk_choice
                pk_choice="${pk_choice:-y}"
                if valid_yn "$pk_choice"; then
                    [[ "$pk_choice" =~ ^[yY]$ ]] && pk_flag="yes"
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

tableMenu() {
    PS3="Table menu> "
    select choice in "Create Table" "List Tables" "Back To Main Menu"
    do
        case $choice in
            "Create Table")      createTable ;;
            "List Tables")       listTables ;;
            "Back To Main Menu") break ;;
            *) echo "Error: '$REPLY' is not a valid choice. Please enter a number from 1 to 3 and try again." ;;
        esac
        echo
        REPLY=
    done
    PS3="#? "
}
