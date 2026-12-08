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
 * 订单服务：选座锁座、支付出票、取消、整单退票、订单查询与超时清理。
 *
 * 并发控制约定（与设计说明书一致）：
 *   1. 下单锁顺序：用户行 -> 场次行 -> 座位占用行；
 *   2. 支付/取消/退款/清理锁顺序：场次行 -> 订单行；
 *   3. 金额全部由服务端按布局快照重新计算，客户端只提交座位与价格版本；
 *   4. 任何一步失败都抛出异常，由 Database.transaction 回滚整笔操作。
 */

// 单个订单及其座位明细
public class OrderDetail {
    public let order: Order
    public let seats: ArrayList<OrderSeat>

    public init(order: Order, seats: ArrayList<OrderSeat>) {
        this.order = order
        this.seats = seats
    }
}

// 下单结果：replay 为 true 表示命中幂等键、返回既有订单（HTTP 200）
public class CreateOrderResult {
    public let detail: OrderDetail
    public let replay: Bool

    public init(detail: OrderDetail, replay: Bool) {
        this.detail = detail
        this.replay = replay
    }
}

// 请求中的座位坐标
public class SeatRequest {
    public let rowNo: Int64
    public let colNo: Int64

    public init(rowNo: Int64, colNo: Int64) {
        this.rowNo = rowNo
        this.colNo = colNo
    }
}

// 已定价座位，避免在事务中重复计算
class PricedSeat {
    let rowNo: Int64
    let colNo: Int64
    let seatType: String
    let priceCents: Int64

    init(rowNo: Int64, colNo: Int64, seatType: String, priceCents: Int64) {
        this.rowNo = rowNo
        this.colNo = colNo
        this.seatType = seatType
        this.priceCents = priceCents
    }
}

public class OrderService {
    private let db: Database
    private let users: UserRepository
    private let screenings: ScreeningRepository
    private let orders: OrderRepository

    public init(db: Database, users: UserRepository, screenings: ScreeningRepository, orders: OrderRepository) {
        this.db = db
        this.users = users
        this.screenings = screenings
        this.orders = orders
    }

    // 下单：幂等检查 -> 待支付上限 -> 锁场次 -> 逐座校验与定价 -> 写订单/明细/临时锁
    public func create(identity: Identity, idempotencyKey: String, body: JsonObject): CreateOrderResult {
        checkIdempotencyKey(idempotencyKey)
        let screeningId = parseId(text(body, "screeningId"))
        let priceVersion = integer(body, "priceVersion", 0)
        if (priceVersion < 1) { throw validationError("priceVersion 必须为正整数") }
        let seats = parseSeats(body)
        let requestHash = canonicalRequest(screeningId, priceVersion, seats)

        db.transaction<CreateOrderResult>({ c =>
            // 1. 锁用户行，串行化同一用户的并发下单
            match (users.lockById(c, identity.userId)) {
                case Some(account) =>
                    if (account.status != USER_ENABLED) { throw forbidden("账号已停用") }
                case None => throw authRequired("账号不存在")
            }
            let hash = scalarText(c, "SELECT SHA2(?,256)", [requestHash])
            // 2. 幂等键：相同键且内容一致时返回既有订单，内容不同则冲突
            match (orders.findByKey(c, identity.userId, idempotencyKey)) {
                case Some(existing) =>
                    if (existing.requestHash != hash) {
                        throw conflict("IDEMPOTENCY_CONFLICT", "同一幂等键的请求内容不同")
                    }
                    return CreateOrderResult(OrderDetail(existing, orders.listSeats(c, existing.orderId)), true)
                case None => ()
            }
            // 3. 待支付订单上限必须在用户行锁内检查，避免并发绕过
            if (orders.countPending(c, identity.userId) >= MAX_PENDING_ORDERS) {
                throw conflict("PENDING_LIMIT", "最多同时保留 3 笔待支付订单")
            }
            // 4. 锁场次行并校验可售状态
            let screening = match (screenings.lockById(c, screeningId)) {
                case Some(found) => found
                case None => throw notFound("场次不存在")
            }
            if (!screenings.sellable(c, screeningId)) {
                throw conflict("INVALID_STATE", "场次已停售或已开场")
            }
            if (screening.priceVersion != priceVersion) {
                throw conflict("PRICE_CHANGED", "票价已变更，请重新确认")
            }
            // 5. 逐座校验布局与占用，并对超时占用做惰性释放
            let layout = parseLayout(screening.layoutSnapshot)
            let priced = ArrayList<PricedSeat>()
            var total: Int64 = 0
            for (seat in seats) {
                let marker = layout.markerAt(seat.rowNo, seat.colNo)
                if (marker == SEAT_AISLE) { throw validationError("所选座位为过道") }
                match (orders.findOccupancy(c, screeningId, seat.rowNo, seat.colNo)) {
                    case Some(occupancy) =>
                        if (!occupancy.expired) {
                            throw conflict("SEAT_CONFLICT", "${seat.rowNo} 排 ${seat.colNo} 座已被占用")
                        }
                        // 已超时的待支付占用在本次事务内释放，无需等待后台任务
                        orders.markExpired(c, occupancy.orderId)
                        orders.releaseSeats(c, occupancy.orderId)
                        orders.deleteLocks(c, occupancy.orderId)
                    case None => ()
                }
                let price = quotePrice(screening.basePriceCents, marker)
                total += price
                priced.add(PricedSeat(seat.rowNo, seat.colNo, seatTypeOf(marker), price))
            }
            // 6. 写订单主表、座位明细与临时锁
            let orderId = orders.insert(c, identity.userId, screeningId, total, idempotencyKey, hash)
            for (seat in priced) {
                orders.insertSeat(c, OrderSeat(orderId, screeningId, seat.rowNo, seat.colNo, seat.seatType, seat.priceCents))
                orders.insertLock(c, orderId, screeningId, seat.rowNo, seat.colNo)
            }
            // 7. 支付截止时间取“创建 + 15 分钟”与开场的较早值，已过则整单回滚
            let (expired, _) = orders.timingFlags(c, orderId)
            if (expired) { throw conflict("ORDER_EXPIRED", "场次已过购票时间") }
            let saved = match (orders.lockById(c, orderId)) {
                case Some(found) => found
                case None => throw notFound("订单创建失败")
            }
            CreateOrderResult(OrderDetail(saved, orders.listSeats(c, orderId)), false)
        })
    }

    // 订单列表：只能查询本人订单
    public func list(identity: Identity, status: String, page: Int64, pageSize: Int64): PageResult<Order> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        if (status != "" && !validOrderStatus(status)) { throw validationError("订单状态不合法") }
        db.connection<PageResult<Order>>({ c =>
            orders.pageByUser(c, identity.userId, status, safePage, safeSize)
        })
    }

    // 订单详情：非本人订单返回 404，避免泄露订单是否存在
    public func detail(identity: Identity, orderId: Int64): OrderDetail {
        db.connection<OrderDetail>({ c =>
            let order = readOrder(c, orders, orderId, identity.userId)
            OrderDetail(order, orders.listSeats(c, orderId))
        })
    }

    // 支付 / 取消 / 退票：按订单当前状态实现幂等状态机
    public func change(identity: Identity, orderId: Int64, action: String): OrderDetail {
        if (action == "pay" && db.paymentMode() != "mock") {
            throw conflict("INVALID_STATE", "模拟支付未启用")
        }
        let result = db.transaction<OrderDetail>({ c =>
            // 先非锁定读取场次号，再按“场次 -> 订单”的固定顺序加锁
            let current = readOrder(c, orders, orderId, identity.userId)
            match (screenings.lockById(c, current.screeningId)) {
                case Some(_) => ()
                case None => throw notFound("场次不存在")
            }
            let order = match (orders.lockById(c, orderId)) {
                case Some(found) => found
                case None => throw notFound("订单不存在")
            }
            if (order.userId != identity.userId) { throw notFound("订单不存在") }
            let (expired, started) = orders.timingFlags(c, orderId)
            if (order.status == ORDER_PENDING && expired) {
                // 超时后任何操作都先把订单置为 Expired 并释放占用
                orders.markExpired(c, orderId)
                orders.releaseSeats(c, orderId)
                orders.deleteLocks(c, orderId)
            } else if (action == "pay" && order.status == ORDER_PENDING) {
                orders.markPaid(c, orderId, newTicketCode())
                orders.deleteLocks(c, orderId)
            } else if (action == "cancel" && order.status == ORDER_PENDING) {
                orders.markCancelled(c, orderId)
                orders.releaseSeats(c, orderId)
                orders.deleteLocks(c, orderId)
            } else if (action == "refund" && order.status == ORDER_PAID && !started) {
                orders.markRefunded(c, orderId)
                orders.releaseSeats(c, orderId)
                orders.deleteLocks(c, orderId)
            } else if (!repeatable(action, order.status)) {
                throw conflict("INVALID_STATE", "当前订单状态不支持此操作")
            }
            let saved = match (orders.lockById(c, orderId)) {
                case Some(found) => found
                case None => throw notFound("订单不存在")
            }
            OrderDetail(saved, orders.listSeats(c, orderId))
        })
        if (action == "pay" && result.order.status == ORDER_EXPIRED) {
            throw conflict("ORDER_EXPIRED", "订单已超时")
        }
        result
    }

    // 超时清理：由后台任务逐笔调用，每笔一个短事务
    public func expire(orderId: Int64, screeningId: Int64): Bool {
        db.transaction<Bool>({ c =>
            match (screenings.lockById(c, screeningId)) {
                case Some(_) => ()
                case None => return false
            }
            match (orders.lockById(c, orderId)) {
                case Some(order) =>
                    if (order.status != ORDER_PENDING) { return false }
                    let (expired, _) = orders.timingFlags(c, orderId)
                    if (!expired) { return false }
                    orders.markExpired(c, orderId)
                    orders.releaseSeats(c, orderId)
                    orders.deleteLocks(c, orderId)
                    true
                case None => false
            }
        })
    }

    // 读取本人订单，不存在则 404
    private func readOrder(c: Connection, repository: OrderRepository,
                           orderId: Int64, userId: Int64): Order {
        match (repository.findByIdAndUser(c, orderId, userId)) {
            case Some(found) => found
            case None => throw notFound("订单不存在")
        }
    }

    // 幂等键：1~64 个可见 ASCII 字符
    private func checkIdempotencyKey(key: String): Unit {
        if (key.size < 1 || key.size > 64) { throw validationError("缺少有效的 Idempotency-Key") }
        for (byte in key.toArray()) {
            if (byte < 33 || byte > 126) { throw validationError("幂等键须为可见 ASCII 字符") }
        }
    }

    // 解析座位数组：1~6 个、坐标合法、不重复，并按行列排序
    private func parseSeats(body: JsonObject): ArrayList<SeatRequest> {
        var array: JsonArray = JsonArray()
        try {
            array = body["seats"].asArray()
        } catch (_: Exception) {
            throw validationError("seats 须为数组")
        }
        if (array.size() < 1 || array.size() > MAX_SEATS_PER_ORDER) {
            throw validationError("每单须选择 1~6 个座位")
        }
        let seats = ArrayList<SeatRequest>()
        for (index in 0..array.size()) {
            let item = try {
                array[index].asObject()
            } catch (_: Exception) {
                throw validationError("seats 的每一项须为包含 row 和 col 的对象")
            }
            let rowNo = integer(item, "row", 0)
            let colNo = integer(item, "col", 0)
            if (rowNo < 1 || colNo < 1 || rowNo > 30 || colNo > 60) {
                throw validationError("座位坐标无效")
            }
            for (previous in seats) {
                if (previous.rowNo == rowNo && previous.colNo == colNo) {
                    throw validationError("同一订单中座位不能重复")
                }
            }
            seats.add(SeatRequest(rowNo, colNo))
        }
        // 插入排序（最多 6 个元素），使摘要与客户端提交顺序无关
        for (i in 1..seats.size) {
            var j = i
            while (j > 0 && (seats[j - 1].rowNo > seats[j].rowNo ||
                (seats[j - 1].rowNo == seats[j].rowNo && seats[j - 1].colNo > seats[j].colNo))) {
                let temporary = seats[j - 1]
                seats[j - 1] = seats[j]
                seats[j] = temporary
                j -= 1
            }
        }
        seats
    }

    // 规范化请求摘要原文，相同座位集合不同顺序视为同一请求
    private func canonicalRequest(screeningId: Int64, priceVersion: Int64, seats: ArrayList<SeatRequest>): String {
        var text = "${screeningId}:${priceVersion}"
        for (seat in seats) {
            text += ":${seat.rowNo},${seat.colNo}"
        }
        text
    }

    private func validOrderStatus(status: String): Bool {
        status == ORDER_PENDING || status == ORDER_PAID || status == ORDER_CANCELLED ||
            status == ORDER_EXPIRED || status == ORDER_REFUNDED
    }

    // 重复请求的幂等判定：支付对 Paid/Expired 幂等，取消对 Cancelled/Expired 幂等，退票对 Refunded 幂等
    private func repeatable(action: String, status: String): Bool {
        (action == "pay" && (status == ORDER_PAID || status == ORDER_EXPIRED)) ||
            (action == "cancel" && (status == ORDER_CANCELLED || status == ORDER_EXPIRED)) ||
            (action == "refund" && status == ORDER_REFUNDED)
    }
}
