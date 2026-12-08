package MovieSystem

import MovieSystem.utils.*
import MovieSystem.database.*
import std.sync.*
import stdx.net.http.*
import MovieSystem.config.*

/*
 * 服务入口。
 * 启动顺序：读取配置 -> 连接数据库并校验 -> 装配依赖与路由 ->
 * 启动清理任务 -> 监听端口。
 * 停机时先停止接收请求，再通知清理任务退出，最后关闭连接池。
 */
class ApplicationDistributor <: HttpRequestDistributor {
    private let handler: HttpRequestHandler

    public init(app: Application) {
        handler = FuncHandler({ ctx => app.router.handle(ctx) })
    }

    public func register(path: String, handler: HttpRequestHandler): Unit {
        throw HttpException("Register application routes in Router")
    }

    public func distribute(path: String): HttpRequestHandler {
        handler
    }
}

main(): Int64 {
    let config = loadConfig()
    let app = Application(config)
    try {
        // 启动自检：数据库不可达时不对外提供服务
        app.db.connection<String>({ c =>
            let probe = scalarText(c, "SELECT CAST(? AS CHAR)", ["1"])
            if (probe != "1") { throw Exception("MySQL 参数绑定自检失败") }
            scalarText(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_movie WHERE 1=0", [])
        })
        let server = ServerBuilder()
            .addr(config.appHost)
            .port(config.appPort)
            .readHeaderTimeout(Duration.second * 8)
            .distributor(ApplicationDistributor(app))
            .build()

        let stopping = AtomicBool(false)
        let worker = spawn {
            app.expiryJob.run(stopping)
        }
        try {
            logInfo("MovieSystem listening on ${config.appHost}:${config.appPort}")
            server.serve()
        } finally {
            stopping.store(true)
            worker.get()
            logInfo("MovieSystem stopped")
        }
        0
    } catch (error: Exception) {
        logError("startup_failed ${error}")
        1
    } finally {
        app.db.close()
    }
}
