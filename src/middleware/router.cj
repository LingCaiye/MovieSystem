package MovieSystem.middleware

import MovieSystem.utils.*
import MovieSystem.exception.*
import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import stdx.encoding.json.*
import stdx.net.http.*
import MovieSystem.controller.*
import MovieSystem.entity.*
import MovieSystem.service.*

/*
 * 路由与统一响应（应用层入口）。
 *
 * 服务入口将请求转发到这里。为支持 /orders/{id} 这类
 * 带参路由，因此这里实现一层轻量 Router：
 *   1. 按“方法 + 完整路径分段”匹配，{id} 表示数字主键；
 *   2. 统一处理鉴权（public / user / admin 三档）、404 与 405；
 *   3. 统一包装 {code, message, data, traceId, serverTime} 响应；
 *   4. 统一把业务异常、SQL 异常和未知异常映射为稳定错误码。
 */

type Handler = (RequestContext) -> ApiResult

class Route {
    let verb: String
    let segments: Array<String>
    let access: String
    let handler: Handler

    init(verb: String, path: String, access: String, handler: Handler) {
        this.verb = verb
        this.segments = ("/api/v1" + path).split("/")
        this.access = access
        this.handler = handler
    }

    // 分段数量一致且固定段全部相等；{id} 段匹配任意非空值
    func matches(path: Array<String>): Bool {
        if (path.size != segments.size) { return false }
        for (i in 0..segments.size) {
            if (segments[i] == "{id}") {
                if (path[i] == "") { return false }
                continue
            }
            if (segments[i] != path[i]) { return false }
        }
        true
    }

    // 收集路径参数
    func captures(path: Array<String>): ArrayList<(String, String)> {
        let out = ArrayList<(String, String)>()
        for (i in 0..segments.size) {
            if (segments[i] == "{id}") {
                out.add(("id", path[i]))
            }
        }
        out
    }
}

public class Router {
    private let db: Database
    private let authService: AuthService
    private let authController: AuthController
    private let movieController: MovieController
    private let screeningController: ScreeningController
    private let orderController: OrderController
    private let adminController: AdminController
    private let routes: ArrayList<Route> = ArrayList<Route>()

    public init(db: Database, authService: AuthService, authController: AuthController,
                movieController: MovieController, screeningController: ScreeningController,
                orderController: OrderController, adminController: AdminController) {
        this.db = db
        this.authService = authService
        this.authController = authController
        this.movieController = movieController
        this.screeningController = screeningController
        this.orderController = orderController
        this.adminController = adminController
        registerRoutes()
    }

    // 路由表：集中声明接口，便于与接口设计文档逐条核对
    private func registerRoutes(): Unit {
        // 健康检查
        add("GET", "/health/live", "public", { _ => ok(flagJson("live")) })
        add("GET", "/health/ready", "public", { _ =>
            db.connection<String>({ c => scalarText(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_user WHERE 1=0", []) })
            ok(flagJson("ready"))
        })

        // 认证
        add("POST", "/auth/register", "public", { rc => authController.register(rc) })
        add("POST", "/auth/login", "public", { rc => authController.login(rc) })
        add("GET", "/auth/me", "user", { rc => authController.me(rc) })
        add("POST", "/auth/logout", "user", { rc => authController.logout(rc) })

        // 影片、影院、场次（公开只读）
        add("GET", "/movies", "public", { rc => movieController.list(rc) })
        add("GET", "/movies/{id}", "public", { rc => movieController.detail(rc) })
        add("GET", "/cinemas", "public", { rc => movieController.cinemas(rc) })
        add("GET", "/screenings", "public", { rc => screeningController.list(rc) })
        add("GET", "/screenings/{id}/seats", "public", { rc => screeningController.seats(rc) })

        // 订单（需登录）
        add("POST", "/orders", "user", { rc => orderController.create(rc) })
        add("GET", "/orders", "user", { rc => orderController.list(rc) })
        add("GET", "/orders/{id}", "user", { rc => orderController.detail(rc) })
        add("POST", "/orders/{id}/pay", "user", { rc => orderController.pay(rc) })
        add("POST", "/orders/{id}/cancel", "user", { rc => orderController.cancel(rc) })
        add("POST", "/orders/{id}/refund", "user", { rc => orderController.refund(rc) })

        // 管理（需 Admin）
        add("GET", "/admin/movies", "admin", { rc => adminController.movies(rc) })
        add("POST", "/admin/movies", "admin", { rc => adminController.createMovie(rc) })
        add("PATCH", "/admin/movies/{id}", "admin", { rc => adminController.updateMovie(rc) })
        add("POST", "/admin/movies/{id}", "admin", { rc => adminController.updateMovie(rc) })
        add("GET", "/admin/cinemas", "admin", { rc => adminController.cinemas(rc) })
        add("POST", "/admin/cinemas", "admin", { rc => adminController.createCinema(rc) })
        add("PATCH", "/admin/cinemas/{id}", "admin", { rc => adminController.updateCinema(rc) })
        add("POST", "/admin/cinemas/{id}", "admin", { rc => adminController.updateCinema(rc) })
        add("GET", "/admin/halls", "admin", { rc => adminController.halls(rc) })
        add("POST", "/admin/halls", "admin", { rc => adminController.createHall(rc) })
        add("PATCH", "/admin/halls/{id}", "admin", { rc => adminController.updateHall(rc) })
        add("POST", "/admin/halls/{id}", "admin", { rc => adminController.updateHall(rc) })
        add("GET", "/admin/screenings", "admin", { rc => adminController.screenings(rc) })
        add("POST", "/admin/screenings", "admin", { rc => adminController.createScreening(rc) })
        add("PATCH", "/admin/screenings/{id}", "admin", { rc => adminController.updateScreening(rc) })
        add("POST", "/admin/screenings/{id}", "admin", { rc => adminController.updateScreening(rc) })
        add("DELETE", "/admin/screenings/{id}", "admin", { rc => adminController.deleteScreening(rc) })
        add("GET", "/admin/orders", "admin", { rc => adminController.orders(rc) })
        add("GET", "/admin/orders/{id}", "admin", { rc => adminController.orderDetail(rc) })
        add("GET", "/admin/statistics", "admin", { rc => adminController.statistics(rc) })
    }

    private func add(verb: String, path: String, access: String, handler: Handler): Unit {
        routes.add(Route(verb, path, access, handler))
    }

    // 请求入口：匹配 -> 鉴权 -> 执行 -> 统一捕获异常并写响应
    public func handle(ctx: HttpContext): Unit {
        let traceId = randomHex(16)
        let path = ctx.request.url.rawPath.split("/")
        try {
            var allowed = ""
            for (route in routes) {
                if (!route.matches(path)) { continue }
                if (route.verb != ctx.request.method) {
                    allowed = if (allowed == "") { route.verb } else { allowed + ", " + route.verb }
                    continue
                }
                let request = RequestContext(ctx, traceId, route.captures(path))
                if (route.access != "public") {
                    let identity = authService.authenticate(ctx.request.headers.getFirst("Authorization") ?? "")
                    if (route.access == "admin" && !identity.isAdmin()) {
                        throw forbidden("当前账号没有操作权限")
                    }
                    request.identity = Some(identity)
                }
                let result = route.handler(request)
                respond(ctx, result.status, "OK", "成功", result.data, traceId)
                return
            }
            if (allowed != "") {
                ctx.responseBuilder.header("Allow", allowed)
                throw ApiException(405u16, "METHOD_NOT_ALLOWED", "请求方法不受支持")
            }
            throw notFound("接口不存在")
        } catch (error: ApiException) {
            respond(ctx, error.status, error.code, error.detail, JsonNull(), traceId)
        } catch (_: SqlException) {
            logError("database_error traceId=${traceId}")
            respond(ctx, 503u16, "DATABASE_UNAVAILABLE", "服务暂不可用，请稍后重试", JsonNull(), traceId)
        } catch (_: Exception) {
            logError("internal_error traceId=${traceId}")
            respond(ctx, 500u16, "INTERNAL_ERROR", "处理失败，请稍后查看结果", JsonNull(), traceId)
        }
    }

    // 统一响应封装；serverTime 取数据库当前时间，客户端据此校准倒计时
    private func respond(ctx: HttpContext, status: UInt16, code: String, message: String,
                         data: JsonValue, traceId: String): Unit {
        var serverTime = ""
        try {
            serverTime = db.connection<String>({ c =>
                scalarText(c, "SELECT DATE_FORMAT(NOW(3),'%Y-%m-%dT%H:%i:%s+08:00')", [])
            })
        } catch (_: Exception) {
            serverTime = ""
        }
        let body = JsonObject()
        body.put("code", JsonString(code))
        body.put("message", JsonString(message))
        body.put("data", data)
        body.put("traceId", JsonString(traceId))
        body.put("serverTime", JsonString(serverTime))
        ctx.responseBuilder.status(status)
            .header("Content-Type", "application/json; charset=utf-8")
            .header("Cache-Control", "no-store")
            .body(body.toString())
        ()
    }
}

// 健康检查布尔响应
func flagJson(name: String): JsonValue {
    let out = JsonObject()
    out.put(name, JsonBool(true))
    out
}
