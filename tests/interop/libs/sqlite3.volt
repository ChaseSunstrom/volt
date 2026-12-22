// SQLite, as installed (sqlite3.h; link with -lsqlite3): an in-memory database, bound parameters
// (SQLITE_TRANSIENT is a macro casting -1 to a function pointer), rows by a callback and by steps
use std::io;
use { "sqlite3.h" } as sql;

extern "C" fn row(data: void*, n: i32, values: cstr?*, names: cstr?*) -> i32 {
    val rows = @cast<i32*>(data);
    *rows += 1;
    std::println("{}={} {}={}", *names ?? "", *values ?? "null", *(names + 1) ?? "", *(values + 1) ?? "null");
    return 0;
}

fn main() -> void {
    var db: sql::sqlite3* = null;
    std::println("{}", sql::sqlite3_open(":memory:", &db) == sql::SQLITE_OK);
    sql::sqlite3_exec(db, "create table t(name text, n integer)", null, null, null);
    var st: sql::sqlite3_stmt* = null;
    sql::sqlite3_prepare_v2(db, "insert into t values (?1, ?2)", -1, &st, null);
    val names: cstr[2] = { "ann", "bo" };
    for (name, k) in names {
        sql::sqlite3_bind_text(st, 1, name, -1, sql::SQLITE_TRANSIENT);
        sql::sqlite3_bind_int(st, 2, @cast<i32>(k) * 10 + 1);
        std::println("{}", sql::sqlite3_step(st) == sql::SQLITE_DONE);
        sql::sqlite3_reset(st);
    }
    sql::sqlite3_finalize(st);
    var rows: i32 = 0;
    sql::sqlite3_exec(db, "select name, n from t order by n", row, &rows, null);
    std::println("{} rows", rows);
    sql::sqlite3_prepare_v2(db, "select sum(n), avg(n), max(name) from t", -1, &st, null);
    if (sql::sqlite3_step(st) == sql::SQLITE_ROW) {
        std::println("{} {} {}", sql::sqlite3_column_int64(st, 0), sql::sqlite3_column_double(st, 1), @cast<cstr>(sql::sqlite3_column_text(st, 2)));
    }
    sql::sqlite3_finalize(st);
    std::println("{}", sql::sqlite3_exec(db, "select nothing", null, null, null) == sql::SQLITE_ERROR);
    sql::sqlite3_close(db);
}
