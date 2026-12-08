package MovieSystem.service

import MovieSystem.enums.*
import MovieSystem.utils.*
import MovieSystem.exception.*
import MovieSystem.database.*
import std.collection.*
import MovieSystem.common.*
import MovieSystem.entity.*
import MovieSystem.repository.*

/*
 * 场次与座位图服务（用户侧）。
 * 座位图状态完全由服务端根据订单与临时锁计算：
 *   Sold   —— 已支付且明细未释放
 *   Locked —— 待支付且未超过支付截止时间
 *   Available —— 其余情况（含已超时但尚未被清理的占用）
 * 影厅表中的布局只是物理座位定义，不保存座位状态。
 */

// 座位图中的一个座位
public class SeatCell {
    public let rowNo: Int64
    public let colNo: Int64
    public let seatType: String
    public let status: String
    public let priceCents: Int64

    public init(rowNo: Int64, colNo: Int64, seatType: String, status: String, priceCents: Int64) {
        this.rowNo = rowNo
        this.colNo = colNo
        this.seatType = seatType
        this.status = status
        this.priceCents = priceCents
    }
}

// 完整座位图：场次信息 + 布局行 + 座位状态 + 服务端时间
public class SeatMap {
    public let screening: ScreeningView
    public let rows: ArrayList<String>
    public let seats: ArrayList<SeatCell>
    public let serverTime: String
    public let priceVersion: Int64

    public init(screening: ScreeningView, rows: ArrayList<String>, seats: ArrayList<SeatCell>,
                serverTime: String, priceVersion: Int64) {
        this.screening = screening
        this.rows = rows
        this.seats = seats
        this.serverTime = serverTime
        this.priceVersion = priceVersion
    }
}

public class ScreeningService {
    private let db: Database
    private let screenings: ScreeningRepository
    private let orders: OrderRepository

    public init(db: Database, screenings: ScreeningRepository, orders: OrderRepository) {
        this.db = db
        this.screenings = screenings
        this.orders = orders
    }

    // 场次列表：按影片、影院、日期筛选，只返回未开场且可售的场次
    public func list(movieId: Int64, cinemaId: Int64, date: String,
                     page: Int64, pageSize: Int64): PageResult<ScreeningView> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        let safeDate = checkDate(date, "date")
        db.connection<PageResult<ScreeningView>>({ c =>
            screenings.page(c, movieId, cinemaId, safeDate, false, safePage, safeSize)
        })
    }

    // 座位图查询：一次读取布局、有效占用与服务端时间，GET 不修改任何订单状态
    public func seatMap(screeningId: Int64): SeatMap {
        db.connection<SeatMap>({ c =>
            let view = match (screenings.findViewById(c, screeningId)) {
                case Some(found) => found
                case None => throw notFound("场次不存在")
            }
            if (view.status != SCREENING_OPEN) { throw notFound("场次已停售") }
            let screening = match (screenings.findById(c, screeningId)) {
                case Some(found) => found
                case None => throw notFound("场次不存在")
            }
            let layout = parseLayout(screening.layoutSnapshot)
            let occupied = orders.listOccupancy(c, screeningId)
            let serverTime = scalarText(c, "SELECT DATE_FORMAT(NOW(3),'%Y-%m-%dT%H:%i:%s+08:00')", [])
            let seats = ArrayList<SeatCell>()
            for (rowIndex in 0..layout.rowCount()) {
                let line = layout.rows[rowIndex].toArray()
                for (colIndex in 0..line.size) {
                    let marker = line[colIndex]
                    if (marker == SEAT_AISLE) { continue }
                    var status = "Available"
                    for (state in occupied) {
                        if (state.rowNo == rowIndex + 1 && state.colNo == colIndex + 1) {
                            if (state.status == ORDER_PAID) {
                                status = "Sold"
                            } else if (!state.expired) {
                                status = "Locked"
                            }
                        }
                    }
                    seats.add(SeatCell(rowIndex + 1, colIndex + 1, seatTypeOf(marker), status,
                        quotePrice(screening.basePriceCents, marker)))
                }
            }
            SeatMap(view, layout.rows, seats, serverTime, screening.priceVersion)
        })
    }
}
