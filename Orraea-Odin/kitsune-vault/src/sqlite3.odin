package kitsune_vault

import "core:c"

when ODIN_OS == .Windows {
	foreign import sqlite3_lib "system:sqlite3.lib"
}

SQLITE_OK         :: 0
SQLITE_ERROR      :: 1
SQLITE_BUSY       :: 5
SQLITE_ROW        :: 100
SQLITE_DONE       :: 101

SQLITE_OPEN_READONLY  :: 0x00000001
SQLITE_OPEN_READWRITE :: 0x00000002
SQLITE_OPEN_CREATE    :: 0x00000004
SQLITE_OPEN_WAL       :: 0x00080000
SQLITE_OPEN_FULLMUTEX :: 0x00010000

SQLITE_STATIC    :: rawptr(uintptr(0))
SQLITE_TRANSIENT :: rawptr(~uintptr(0))

SQLite3_DB   :: struct {}
SQLite3_Stmt :: struct {}

@(default_calling_convention = "c")
foreign sqlite3_lib {
	sqlite3_libversion       :: proc() -> cstring ---
	sqlite3_open_v2          :: proc(filename: cstring, ppDb: ^^SQLite3_DB, flags: c.int, zVfs: cstring) -> c.int ---
	sqlite3_close_v2         :: proc(db: ^SQLite3_DB) -> c.int ---
	sqlite3_exec             :: proc(db: ^SQLite3_DB, sql: cstring, callback: rawptr, arg: rawptr, errmsg: ^cstring) -> c.int ---
	sqlite3_free             :: proc(ptr: rawptr) ---
	sqlite3_errmsg           :: proc(db: ^SQLite3_DB) -> cstring ---
	sqlite3_errcode          :: proc(db: ^SQLite3_DB) -> c.int ---
	sqlite3_extended_errcode :: proc(db: ^SQLite3_DB) -> c.int ---
	sqlite3_changes          :: proc(db: ^SQLite3_DB) -> c.int ---
	sqlite3_last_insert_rowid:: proc(db: ^SQLite3_DB) -> c.int64_t ---
	sqlite3_prepare_v2       :: proc(db: ^SQLite3_DB, zSql: cstring, nByte: c.int, ppStmt: ^^SQLite3_Stmt, pzTail: ^cstring) -> c.int ---
	sqlite3_step             :: proc(stmt: ^SQLite3_Stmt) -> c.int ---
	sqlite3_finalize         :: proc(stmt: ^SQLite3_Stmt) -> c.int ---
	sqlite3_reset            :: proc(stmt: ^SQLite3_Stmt) -> c.int ---
	sqlite3_clear_bindings   :: proc(stmt: ^SQLite3_Stmt) -> c.int ---
	sqlite3_bind_null        :: proc(stmt: ^SQLite3_Stmt, idx: c.int) -> c.int ---
	sqlite3_bind_int         :: proc(stmt: ^SQLite3_Stmt, idx: c.int, val: c.int) -> c.int ---
	sqlite3_bind_int64       :: proc(stmt: ^SQLite3_Stmt, idx: c.int, val: c.int64_t) -> c.int ---
	sqlite3_bind_double      :: proc(stmt: ^SQLite3_Stmt, idx: c.int, val: c.double) -> c.int ---
	sqlite3_bind_text        :: proc(stmt: ^SQLite3_Stmt, idx: c.int, val: cstring, n: c.int, destr: rawptr) -> c.int ---
	sqlite3_bind_blob        :: proc(stmt: ^SQLite3_Stmt, idx: c.int, val: rawptr, n: c.int, destr: rawptr) -> c.int ---
	sqlite3_column_type      :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> c.int ---
	sqlite3_column_int       :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> c.int ---
	sqlite3_column_int64     :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> c.int64_t ---
	sqlite3_column_double    :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> c.double ---
	sqlite3_column_text      :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> cstring ---
	sqlite3_column_blob      :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> rawptr ---
	sqlite3_column_bytes     :: proc(stmt: ^SQLite3_Stmt, col: c.int) -> c.int ---
}
