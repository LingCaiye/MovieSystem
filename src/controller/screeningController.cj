package MovieSystem.controller

import MovieSystem.service.*
import MovieSystem.vo.*

/*
 * 场次与座位图控制器（用户侧，只读）。
 */
public class ScreeningController {
    private let screenings: ScreeningService

    public init(screenings: ScreeningService) {
        this.screenings = screenings
    }

    // GET /api/v1/screenings?movieId=1&cinemaId=1&date=2026-11-05
    public func list(rc: RequestContext): ApiResult {
        let result = screenings.list(rc.queryId("movieId", 0), rc.queryId("cinemaId", 0),
            rc.query("date", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { view => screeningJson(view) }))
    }

    // GET /api/v1/screenings/{id}/seats
    public func seats(rc: RequestContext): ApiResult {
        ok(seatMapJson(screenings.seatMap(rc.pathId())))
    }
}
