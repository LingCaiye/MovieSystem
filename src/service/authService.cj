package MovieSystem.service

import MovieSystem.enums.*
import MovieSystem.utils.*
import MovieSystem.exception.*
import MovieSystem.database.*
import MovieSystem.dto.*
import MovieSystem.entity.*
import MovieSystem.repository.*

/*
 * 认证服务。
 * 负责注册、登录、令牌校验与当前用户查询；密码永不出现在返回值中。
 * 口令哈希使用 PBKDF2-HMAC-SHA256，迭代次数随用户记录保存。
 */

// 注册后返回的视图对象：只暴露必要字段
public class LoginResult {
    public let token: String
    public let expiresAt: String
    public let user: User

    public init(token: String, expiresAt: String, user: User) {
        this.token = token
        this.expiresAt = expiresAt
        this.user = user
    }
}

public class AuthService {
    private let db: Database
    private let users: UserRepository
    private let iterations: Int64 = 600000

    public init(db: Database, users: UserRepository) {
        this.db = db
        this.users = users
    }

    // 注册：格式校验 -> 生成随机盐 -> 事务内判重并写入，手机号唯一由数据库唯一索引最终保证
    public func register(request: RegisterRequest): User {
        let phone = checkPhone(request.phone)
        let password = checkPassword(request.password)
        let nickname = checkNickname(request.nickname)
        let salt = newSalt()
        let hash = hashPassword(password, salt, Int32(iterations))
        let userId = db.transaction<Int64>({ c =>
            if (users.existsPhone(c, phone)) {
                throw conflict("PHONE_EXISTS", "该手机号已注册")
            }
            users.insert(c, phone, hash, salt, iterations, nickname)
        })
        User(userId, phone, hash, salt, iterations, nickname, ROLE_CUSTOMER, USER_ENABLED)
    }

    // 登录：账号不存在时也执行一次哈希，避免通过响应时间枚举手机号
    public func login(request: LoginRequest): LoginResult {
        let phone = checkPhone(request.phone)
        let password = checkPassword(request.password)
        let account = db.connection<?User>({ c => users.findByPhone(c, phone) })
        let salt = match (account) {
            case Some(found) => found.salt
            case None => "00000000000000000000000000000000"
        }
        let rounds = match (account) {
            case Some(found) => Int32(found.iterations)
            case None => Int32(iterations)
        }
        let hash = hashPassword(password, salt, rounds)
        let user = match (account) {
            case Some(found) => found
            case None => throw ApiException(401u16, "INVALID_CREDENTIALS", "手机号或密码错误")
        }
        if (!equalHash(hash, user.passwordHash) || user.status != USER_ENABLED) {
            throw ApiException(401u16, "INVALID_CREDENTIALS", "手机号或密码错误")
        }
        let token = newSessionToken()
        let expiresAt = db.transaction<String>({ c => users.saveSession(c, token, user.userId) })
        LoginResult(token, expiresAt, user)
    }

    // 校验 Authorization 头并返回调用者身份；角色取数据库当前值，改动立即生效
    public func authenticate(authorization: String): Identity {
        let token = sessionToken(authorization)
        match (db.connection<?Identity>({ c => users.findIdentityByToken(c, token) })) {
            case Some(identity) => identity
            case None => throw authRequired("登录已过期，请重新登录")
        }
    }

    public func logout(authorization: String): Unit {
        let token = sessionToken(authorization)
        db.connection<Int64>({ c => users.deleteSession(c, token) })
        ()
    }

    private func sessionToken(authorization: String): String {
        let parts = authorization.split(" ")
        if (parts.size != 2 || parts[0] != "Bearer" || parts[1].size != 64) {
            throw authRequired("登录已过期，请重新登录")
        }
        parts[1]
    }

    // 查询当前登录用户的最新资料
    public func currentUser(identity: Identity): User {
        match (db.connection<?User>({ c => users.findById(c, identity.userId) })) {
            case Some(user) => user
            case None => throw authRequired("账号不存在或已停用")
        }
    }

    // 手机号：11 位数字且以 1 开头
    private func checkPhone(raw: String): String {
        if (raw.size != 11 || !raw.startsWith("1")) {
            throw validationError("手机号格式错误")
        }
        for (byte in raw.toArray()) {
            if (byte < 48 || byte > 57) { throw validationError("手机号格式错误") }
        }
        raw
    }

    // 口令：6~32 个字符（按 Unicode 码位计数），不允许 NUL
    private func checkPassword(raw: String): String {
        let length = raw.toRuneArray().size
        if (length < 6 || length > 32) { throw validationError("密码长度须为 6~32 位") }
        for (byte in raw.toArray()) {
            if (byte == 0) { throw validationError("密码含非法字符") }
        }
        raw
    }

    private func checkNickname(raw: String): String {
        let length = raw.toRuneArray().size
        if (length < 1 || length > 20) { throw validationError("昵称长度须为 1~20 个字符") }
        raw
    }
}
