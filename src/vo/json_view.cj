package MovieSystem.vo

import MovieSystem.enums.*
import MovieSystem.utils.*
import MovieSystem.database.*
import std.collection.*
import stdx.encoding.json.*
import MovieSystem.common.*
import MovieSystem.entity.*
import MovieSystem.service.*

/*
 * 视图序列化（Controller 的最后一步）。
 * 实体 -> JSON 的映射集中在此处，保证：
 *   1. 主键与金额一律输出字符串；
 *   2. 不泄露口令哈希、盐、令牌等敏感字段；
 *   3. 列表统一为 data.items + page/pageSize/total 结构。
 */

// 手机号脱敏：138****8000
func maskPhone(phone: String): String {
    let bytes = phone.toArray()
    if (bytes.size != 11) { return "***" }
    let masked = ArrayList<UInt8>()
    for (i in 0..3) {
        masked.add(bytes[i])
    }
    for (_ in 0..4) {
        masked.add(42u8)
    }
    for (i in 7..11) {
        masked.add(bytes[i])
    }
    String.fromUtf8(masked.toArray())
}

public func userJson(user: User): JsonValue {
    let out = JsonObject()
    out.put("userId", JsonString("${user.userId}"))
    out.put("phone", JsonString(maskPhone(user.phone)))
    out.put("nickname", JsonString(user.nickname))
    out.put("role", JsonString(user.role))
    out
}

public func movieJson(movie: Movie): JsonValue {
    let out = JsonObject()
    out.put("movieId", JsonString("${movie.movieId}"))
    out.put("title", JsonString(movie.title))
    out.put("posterUrl", JsonString(movie.posterUrl))
    out.put("duration", JsonInt(movie.duration))
    out.put("genre", JsonString(movie.genre))
    out.put("rating", JsonString(movie.rating))
    out.put("releaseDate", JsonString(movie.releaseDate))
    out.put("director", JsonString(movie.director))
    out.put("actors", JsonString(movie.actors))
    out.put("synopsis", JsonString(movie.synopsis))
    out.put("status", JsonString(movie.status))
    out.put("version", JsonInt(movie.version))
    out
}

public func cinemaJson(cinema: Cinema): JsonValue {
    let out = JsonObject()
    out.put("cinemaId", JsonString("${cinema.cinemaId}"))
    out.put("name", JsonString(cinema.name))
    out.put("address", JsonString(cinema.address))
    out.put("phone", JsonString(cinema.phone))
    out.put("city", JsonString(cinema.city))
    out.put("version", JsonInt(cinema.version))
    out
}

public func hallJson(hall: Hall): JsonValue {
    let out = JsonObject()
    out.put("hallId", JsonString("${hall.hallId}"))
    out.put("cinemaId", JsonString("${hall.cinemaId}"))
    out.put("name", JsonString(hall.name))
    // 布局以 JSON 数组返回，客户端直接渲染行列
    out.put("seatLayout", JsonValue.fromStr(hall.seatLayout))
    out.put("version", JsonInt(hall.version))
    out
}

public func screeningJson(view: ScreeningView): JsonValue {
    let out = JsonObject()
    out.put("screeningId", JsonString("${view.screeningId}"))
    out.put("movieId", JsonString("${view.movieId}"))
    out.put("movieTitle", JsonString(view.movieTitle))
    out.put("cinemaId", JsonString("${view.cinemaId}"))
    out.put("cinemaName", JsonString(view.cinemaName))
    out.put("hallId", JsonString("${view.hallId}"))
    out.put("hallName", JsonString(view.hallName))
    out.put("startTime", JsonString(view.startTime))
    out.put("endTime", JsonString(view.endTime))
    out.put("basePrice", JsonString(formatYuan(view.basePriceCents)))
    out.put("language", JsonString(view.language))
    out.put("screenType", JsonString(view.screenType))
    out.put("status", JsonString(view.status))
    out.put("priceVersion", JsonInt(view.priceVersion))
    out.put("version", JsonInt(view.version))
    out
}

// 管理端返回场次实体本身（不含联表名称），用于新增/修改后的回执
public func screeningEntityJson(screening: Screening): JsonValue {
    let out = JsonObject()
    out.put("screeningId", JsonString("${screening.screeningId}"))
    out.put("movieId", JsonString("${screening.movieId}"))
    out.put("hallId", JsonString("${screening.hallId}"))
    out.put("startTime", JsonString(screening.startTime))
    out.put("endTime", JsonString(screening.endTime))
    out.put("basePrice", JsonString(formatYuan(screening.basePriceCents)))
    out.put("language", JsonString(screening.language))
    out.put("screenType", JsonString(screening.screenType))
    out.put("status", JsonString(screening.status))
    out.put("priceVersion", JsonInt(screening.priceVersion))
    out.put("version", JsonInt(screening.version))
    out
}

// 座位图：布局行、逐座状态与服务端时间
public func seatMapJson(map: SeatMap): JsonValue {
    let rows = JsonArray()
    for (line in map.rows) {
        rows.add(JsonString(line))
    }
    let seats = JsonArray()
    for (seat in map.seats) {
        let item = JsonObject()
        item.put("row", JsonInt(seat.rowNo))
        item.put("col", JsonInt(seat.colNo))
        item.put("seatType", JsonString(seat.seatType))
        item.put("status", JsonString(seat.status))
        item.put("unitPrice", JsonString(formatYuan(seat.priceCents)))
        seats.add(item)
    }
    let out = JsonObject()
    out.put("screening", screeningJson(map.screening))
    out.put("rows", rows)
    out.put("seats", seats)
    out.put("serverTime", JsonString(map.serverTime))
    out.put("priceVersion", JsonInt(map.priceVersion))
    out
}

// 订单摘要：列表接口不携带座位明细，避免一次请求放大数据量
public func orderSummaryJson(order: Order): JsonValue {
    let out = JsonObject()
    out.put("orderId", JsonString("${order.orderId}"))
    out.put("screeningId", JsonString("${order.screeningId}"))
    out.put("status", JsonString(order.status))
    out.put("totalAmount", JsonString(formatYuan(order.totalCents)))
    out.put("movieTitle", JsonString(order.movieTitle))
    out.put("cinemaName", JsonString(order.cinemaName))
    out.put("hallName", JsonString(order.hallName))
    out.put("screeningStart", JsonString(order.screeningStart))
    out.put("createdAt", JsonString(order.createdAt))
    out.put("payDeadline", JsonString(order.payDeadline))
    out
}

public func orderJson(detail: OrderDetail): JsonValue {
    let order = detail.order
    let out = JsonObject()
    out.put("orderId", JsonString("${order.orderId}"))
    out.put("screeningId", JsonString("${order.screeningId}"))
    out.put("status", JsonString(order.status))
    out.put("totalAmount", JsonString(formatYuan(order.totalCents)))
    out.put("movieTitle", JsonString(order.movieTitle))
    out.put("cinemaName", JsonString(order.cinemaName))
    out.put("hallName", JsonString(order.hallName))
    out.put("screeningStart", JsonString(order.screeningStart))
    out.put("createdAt", JsonString(order.createdAt))
    out.put("payDeadline", JsonString(order.payDeadline))
    out.put("paidAt", JsonString(order.paidAt))
    out.put("refundedAt", JsonString(order.refundedAt))
    // 取票码只在已支付状态下返回
    out.put("ticketCode", JsonString(if (order.status == ORDER_PAID) { order.ticketCode } else { "" }))
    let seats = JsonArray()
    for (seat in detail.seats) {
        let item = JsonObject()
        item.put("row", JsonInt(seat.rowNo))
        item.put("col", JsonInt(seat.colNo))
        item.put("seatType", JsonString(seat.seatType))
        item.put("unitPrice", JsonString(formatYuan(seat.unitPriceCents)))
        seats.add(item)
    }
    out.put("seats", seats)
    out
}

// 分页响应：items + page + pageSize + total
public func pageJson<T>(result: PageResult<T>, mapper: (T) -> JsonValue): JsonValue {
    let items = JsonArray()
    for (item in result.items) {
        items.add(mapper(item))
    }
    let out = JsonObject()
    out.put("items", items)
    out.put("page", JsonInt(result.page))
    out.put("pageSize", JsonInt(result.pageSize))
    out.put("total", JsonInt(result.total))
    out
}
