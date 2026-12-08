package MovieSystem.entity

import MovieSystem.exception.*
import MovieSystem.enums.*

/*
 * 领域实体（Entity）。
 * 与数据库表一一对应，只承载数据，不含 SQL 与 HTTP 逻辑；
 * 字段均为 public let，实体只由仓储层构造，服务层读取使用。
 * 金额字段统一以“分”为单位的 Int64 保存，时间字段统一为 +08:00 的 ISO 8601 字符串。
 */

// t_user 用户
public class User {
    public let userId: Int64
    public let phone: String
    public let passwordHash: String
    public let salt: String
    public let iterations: Int64
    public let nickname: String
    public let role: String
    public let status: String

    public init(userId: Int64, phone: String, passwordHash: String, salt: String, iterations: Int64,
                nickname: String, role: String, status: String) {
        this.userId = userId
        this.phone = phone
        this.passwordHash = passwordHash
        this.salt = salt
        this.iterations = iterations
        this.nickname = nickname
        this.role = role
        this.status = status
    }
}

// 通过鉴权后得到的调用者身份，贯穿 Controller 与 Service
public class Identity {
    public let userId: Int64
    public let role: String

    public init(userId: Int64, role: String) {
        this.userId = userId
        this.role = role
    }

    public func isAdmin(): Bool { role == ROLE_ADMIN }

    public func requireAdmin(): Unit {
        if (!isAdmin()) { throw forbidden("需要管理员权限") }
    }
}

// t_movie 影片
public class Movie {
    public let movieId: Int64
    public let title: String
    public let posterUrl: String
    public let duration: Int64
    public let genre: String
    public let rating: String
    public let releaseDate: String
    public let director: String
    public let actors: String
    public let synopsis: String
    public let status: String
    public let version: Int64

    public init(movieId: Int64, title: String, posterUrl: String, duration: Int64, genre: String, rating: String,
                releaseDate: String, director: String, actors: String, synopsis: String, status: String, version: Int64) {
        this.movieId = movieId
        this.title = title
        this.posterUrl = posterUrl
        this.duration = duration
        this.genre = genre
        this.rating = rating
        this.releaseDate = releaseDate
        this.director = director
        this.actors = actors
        this.synopsis = synopsis
        this.status = status
        this.version = version
    }
}

// t_cinema 影院
public class Cinema {
    public let cinemaId: Int64
    public let name: String
    public let address: String
    public let phone: String
    public let city: String
    public let version: Int64

    public init(cinemaId: Int64, name: String, address: String, phone: String, city: String, version: Int64) {
        this.cinemaId = cinemaId
        this.name = name
        this.address = address
        this.phone = phone
        this.city = city
        this.version = version
    }
}

// t_hall 影厅，seatLayout 是行字符串组成的 JSON 数组，如 ["NNVVC_","NNNNC_"]
public class Hall {
    public let hallId: Int64
    public let cinemaId: Int64
    public let name: String
    public let seatLayout: String
    public let version: Int64

    public init(hallId: Int64, cinemaId: Int64, name: String, seatLayout: String, version: Int64) {
        this.hallId = hallId
        this.cinemaId = cinemaId
        this.name = name
        this.seatLayout = seatLayout
        this.version = version
    }
}

// t_screening 场次
public class Screening {
    public let screeningId: Int64
    public let movieId: Int64
    public let hallId: Int64
    public let startTime: String
    public let endTime: String
    public let basePriceCents: Int64
    public let language: String
    public let screenType: String
    public let status: String
    public let layoutSnapshot: String
    public let priceVersion: Int64
    public let version: Int64

    public init(screeningId: Int64, movieId: Int64, hallId: Int64, startTime: String, endTime: String,
                basePriceCents: Int64, language: String, screenType: String, status: String,
                layoutSnapshot: String, priceVersion: Int64, version: Int64) {
        this.screeningId = screeningId
        this.movieId = movieId
        this.hallId = hallId
        this.startTime = startTime
        this.endTime = endTime
        this.basePriceCents = basePriceCents
        this.language = language
        this.screenType = screenType
        this.status = status
        this.layoutSnapshot = layoutSnapshot
        this.priceVersion = priceVersion
        this.version = version
    }
}

// t_order 订单，含下单时的影片、影院、影厅与开场时间快照
public class Order {
    public let orderId: Int64
    public let userId: Int64
    public let screeningId: Int64
    public let totalCents: Int64
    public let status: String
    public let createdAt: String
    public let payDeadline: String
    public let paidAt: String
    public let closedAt: String
    public let refundedAt: String
    public let ticketCode: String
    public let idempotencyKey: String
    public let requestHash: String
    public let movieTitle: String
    public let cinemaName: String
    public let hallName: String
    public let screeningStart: String

    public init(orderId: Int64, userId: Int64, screeningId: Int64, totalCents: Int64, status: String,
                createdAt: String, payDeadline: String, paidAt: String, closedAt: String, refundedAt: String,
                ticketCode: String, idempotencyKey: String, requestHash: String, movieTitle: String,
                cinemaName: String, hallName: String, screeningStart: String) {
        this.orderId = orderId
        this.userId = userId
        this.screeningId = screeningId
        this.totalCents = totalCents
        this.status = status
        this.createdAt = createdAt
        this.payDeadline = payDeadline
        this.paidAt = paidAt
        this.closedAt = closedAt
        this.refundedAt = refundedAt
        this.ticketCode = ticketCode
        this.idempotencyKey = idempotencyKey
        this.requestHash = requestHash
        this.movieTitle = movieTitle
        this.cinemaName = cinemaName
        this.hallName = hallName
        this.screeningStart = screeningStart
    }
}

// 待清理订单的最简信息：后台任务只需要主键与场次
public class ExpiredOrder {
    public let orderId: Int64
    public let screeningId: Int64

    public init(orderId: Int64, screeningId: Int64) {
        this.orderId = orderId
        this.screeningId = screeningId
    }
}

// 座位图元素：坐标 + 当前占用（无占用时 orderId 为 0）
public class SeatState {
    public let rowNo: Int64
    public let colNo: Int64
    public let orderId: Int64
    public let status: String
    public let expired: Bool

    public init(rowNo: Int64, colNo: Int64, orderId: Int64, status: String, expired: Bool) {
        this.rowNo = rowNo
        this.colNo = colNo
        this.orderId = orderId
        this.status = status
        this.expired = expired
    }
}

// t_order_seat 订单座位明细，releasedAt 为空表示仍占用
public class OrderSeat {
    public let orderId: Int64
    public let screeningId: Int64
    public let rowNo: Int64
    public let colNo: Int64
    public let seatType: String
    public let unitPriceCents: Int64

    public init(orderId: Int64, screeningId: Int64, rowNo: Int64, colNo: Int64, seatType: String, unitPriceCents: Int64) {
        this.orderId = orderId
        this.screeningId = screeningId
        this.rowNo = rowNo
        this.colNo = colNo
        this.seatType = seatType
        this.unitPriceCents = unitPriceCents
    }
}

// 场次列表视图：联表带出影片、影院、影厅名称，供客户端直接展示
public class ScreeningView {
    public let version: Int64
    public let screeningId: Int64
    public let movieId: Int64
    public let movieTitle: String
    public let cinemaId: Int64
    public let cinemaName: String
    public let hallId: Int64
    public let hallName: String
    public let startTime: String
    public let endTime: String
    public let basePriceCents: Int64
    public let language: String
    public let screenType: String
    public let status: String
    public let priceVersion: Int64

    public init(screeningId: Int64, movieId: Int64, movieTitle: String, cinemaId: Int64, cinemaName: String,
                hallId: Int64, hallName: String, startTime: String, endTime: String, basePriceCents: Int64,
                language: String, screenType: String, status: String, priceVersion: Int64, version: Int64) {
        this.screeningId = screeningId
        this.movieId = movieId
        this.movieTitle = movieTitle
        this.version = version
        this.cinemaId = cinemaId
        this.cinemaName = cinemaName
        this.hallId = hallId
        this.hallName = hallName
        this.startTime = startTime
        this.endTime = endTime
        this.basePriceCents = basePriceCents
        this.language = language
        this.screenType = screenType
        this.status = status
        this.priceVersion = priceVersion
    }
}

// 某个场次某个座位当前的占用情况，用于下单冲突判断与座位图渲染
public class SeatOccupancy {
    public let orderId: Int64
    public let status: String
    public let expired: Bool
    public let seatType: String

    public init(orderId: Int64, status: String, expired: Bool, seatType: String) {
        this.orderId = orderId
        this.status = status
        this.expired = expired
        this.seatType = seatType
    }
}

// 票房统计结果，金额单位为分
public class SalesStatistics {
    public let screeningCount: Int64
    public let orderCount: Int64
    public let ticketCount: Int64
    public let salesCents: Int64
    public let refundCents: Int64
    public let refundTicketCount: Int64

    public init(screeningCount: Int64, orderCount: Int64, ticketCount: Int64,
                salesCents: Int64, refundCents: Int64, refundTicketCount: Int64) {
        this.screeningCount = screeningCount
        this.orderCount = orderCount
        this.ticketCount = ticketCount
        this.salesCents = salesCents
        this.refundCents = refundCents
        this.refundTicketCount = refundTicketCount
    }
}
