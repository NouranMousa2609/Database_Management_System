# BashDB – Shell Script Database Management System

A lightweight, file-based Database Management System (DBMS) built entirely using Bash Shell Scripting.

BashDB provides an interactive command-line interface that allows users to create and manage databases, define tables, and perform basic CRUD operations without requiring an external database server.

---

## Table of Contents

- [Features](#features)
- [Requirements](#requirements)
- [Getting Started](#getting-started)
- [Usage](#usage)
- [Data Validation Rules](#data-validation-rules)
- [How Data Is Stored](#how-data-is-stored)
- [Project Structure](#project-structure)
- [Limitations](#limitations)
- [Author](#author)

---

## Features

**Database operations**

- Create, list, connect to, and drop databases
- Case-insensitive database names (`School` and `school` are the same database)
- Confirmation prompt before dropping a database

**Table operations**

- **Create Table**: define 1 to 100 columns, each with a datatype (`int` or `string`) and an optional single Primary Key
- **List Tables**: show all tables in the connected database
- **Insert**: add one or more rows in a single session, with per-column validation
- **Select**: display the whole table, a single row by Primary Key, or a specific column, rendered as an aligned table
- **Update**: pick a record (by Primary Key, or by row number if the table has none), edit one or more columns, preview the result, then confirm before saving
- **Delete**: remove records by Primary Key, by column value, or all records, with a preview and confirmation
- **Drop Table**: remove a table and its data after confirmation

**Quality and safety**

- Strict input validation for names and values, with clear error messages
- Primary Key uniqueness enforced (case-insensitive), and `NULL` rejected for Primary Keys
- Safe writes: updates and deletes go through a temporary file that replaces the original, so a failed write does not corrupt data
- Friendly navigation: type `/q` to cancel any prompt, press `Ctrl-D` to cancel input, and press `Ctrl-C` to exit cleanly

**Two interfaces**

- Command-line menu (`main`)
- Zenity GUI (`main_gui.sh`) that reuses the same validation and storage format



## Requirements

- Linux with **Bash 4.0 or later**
- Standard GNU tools: `awk`, `cut`, `tail`, `tr`, `mktemp`, `chmod`
- [Zenity](https://help.gnome.org/users/zenity/stable/) (only for the GUI version)

Install Zenity if needed:

```bash
# Fedora / RHEL
sudo dnf install zenity

# Debian / Ubuntu
sudo apt install zenity
```

---

## Getting Started

```bash
# 1. Clone the repository
git clone https://github.com/NouranMousa2609/Database_Management_System.git
cd Database_Management_System

# 2. Make the scripts executable
chmod +x main zenity_gui.sh

# 3. Run the command-line interface
./main

# ...or the graphical interface
./main_gui.sh
```

The `databases/` folder is created automatically on first run.

---

## Usage

### Main menu

```
1) Create Database
2) List Databases
3) Connect To Database
4) Drop Database
5) Exit
```

### Table menu (after connecting to a database)

```
1) Create Table
2) List Tables
3) Insert into Table
4) Select From Table
5) Update Table
6) Delete Records
7) Drop Table
8) Back To Main Menu
```

## Project Structure

```
Database_Management_System/
├── main                 # CLI entry point and main menu
├── zenity_gui.sh        # Zenity graphical interface
├── Scripts/
│   ├── database         # Database operations (create, list, connect, drop)
│   └── table.sh         # Table operations and the table menu
├── Validation/
│   └── validate         # Shared validation, input helpers, and storage utilities
├── databases/           # Created at runtime; stores all user databases
└── README.md
```

---

## Limitations

- Supports only the `int` and `string` datatypes
- One Primary Key per table (no composite keys), and no foreign keys or joins
- No SQL parser: all operations go through menus
- No concurrency control, so it is intended for a single user at a time
- Values cannot contain the `:` character

---

## Author

**Nouran Mousa**
GitHub: [@NouranMousa2609](https://github.com/NouranMousa2609)


**Mena Emad**
GitHub: [@MenaEmad191] (https://github.com/MenaEmad191)
