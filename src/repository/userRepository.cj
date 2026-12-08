package MovieSystem.repository

import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import MovieSystem.entity.*

/*
 * 用户与登录会话仓储接口。
 * 仓储只负责数据访问，不判断业务规则；事务边界由 Service 通过传入的 Connection 控制。
 */
public interface UserRepository {
    func findById(c: Connection, userId: Int64): ?User
    func findByPhone(c: Connection, phone: String): ?User
    func lockById(c: Connection, userId: Int64): ?User
    func insert(c: Connection, phone: String, passwordHash: String, salt: String, iterations: Int64, nickname: String): Int64
    func existsPhone(c: Connection, phone: String): Bool
    func saveSession(c: Connection, token: String, userId: Int64): String
    func findIdentityByToken(c: Connection, token: String): ?Identity
    func deleteSession(c: Connection, token: String): Int64
    func deleteExpiredSessions(c: Connection): Int64
}

// MySQL 实现：SQL 只出现在这一层，所有值均通过参数绑定
public class MySqlUserRepository <: UserRepository {
    private let columns = "SELECT CAST(user_id AS CHAR),phone,password_hash,salt,CAST(password_iterations AS CHAR)," +
        "nickname,role,status FROM t_user"

    private func map(r: QueryResult): User {
        User(colInt(r, 1), col(r, 2), col(r, 3), col(r, 4), colInt(r, 5), col(r, 6), col(r, 7), col(r, 8))
    }

    public func findById(c: Connection, userId: Int64): ?User {
        queryOne<User>(c, columns + " WHERE user_id=?", ["${userId}"], { r => map(r) })
    }

    public func findByPhone(c: Connection, phone: String): ?User {
        queryOne<User>(c, columns + " WHERE phone=?", [phone], { r => map(r) })
    }

    // 锁用户行：串行化同一用户的并发下单，从而可靠地限制待支付订单数量
    public func lockById(c: Connection, userId: Int64): ?User {
        queryOne<User>(c, columns + " WHERE user_id=? FOR UPDATE", ["${userId}"], { r => map(r) })
    }

    public func insert(c: Connection, phone: String, passwordHash: String, salt: String,
                       iterations: Int64, nickname: String): Int64 {
        insertId(c, "INSERT INTO t_user(phone,password_hash,salt,password_iterations,nickname,role,status)" +
            " VALUES(?,?,?,?,?,'Customer','Enabled')", [phone, passwordHash, salt, "${iterations}", nickname])
    }

    public func existsPhone(c: Connection, phone: String): Bool {
        scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_user WHERE phone=?", [phone]) > 0
    }

    // 登录成功后写入会话，数据库只保存令牌摘要；返回会话过期时间
    public func saveSession(c: Connection, token: String, userId: Int64): String {
        execute(c, "INSERT INTO t_session(token_hash,user_id,expires_at) VALUES(SHA2(?,256),?,NOW(3)+INTERVAL 2 HOUR)",
            [token, "${userId}"])
        scalarText(c, "SELECT DATE_FORMAT(expires_at,'%Y-%m-%dT%H:%i:%s+08:00') FROM t_session" +
            " WHERE token_hash=SHA2(?,256)", [token])
    }

    // 校验令牌：同时检查有效期与用户启用状态，角色取数据库当前值
    public func findIdentityByToken(c: Connection, token: String): ?Identity {
        queryOne<Identity>(c, "SELECT CAST(u.user_id AS CHAR),u.role FROM t_session s" +
            " JOIN t_user u ON u.user_id=s.user_id" +
            " WHERE s.token_hash=SHA2(?,256) AND s.expires_at>NOW(3) AND u.status='Enabled'",
            [token], { r => Identity(colInt(r, 1), col(r, 2)) })
    }

    public func deleteSession(c: Connection, token: String): Int64 {
        execute(c, "DELETE FROM t_session WHERE token_hash=SHA2(?,256)", [token])
    }

    public func deleteExpiredSessions(c: Connection): Int64 {
        execute(c, "DELETE FROM t_session WHERE expires_at<=NOW(3) LIMIT 500", [])
    }
}
