package MovieSystem.config

import std.convert.Parsable
import std.env.*

/*
 * 运行配置。
 * 所有可变项来自环境变量，代码中不出现真实口令；
 * 缺省值只用于本地开发，生产环境由部署系统注入。
 */
public class Config {
    public let appHost: String
    public let appPort: UInt16
    public let dbHost: String
    public let dbPort: String
    public let dbName: String
    public let dbUser: String
    public let dbPassword: String
    public let paymentMode: String
    public let expiryScanSeconds: Int64

    public init(appHost: String, appPort: UInt16, dbHost: String, dbPort: String, dbName: String,
                dbUser: String, dbPassword: String, paymentMode: String,
                expiryScanSeconds: Int64) {
        this.appHost = appHost
        this.appPort = appPort
        this.dbHost = dbHost
        this.dbPort = dbPort
        this.dbName = dbName
        this.dbUser = dbUser
        this.dbPassword = dbPassword
        this.paymentMode = paymentMode
        this.expiryScanSeconds = expiryScanSeconds
    }
}

// 读取环境变量，未设置时使用缺省值
public func envOr(name: String, fallback: String): String {
    for ((key, value) in getVariables()) {
        if (key == name) { return value }
    }
    fallback
}

func envInt(name: String, fallback: Int64): Int64 {
    let raw = envOr(name, "${fallback}")
    try { Int64.parse(raw) } catch (_: Exception) { fallback }
}

// 从环境变量装配配置，数据库账号口令必须显式提供
public func loadConfig(): Config {
    let user = envOr("DB_USER", "")
    let password = envOr("DB_PASSWORD", "")
    if (user.size == 0 || password.size == 0) { throw Exception("DB_USER / DB_PASSWORD 未配置") }
    var port: UInt16 = 8080
    try { port = UInt16.parse(envOr("APP_PORT", "8080")) } catch (_: Exception) { throw Exception("APP_PORT 配置错误") }
    Config(
        envOr("APP_HOST", "127.0.0.1"), port,
        envOr("DB_HOST", "127.0.0.1"), envOr("DB_PORT", "3306"), envOr("DB_NAME", "movie_system"),
        user, password, envOr("PAYMENT_MODE", "disabled"),
        envInt("EXPIRY_SCAN_SECONDS", 30)
    )
}
