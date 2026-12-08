package MovieSystem.database

import std.convert.Parsable
import MovieSystem.exception.*
import std.collection.*
import std.database.sql.*

/*
 * JDBC 风格的 SQL 帮助函数。
 * 仓储层只写 SQL 与行映射，参数绑定、资源关闭、结果读取等样板代码集中在这里，
 * 使 Repository 的每个方法都能保持“一条 SQL + 一个映射函数”的形态。
 */

// 参数绑定：所有参数以字符串传入，由 MySQL 依据列类型隐式转换，避免驱动类型适配问题
public func bind(statement: Statement, args: Array<String>): Unit {
    for (i in 0..args.size) {
        statement.set<String>(i + 1, args[i])
    }
}

// 执行写语句，返回受影响行数
public func execute(c: Connection, sql: String, args: Array<String>): Int64 {
    let statement = c.prepareStatement(sql)
    try {
        bind(statement, args)
        statement.update().rowCount
    } finally {
        statement.close()
    }
}

// 执行查询并把第一行交给映射函数
public func queryOne<T>(c: Connection, sql: String, args: Array<String>, mapper: (QueryResult) -> T): ?T {
    let statement = c.prepareStatement(sql)
    try {
        bind(statement, args)
        let result = statement.query()
        try {
            if (result.next()) { Some(mapper(result)) } else { None }
        } finally {
            result.close()
        }
    } finally {
        statement.close()
    }
}

// 执行查询并映射全部行
public func queryList<T>(c: Connection, sql: String, args: Array<String>, mapper: (QueryResult) -> T): ArrayList<T> {
    let statement = c.prepareStatement(sql)
    try {
        bind(statement, args)
        let result = statement.query()
        try {
            let items = ArrayList<T>()
            while (result.next()) {
                items.add(mapper(result))
            }
            items
        } finally {
            result.close()
        }
    } finally {
        statement.close()
    }
}

// 取第一行第一列，NULL 由 SQL 侧 IFNULL 处理成空串
public func scalarText(c: Connection, sql: String, args: Array<String>): String {
    match (queryOne<String>(c, sql, args, { r => r.get<String>(1) })) {
        case Some(value) => value
        case None => ""
    }
}

// 取计数结果
public func scalarInt(c: Connection, sql: String, args: Array<String>): Int64 {
    Int64.parse(scalarText(c, sql, args))
}

// 插入后返回自增主键
public func insertId(c: Connection, sql: String, args: Array<String>): Int64 {
    execute(c, sql, args)
    scalarInt(c, "SELECT CAST(LAST_INSERT_ID() AS CHAR)", [])
}

// 读取字符串列
public func col(result: QueryResult, index: Int64): String { result.get<String>(index) }

// 读取整数列（SQL 侧已 CAST 为 CHAR，这里负责解析）
public func colInt(result: QueryResult, index: Int64): Int64 {
    Int64.parse(result.get<String>(index))
}

// 分页查询的通用偏移量计算，页码从 1 开始，pageSize 上限 100
public func offsetOf(page: Int64, pageSize: Int64): Int64 {
    if (page < 1 || pageSize < 1 || pageSize > 100) { throw validationError("分页参数错误") }
    (page - 1) * pageSize
}
