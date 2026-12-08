package MovieSystem.database

import std.database.sql.*
import mariadb.cdbc.*
import MovieSystem.config.*

/*
 * 数据库访问基础设施。
 *
 * 设计要点：
 * 1. 连接池由驱动的数据源管理，一处创建、全局复用；
 * 2. connection() 借出连接并在 finally 归还，保证异常路径也不会泄漏连接；
 * 3. transaction() 在同一个连接上显式开启事务，仓储层的所有方法都接收外部传入的
 *    Connection，从而让一次业务操作的全部 SQL 落在同一事务中；
 * 4. 每个连接建立后统一会话时区、字符集、隔离级别与锁等待上限。
 */
public class Database {
    private let source: Datasource
    private let config: Config

    public init(config: Config) {
        let pool = PooledDatasource(DatasourceImpl())
        pool.setOption("host", config.dbHost)
        pool.setOption("port", config.dbPort)
        pool.setOption("username", config.dbUser)
        pool.setOption("password", config.dbPassword)
        pool.setOption("database", config.dbName)
        pool.maxSize = 20
        pool.maxIdleSize = 10
        this.source = pool
        this.config = config
    }

    // 借出一条连接执行只读或单条写操作
    public func connection<T>(action: (Connection) -> T): T {
        let connection = source.connect()
        try {
            prepare(connection)
            action(connection)
        } finally {
            connection.close()
        }
    }

    // 在同一连接上执行一个事务；业务异常与 SQL 异常都会触发回滚
    public func transaction<T>(action: (Connection) -> T): T {
        connection<T>({ c =>
            let transaction = c.createTransaction()
            transaction.begin()
            try {
                let result = action(c)
                transaction.commit()
                result
            } catch (error: Exception) {
                try { transaction.rollback() } catch (_: Exception) { () }
                throw error
            }
        })
    }

    // 会话级设置：避免依赖客户端默认值导致时间与字符集不一致
    private func prepare(c: Connection): Unit {
        execute(c, "SET NAMES utf8mb4", [])
        execute(c, "SET time_zone = '+08:00'", [])
        execute(c, "SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED", [])
        execute(c, "SET SESSION innodb_lock_wait_timeout = 2", [])
    }

    public func paymentMode(): String { config.paymentMode }

    public func close(): Unit { source.close() }
}
