package MovieSystem.service

import MovieSystem.enums.*
import MovieSystem.utils.*
import MovieSystem.exception.*
import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import stdx.encoding.json.*
import MovieSystem.common.*
import MovieSystem.entity.*
import MovieSystem.repository.*

/*
 * 管理服务：基础资料维护、排片管理、跨用户订单检索与票房统计。
 * 所有方法都要求 Controller 先完成 Admin 鉴权；
 * 写操作使用乐观锁版本号，排片写入先锁影厅行，避免同影厅时间重叠。
 */
public class AdminService {
    private let db: Database
    private let movies: MovieRepository
    private let cinemas: CinemaRepository
    private let halls: HallRepository
    private let screenings: ScreeningRepository
    private let orders: OrderRepository

    public init(db: Database, movies: MovieRepository, cinemas: CinemaRepository, halls: HallRepository,
                screenings: ScreeningRepository, orders: OrderRepository) {
        this.db = db
        this.movies = movies
        this.cinemas = cinemas
        this.halls = halls
        this.screenings = screenings
        this.orders = orders
    }

    // ---------- 影片 ----------

    // id 为 0 表示新增，否则按乐观锁版本更新
    public func saveMovie(movieId: Int64, body: JsonObject): Movie {
        let title = text(body, "title")
        if (title.toRuneArray().size > 60) { throw validationError("片名过长") }
        let duration = integer(body, "duration", 0)
        if (duration < 60 || duration > 300) { throw validationError("片长须为 60~300 分钟") }
        let rating = text(body, "rating")
        let ratingValue = parseYuan(rating)
        if (ratingValue < 0 || ratingValue > 1000) { throw validationError("评分须为 0.0~10.0") }
        let poster = text(body, "posterUrl")
        if (!poster.startsWith("https://") && !poster.startsWith("/")) {
            throw validationError("海报地址须为 https 地址或站内路径")
        }
        let status = optionalText(body, "status")
        let finalStatus = if (status == "") { if (movieId == 0) { MOVIE_COMING } else { status } } else { status }
        if (movieId > 0 && finalStatus == "") { throw validationError("status 不能为空") }
        if (finalStatus != MOVIE_COMING && finalStatus != MOVIE_ON_SHOW && finalStatus != MOVIE_OFFLINE) {
            throw validationError("status 只允许 Coming、OnShow、Offline")
        }
        let releaseDate = checkDate(text(body, "releaseDate"), "releaseDate")
        let draft = Movie(movieId, title, poster, duration, text(body, "genre"), rating, releaseDate,
            text(body, "director"), text(body, "actors"), text(body, "synopsis"), finalStatus, 1)
        db.transaction<Movie>({ c =>
            if (movieId == 0) {
                let newId = movies.insert(c, draft)
                readMovie(c, movies, newId)
            } else {
                let version = integer(body, "version", 0)
                if (version < 1) { throw validationError("更新影片需要 version") }
                if (!movies.update(c, draft, version)) {
                    throw conflict("VERSION_CONFLICT", "影片已被修改，请刷新后重试")
                }
                readMovie(c, movies, movieId)
            }
        })
    }

    // ---------- 影院 ----------

    public func saveCinema(cinemaId: Int64, body: JsonObject): Cinema {
        let draft = Cinema(cinemaId, text(body, "name"), text(body, "address"), text(body, "phone"),
            text(body, "city"), 1)
        if (draft.name.toRuneArray().size > 40) { throw validationError("影院名称过长") }
        db.transaction<Cinema>({ c =>
            if (cinemaId == 0) {
                readCinema(c, cinemas, cinemas.insert(c, draft))
            } else {
                let version = integer(body, "version", 0)
                if (version < 1) { throw validationError("更新影院需要 version") }
                if (!cinemas.update(c, draft, version)) {
                    throw conflict("VERSION_CONFLICT", "影院已被修改，请刷新后重试")
                }
                readCinema(c, cinemas, cinemaId)
            }
        })
    }

    // ---------- 影厅 ----------

    public func listHalls(cinemaId: Int64): ArrayList<Hall> {
        if (cinemaId < 1) { throw validationError("cinemaId 必填") }
        db.connection<ArrayList<Hall>>({ c => halls.listByCinema(c, cinemaId) })
    }

    // 布局参数既接受 JSON 字符串，也接受 JSON 数组（与 hallJson 返回格式一致）
    private func layoutText(body: JsonObject): String {
        try {
            body["seatLayout"].asString().getValue()
        } catch (_: Exception) {
            body["seatLayout"].toString()
        }
    }

    // 布局变更只影响之后新建的场次，已有场次沿用创建时的快照
    public func saveHall(hallId: Int64, body: JsonObject): Hall {
        let layoutTextValue = layoutText(body)
        parseLayout(layoutTextValue)
        let draft = Hall(hallId, integer(body, "cinemaId", 0), text(body, "name"), layoutTextValue, 1)
        if (draft.cinemaId < 1) { throw validationError("cinemaId 必填") }
        db.transaction<Hall>({ c =>
            if (hallId == 0) {
                readHall(c, halls, halls.insert(c, draft))
            } else {
                let version = integer(body, "version", 0)
                if (version < 1) { throw validationError("更新影厅需要 version") }
                if (!halls.update(c, draft, version)) {
                    throw conflict("VERSION_CONFLICT", "影厅已被修改，请刷新后重试")
                }
                readHall(c, halls, hallId)
            }
        })
    }

    // ---------- 排片 ----------

    public func listScreenings(movieId: Int64, cinemaId: Int64, date: String,
                               page: Int64, pageSize: Int64): PageResult<ScreeningView> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        let safeDate = checkDate(date, "date")
        db.connection<PageResult<ScreeningView>>({ c =>
            screenings.page(c, movieId, cinemaId, safeDate, true, safePage, safeSize)
        })
    }

    public func saveScreening(screeningId: Int64, body: JsonObject): Screening {
        if (screeningId == 0) { return createScreening(body) }
        updateScreening(screeningId, body)
    }

    private func validateSlot(c: Connection, body: JsonObject, hall: Hall, start: String): Unit {
        let cinemaId = optionalText(body, "cinemaId")
        if (cinemaId != "" && parseId(cinemaId) != hall.cinemaId) {
            throw validationError("所选影厅不属于当前影院，请重新选择")
        }
        if (scalarInt(c, "SELECT CAST(IF(CAST(? AS DATETIME)>NOW(3),1,0) AS CHAR)", [start]) != 1) {
            throw validationError("开场时间已过，请选择未来的北京时间")
        }
    }

    private func createScreening(body: JsonObject): Screening {
        let movieId = parseId(text(body, "movieId"))
        let hallId = parseId(text(body, "hallId"))
        let startTime = checkDateTime(text(body, "startTime"), "startTime")
        let priceCents = parseYuan(text(body, "basePrice"))
        if (priceCents < 1 || priceCents > 99999) { throw validationError("票价须在 0.01~999.99 元之间") }
        let language = text(body, "language")
        let screenType = text(body, "screenType")
        if (screenType != "2D" && screenType != "3D" && screenType != "IMAX") {
            throw validationError("screenType 只允许 2D、3D、IMAX")
        }
        db.transaction<Screening>({ c =>
            let hall = match (halls.lockById(c, hallId)) {
                case Some(found) => found
                case None => throw notFound("影厅不存在")
            }
            validateSlot(c, body, hall, startTime)
            let movie = readMovie(c, movies, movieId)
            if (movie.status == MOVIE_OFFLINE) { throw conflict("INVALID_STATE", "影片已下架，无法排片") }
            // 结束时间 = 开场 + 片长 + 10 分钟清场，全部由数据库时间函数计算
            let endTime = scalarText(c,
                "SELECT DATE_FORMAT(DATE_ADD(?,INTERVAL ? MINUTE),'%Y-%m-%d %H:%i:%s')",
                [startTime, "${movie.duration + 10}"])
            if (screenings.hasConflict(c, hallId, startTime, endTime, 0)) {
                throw conflict("SCHEDULE_CONFLICT", "该影厅此时段已有排片")
            }
            let newId = screenings.insert(c, Screening(0, movieId, hallId, startTime, endTime, priceCents,
                language, screenType, SCREENING_OPEN, hall.seatLayout, 1, 1))
            match (screenings.findById(c, newId)) {
                case Some(saved) => saved
                case None => throw notFound("场次创建失败")
            }
        })
    }

    // 只提交 status 与 version 表示停售；提交完整字段表示改排片
    private func updateScreening(screeningId: Int64, body: JsonObject): Screening {
        let version = integer(body, "version", 0)
        if (version < 1) { throw validationError("更新场次需要 version") }
        db.transaction<Screening>({ c =>
            let existing = match (screenings.findById(c, screeningId)) {
                case Some(found) => found
                case None => throw notFound("场次不存在")
            }
            let startTime = optionalText(body, "startTime")
            if (startTime == "") {
                // 停售：只改状态，不删除场次，已支付订单仍可退票
                if (!screenings.stop(c, screeningId, version)) {
                    throw conflict("VERSION_CONFLICT", "场次已被修改，请刷新后重试")
                }
            } else {
                let targetHall = if (optionalText(body, "hallId") == "") { existing.hallId } else { parseId(text(body, "hallId")) }
                // 涉及两个影厅时按 ID 升序加锁，避免死锁
                if (targetHall != existing.hallId) {
                    let first = if (targetHall < existing.hallId) { targetHall } else { existing.hallId }
                    let second = if (targetHall < existing.hallId) { existing.hallId } else { targetHall }
                    halls.lockById(c, first)
                    halls.lockById(c, second)
                } else {
                    halls.lockById(c, targetHall)
                }
                let current = match (screenings.lockById(c, screeningId)) {
                    case Some(found) => found
                    case None => throw notFound("场次不存在")
                }
                if (current.version != version || current.version != existing.version) {
                    throw conflict("VERSION_CONFLICT", "场次已被修改，请刷新后重试")
                }
                if (screenings.countOrders(c, screeningId) > 0) {
                    throw conflict("INVALID_STATE", "该场次已有订单，仅可停售")
                }
                let hall = readHall(c, halls, targetHall)
                let movieId = if (optionalText(body, "movieId") == "") { existing.movieId } else { parseId(text(body, "movieId")) }
                let movie = readMovie(c, movies, movieId)
                if (movie.status == MOVIE_OFFLINE) { throw conflict("INVALID_STATE", "影片已下架，无法排片") }
                let start = checkDateTime(startTime, "startTime")
                validateSlot(c, body, hall, start)
                let endTime = scalarText(c,
                    "SELECT DATE_FORMAT(DATE_ADD(?,INTERVAL ? MINUTE),'%Y-%m-%d %H:%i:%s')",
                    [start, "${movie.duration + 10}"])
                if (screenings.hasConflict(c, targetHall, start, endTime, screeningId)) {
                    throw conflict("SCHEDULE_CONFLICT", "该影厅此时段已有排片")
                }
                let priceText = optionalText(body, "basePrice")
                let priceCents = if (priceText == "") { existing.basePriceCents } else { parseYuan(priceText) }
                if (priceCents < 1 || priceCents > 99999) { throw validationError("票价须在 0.01~999.99 元之间") }
                let screenType = if (optionalText(body, "screenType") == "") { existing.screenType } else { optionalText(body, "screenType") }
                if (screenType != "2D" && screenType != "3D" && screenType != "IMAX") {
                    throw validationError("screenType 只允许 2D、3D、IMAX")
                }
                let language = if (optionalText(body, "language") == "") { existing.language } else { optionalText(body, "language") }
                let draft = Screening(screeningId, movieId, targetHall, start, endTime, priceCents,
                    language, screenType, existing.status, hall.seatLayout,
                    existing.priceVersion, existing.version)
                if (!screenings.update(c, draft, version)) {
                    throw conflict("VERSION_CONFLICT", "场次已被修改，请刷新后重试")
                }
            }
            match (screenings.findById(c, screeningId)) {
                case Some(saved) => saved
                case None => throw notFound("场次不存在")
            }
        })
    }

    public func deleteScreening(screeningId: Int64): Unit {
        db.transaction<Unit>({ c =>
            match (screenings.lockById(c, screeningId)) {
                case Some(_) => ()
                case None => throw notFound("场次不存在")
            }
            if (screenings.countOrders(c, screeningId) > 0) {
                throw conflict("INVALID_STATE", "该场次已有订单，不能删除")
            }
            screenings.delete(c, screeningId)
            ()
        })
    }

    // ---------- 订单与统计 ----------

    public func orderPage(status: String, screeningId: Int64, dateFrom: String, dateTo: String,
                          page: Int64, pageSize: Int64): PageResult<Order> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        if (status != "" && !isOrderStatus(status)) { throw validationError("订单状态不合法") }
        let startDate = checkDate(dateFrom, "dateFrom")
        let endDate = checkDate(dateTo, "dateTo")
        db.connection<PageResult<Order>>({ c =>
            orders.pageAdmin(c, status, screeningId, startDate, endDate, safePage, safeSize)
        })
    }

    public func orderDetail(orderId: Int64): OrderDetail {
        db.connection<OrderDetail>({ c =>
            let order = match (orders.findById(c, orderId)) {
                case Some(found) => found
                case None => throw notFound("订单不存在")
            }
            OrderDetail(order, orders.listSeats(c, orderId))
        })
    }

    // 票房统计：销售额按支付时间、退款额按退款时间分别汇总，净票房 = 销售 - 退款
    public func statistics(dateFrom: String, dateTo: String, cinemaId: Int64): SalesStatistics {
        let startDate = checkDate(dateFrom, "dateFrom")
        let endDate = checkDate(dateTo, "dateTo")
        if (startDate == "" || endDate == "") { throw validationError("dateFrom 与 dateTo 必填") }
        db.connection<SalesStatistics>({ c =>
            let days = scalarInt(c, "SELECT CAST(DATEDIFF(?,?) AS CHAR)", [endDate, startDate])
            if (days < 0) { throw validationError("结束日期不能早于开始日期") }
            if (days > 366) { throw validationError("统计区间不能超过 366 天") }
            orders.statistics(c, startDate, endDate, cinemaId)
        })
    }

    // ---------- 列表查询 ----------

    // 管理端影片列表：包含已下架影片
    public func listMovies(status: String, page: Int64, pageSize: Int64): PageResult<Movie> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        if (status != "" && status != MOVIE_COMING && status != MOVIE_ON_SHOW && status != MOVIE_OFFLINE) {
            throw validationError("status 只允许 Coming、OnShow、Offline")
        }
        db.connection<PageResult<Movie>>({ c => movies.page(c, status, true, safePage, safeSize) })
    }

    public func listCinemas(city: String, page: Int64, pageSize: Int64): PageResult<Cinema> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        db.connection<PageResult<Cinema>>({ c => cinemas.page(c, city, safePage, safeSize) })
    }

    // ---------- 内部读取辅助 ----------

    private func readMovie(c: Connection, repository: MovieRepository, movieId: Int64): Movie {
        match (repository.findById(c, movieId)) {
            case Some(found) => found
            case None => throw notFound("影片不存在")
        }
    }

    private func readCinema(c: Connection, repository: CinemaRepository, cinemaId: Int64): Cinema {
        match (repository.findById(c, cinemaId)) {
            case Some(found) => found
            case None => throw notFound("影院不存在")
        }
    }

    private func readHall(c: Connection, repository: HallRepository, hallId: Int64): Hall {
        match (repository.findById(c, hallId)) {
            case Some(found) => found
            case None => throw notFound("影厅不存在")
        }
    }

    private func isOrderStatus(status: String): Bool {
        status == ORDER_PENDING || status == ORDER_PAID || status == ORDER_CANCELLED ||
            status == ORDER_EXPIRED || status == ORDER_REFUNDED
    }
}
