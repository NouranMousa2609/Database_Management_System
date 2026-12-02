#!/usr/bin/env bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_ROOT="$SCRIPT_DIR/databases"

validate_name() {
    local name="$1"
    [[ "$name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]
}

db_name="${1:-}"
if [[ -z "$db_name" ]]; then
    read -rp "Enter target database name: " db_name
fi

db_dir="$DB_ROOT/$db_name"

if [[ ! -d "$db_dir" ]]; then
    echo "Error: Database '$db_name' does not exist in $DB_ROOT."
    exit 1
fi

read -rp "Enter table name: " table_name
if ! validate_name "$table_name"; then
    echo "Error: Invalid table name. Start with a letter or '_' and use only letters, numbers, or '_'."
    exit 1
fi

meta_file="$db_dir/${table_name}.meta"
data_file="$db_dir/${table_name}.data"

if [[ -e "$meta_file" || -e "$data_file" ]]; then
    echo "Error: Table '$table_name' already exists in '$db_name'."
    exit 1
fi

read -rp "Enter number of columns: " col_count
if ! [[ "$col_count" =~ ^[1-9][0-9]*$ ]]; then
    echo "Error: Number of columns must be a positive integer."
    exit 1
fi

: > "$meta_file"
: > "$data_file"

for (( i = 1; i <= col_count; i++ )); do
    while true; do
        read -rp "Column $i name: " col_name
        if ! validate_name "$col_name"; then
            echo "Invalid column name. Use letters, numbers, and '_' (cannot start with a digit)."
        elif grep -q "^${col_name}:" "$meta_file"; then
            echo "Column '$col_name' already exists in '$table_name'."
        else
            break
        fi
    done

    while true; do
        read -rp "Column '$col_name' datatype (int/string): " col_type
        if [[ "$col_type" == "int" || "$col_type" == "string" ]]; then
            break
        fi
        echo "Invalid datatype. Choose 'int' or 'string'."
    done

    pk_flag="no"
    if [[ "$i" -eq 1 ]]; then
        while true; do
            read -rp "Set '$col_name' as Primary Key? (y/n) [default: y]: " pk_choice
            pk_choice="${pk_choice:-y}"
            case "$pk_choice" in
                y|Y) pk_flag="yes"; break ;;
                n|N) pk_flag="no"; break ;;
                *)   echo "Enter y or n." ;;
            esac
        done
    fi

    printf "%s:%s:%s\n" "$col_name" "$col_type" "$pk_flag" >> "$meta_file"
done

echo "Table '$table_name' created successfully in '$db_name'."
