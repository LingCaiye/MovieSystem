package MovieSystem.controller

import MovieSystem.utils.*
import stdx.encoding.json.*
import MovieSystem.entity.*
import MovieSystem.service.*
import MovieSystem.vo.*

/*
 * 管理控制器（需 Admin 角色）。
 * 路由层统一校验 Admin 权限，这里只需读取参数并调用管理服务。
 */
public class AdminController {
    private let admin: AdminService

    public init(admin: AdminService) {
        this.admin = admin
    }

    // ---------- 影片 ----------

    public func movies(rc: RequestContext): ApiResult {
        let result = admin.listMovies(rc.query("status", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { movie => movieJson(movie) }))
    }

    public func createMovie(rc: RequestContext): ApiResult {
        created(movieJson(admin.saveMovie(0, rc.json())))
    }

    public func updateMovie(rc: RequestContext): ApiResult {
        ok(movieJson(admin.saveMovie(rc.pathId(), rc.json())))
    }

    // ---------- 影院 ----------

    public func cinemas(rc: RequestContext): ApiResult {
        let result = admin.listCinemas(rc.query("city", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { cinema => cinemaJson(cinema) }))
    }

    public func createCinema(rc: RequestContext): ApiResult {
        created(cinemaJson(admin.saveCinema(0, rc.json())))
    }

    public func updateCinema(rc: RequestContext): ApiResult {
        ok(cinemaJson(admin.saveCinema(rc.pathId(), rc.json())))
    }

    // ---------- 影厅 ----------

    public func halls(rc: RequestContext): ApiResult {
        let halls = admin.listHalls(rc.queryId("cinemaId", 0))
        let items = JsonArray()
        for (hall in halls) {
            items.add(hallJson(hall))
        }
        let out = JsonObject()
        out.put("items", items)
        ok(out)
    }

    public func createHall(rc: RequestContext): ApiResult {
        created(hallJson(admin.saveHall(0, rc.json())))
    }

    public func updateHall(rc: RequestContext): ApiResult {
        ok(hallJson(admin.saveHall(rc.pathId(), rc.json())))
    }

    // ---------- 排片 ----------

    public func screenings(rc: RequestContext): ApiResult {
        let result = admin.listScreenings(rc.queryId("movieId", 0), rc.queryId("cinemaId", 0),
            rc.query("date", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { view => screeningJson(view) }))
    }

    public func createScreening(rc: RequestContext): ApiResult {
        created(screeningEntityJson(admin.saveScreening(0, rc.json())))
    }

    public func updateScreening(rc: RequestContext): ApiResult {
        ok(screeningEntityJson(admin.saveScreening(rc.pathId(), rc.json())))
    }

    // 删除场次：有任何订单历史时拒绝物理删除
    public func deleteScreening(rc: RequestContext): ApiResult {
        let id = rc.pathId()
        admin.deleteScreening(id)
        ok(idObject("screeningId", id))
    }

    // ---------- 订单与统计 ----------

    public func orders(rc: RequestContext): ApiResult {
        let result = admin.orderPage(rc.query("status", ""), rc.queryId("screeningId", 0),
            rc.query("dateFrom", ""), rc.query("dateTo", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { order => orderSummaryJson(order) }))
    }

    public func orderDetail(rc: RequestContext): ApiResult {
        ok(orderJson(admin.orderDetail(rc.pathId())))
    }

    // GET /api/v1/admin/statistics?dateFrom=2026-11-01&dateTo=2026-11-30
    public func statistics(rc: RequestContext): ApiResult {
        let stats = admin.statistics(rc.query("dateFrom", ""), rc.query("dateTo", ""),
            rc.queryId("cinemaId", 0))
        let out = JsonObject()
        out.put("screeningCount", JsonInt(stats.screeningCount))
        out.put("orderCount", JsonInt(stats.orderCount))
        out.put("ticketCount", JsonInt(stats.ticketCount))
        out.put("salesAmount", JsonString(formatYuan(stats.salesCents)))
        out.put("refundAmount", JsonString(formatYuan(stats.refundCents)))
        out.put("netAmount", JsonString(formatYuan(stats.salesCents - stats.refundCents)))
        out.put("refundTicketCount", JsonInt(stats.refundTicketCount))
        ok(out)
    }
}
