package MovieSystem.repository

import MovieSystem.utils.*
import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import MovieSystem.common.*
import MovieSystem.entity.*

/*
 * 订单仓储接口。
 * 订单、订单座位明细、座位锁三张表在同一聚合内，因此由一个仓储统一维护；
 * 所有写入方法都在调用方传入的事务连接上执行，保证订单与座位状态同时生效。
 */
public interface OrderRepository {
    func findByKey(c: Connection, userId: Int64, key: String): ?Order
    func findByIdAndUser(c: Connection, orderId: Int64, userId: Int64): ?Order
    func findById(c: Connection, orderId: Int64): ?Order
    func lockById(c: Connection, orderId: Int64): ?Order
    func timingFlags(c: Connection, orderId: Int64): (Bool, Bool)
    func countPending(c: Connection, userId: Int64): Int64
    func pageByUser(c: Connection, userId: Int64, status: String, page: Int64, pageSize: Int64): PageResult<Order>
    func pageAdmin(c: Connection, status: String, screeningId: Int64, dateFrom: String, dateTo: String,
                   page: Int64, pageSize: Int64): PageResult<Order>
    func insert(c: Connection, userId: Int64, screeningId: Int64, totalCents: Int64, key: String,
                requestHash: String): Int64
    func markPaid(c: Connection, orderId: Int64, ticketCode: String): Unit
    func markCancelled(c: Connection, orderId: Int64): Unit
    func markExpired(c: Connection, orderId: Int64): Unit
    func markRefunded(c: Connection, orderId: Int64): Unit
    func listExpired(c: Connection, limit: Int64): ArrayList<ExpiredOrder>
    func insertSeat(c: Connection, seat: OrderSeat): Unit
    func insertLock(c: Connection, orderId: Int64, screeningId: Int64, rowNo: Int64, colNo: Int64): Unit
    func listSeats(c: Connection, orderId: Int64): ArrayList<OrderSeat>
    func findOccupancy(c: Connection, screeningId: Int64, rowNo: Int64, colNo: Int64): ?SeatOccupancy
    func listOccupancy(c: Connection, screeningId: Int64): ArrayList<SeatState>
    func releaseSeats(c: Connection, orderId: Int64): Unit
    func deleteLocks(c: Connection, orderId: Int64): Unit
    func statistics(c: Connection, dateFrom: String, dateTo: String, cinemaId: Int64): SalesStatistics
}

public class MySqlOrderRepository <: OrderRepository {
    private let columns = "SELECT CAST(o.order_id AS CHAR),CAST(o.user_id AS CHAR),CAST(o.screening_id AS CHAR)," +
        "CAST(CAST(o.total_amount*100 AS SIGNED) AS CHAR),o.status," +
        "DATE_FORMAT(o.created_at,'%Y-%m-%dT%H:%i:%s+08:00')," +
        "DATE_FORMAT(o.pay_deadline,'%Y-%m-%dT%H:%i:%s+08:00')," +
        "IFNULL(DATE_FORMAT(o.paid_at,'%Y-%m-%dT%H:%i:%s+08:00'),'')," +
        "IFNULL(DATE_FORMAT(o.closed_at,'%Y-%m-%dT%H:%i:%s+08:00'),'')," +
        "IFNULL(DATE_FORMAT(o.refunded_at,'%Y-%m-%dT%H:%i:%s+08:00'),'')," +
        "IFNULL(o.ticket_code,''),o.idempotency_key,o.request_hash,o.movie_title,o.cinema_name,o.hall_name," +
        "DATE_FORMAT(o.screening_start,'%Y-%m-%dT%H:%i:%s+08:00') FROM t_order o"

    private func map(r: QueryResult): Order {
        Order(colInt(r, 1), colInt(r, 2), colInt(r, 3), colInt(r, 4), col(r, 5), col(r, 6), col(r, 7),
            col(r, 8), col(r, 9), col(r, 10), col(r, 11), col(r, 12), col(r, 13), col(r, 14), col(r, 15),
            col(r, 16), col(r, 17))
    }

    private func mapSeat(r: QueryResult): OrderSeat {
        OrderSeat(colInt(r, 1), colInt(r, 2), colInt(r, 3), colInt(r, 4), col(r, 5), colInt(r, 6))
    }

    // 幂等键查询：同一用户同一键只应存在一笔订单
    public func findByKey(c: Connection, userId: Int64, key: String): ?Order {
        queryOne<Order>(c, columns + " WHERE o.user_id=? AND o.idempotency_key=?",
            ["${userId}", key], { r => map(r) })
    }

    public func findByIdAndUser(c: Connection, orderId: Int64, userId: Int64): ?Order {
        queryOne<Order>(c, columns + " WHERE o.order_id=? AND o.user_id=?",
            ["${orderId}", "${userId}"], { r => map(r) })
    }

    // 管理端查看任意订单
    public func findById(c: Connection, orderId: Int64): ?Order {
        queryOne<Order>(c, columns + " WHERE o.order_id=?", ["${orderId}"], { r => map(r) })
    }

    // 锁订单行：支付、取消、退款、清理都以该锁串行化
    public func lockById(c: Connection, orderId: Int64): ?Order {
        queryOne<Order>(c, columns + " WHERE o.order_id=? FOR UPDATE", ["${orderId}"], { r => map(r) })
    }

    // 由数据库判定是否已过支付截止时间、是否已开场，避免客户端时间不可信
    public func timingFlags(c: Connection, orderId: Int64): (Bool, Bool) {
        queryOne<(Bool, Bool)>(c, "SELECT CAST(IF(pay_deadline<=NOW(3),1,0) AS CHAR)," +
            "CAST(IF(screening_start<=NOW(3),1,0) AS CHAR) FROM t_order WHERE order_id=?",
            ["${orderId}"], { r => (colInt(r, 1) == 1, colInt(r, 2) == 1) }).getOrThrow()
    }

    // 统计用户当前有效待支付订单数，用于“每人最多 3 笔”限制
    public func countPending(c: Connection, userId: Int64): Int64 {
        scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order" +
            " WHERE user_id=? AND status='Pending' AND pay_deadline>NOW(3)", ["${userId}"])
    }

    public func pageByUser(c: Connection, userId: Int64, status: String,
                           page: Int64, pageSize: Int64): PageResult<Order> {
        let offset = offsetOf(page, pageSize)
        var filter = " WHERE o.user_id=?"
        let args = ArrayList<String>()
        args.add("${userId}")
        if (status != "") {
            filter += " AND o.status=?"
            args.add(status)
        }
        let items = queryList<Order>(c, columns + filter +
            " ORDER BY o.created_at DESC,o.order_id DESC LIMIT ${pageSize} OFFSET ${offset}",
            args.toArray(), { r => map(r) })
        let total = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order o" + filter, args.toArray())
        PageResult<Order>(items, page, pageSize, total)
    }

    // 管理端跨用户查询：按创建时间区间、场次与状态筛选
    public func pageAdmin(c: Connection, status: String, screeningId: Int64, dateFrom: String, dateTo: String,
                          page: Int64, pageSize: Int64): PageResult<Order> {
        let offset = offsetOf(page, pageSize)
        var filter = " WHERE 1=1"
        let args = ArrayList<String>()
        if (status != "") {
            filter += " AND o.status=?"
            args.add(status)
        }
        if (screeningId > 0) {
            filter += " AND o.screening_id=?"
            args.add("${screeningId}")
        }
        if (dateFrom != "") {
            filter += " AND o.created_at>=?"
            args.add(dateFrom + " 00:00:00")
        }
        if (dateTo != "") {
            filter += " AND o.created_at<DATE_ADD(?,INTERVAL 1 DAY)"
            args.add(dateTo + " 00:00:00")
        }
        let items = queryList<Order>(c, columns + filter +
            " ORDER BY o.created_at DESC,o.order_id DESC LIMIT ${pageSize} OFFSET ${offset}",
            args.toArray(), { r => map(r) })
        let total = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order o" + filter, args.toArray())
        PageResult<Order>(items, page, pageSize, total)
    }

    // 下单：影片、影院、影厅与开场时间由服务端从数据库取快照，客户端无法伪造
    public func insert(c: Connection, userId: Int64, screeningId: Int64, totalCents: Int64,
                       key: String, requestHash: String): Int64 {
        // mariadb-driver 2.0.2 的 update() 按 VALUES 解析插入语句。在下单事务内先取已锁场次的快照。
        let (movieTitle, cinemaName, hallName, startTime) = queryOne<(String, String, String, String)>(c,
            "SELECT m.title,k.name,h.name,CAST(s.start_time AS CHAR) FROM t_screening s" +
            " JOIN t_movie m ON m.movie_id=s.movie_id JOIN t_hall h ON h.hall_id=s.hall_id" +
            " JOIN t_cinema k ON k.cinema_id=h.cinema_id WHERE s.screening_id=?",
            ["${screeningId}"], { r => (col(r, 1), col(r, 2), col(r, 3), col(r, 4)) }).getOrThrow()
        insertId(c, "INSERT INTO t_order(user_id,screening_id,total_amount,status,created_at,pay_deadline," +
            "idempotency_key,request_hash,movie_title,cinema_name,hall_name,screening_start)" +
            " VALUES(?,?,?,'Pending',NOW(3),LEAST(CAST(? AS DATETIME(3)),NOW(3)+INTERVAL 15 MINUTE),?,?,?,?,?,?)",
            ["${userId}", "${screeningId}", formatYuan(totalCents), startTime, key, requestHash,
             movieTitle, cinemaName, hallName, startTime])
    }

    public func markPaid(c: Connection, orderId: Int64, ticketCode: String): Unit {
        execute(c, "UPDATE t_order SET status='Paid',paid_at=NOW(3),ticket_code=? WHERE order_id=?",
            [ticketCode, "${orderId}"])
        ()
    }

    public func markCancelled(c: Connection, orderId: Int64): Unit {
        execute(c, "UPDATE t_order SET status='Cancelled',closed_at=NOW(3) WHERE order_id=?", ["${orderId}"])
        ()
    }

    public func markExpired(c: Connection, orderId: Int64): Unit {
        execute(c, "UPDATE t_order SET status='Expired',closed_at=NOW(3) WHERE order_id=?", ["${orderId}"])
        ()
    }

    public func markRefunded(c: Connection, orderId: Int64): Unit {
        execute(c, "UPDATE t_order SET status='Refunded',refunded_at=NOW(3),closed_at=NOW(3) WHERE order_id=?",
            ["${orderId}"])
        ()
    }

    // 后台清理候选：只取主键与场次，不带锁，避免长事务
    public func listExpired(c: Connection, limit: Int64): ArrayList<ExpiredOrder> {
        queryList<ExpiredOrder>(c, "SELECT CAST(order_id AS CHAR),CAST(screening_id AS CHAR) FROM t_order" +
            " WHERE status='Pending' AND pay_deadline<=NOW(3) ORDER BY pay_deadline,order_id" +
            " LIMIT ${limit}", [], { r => ExpiredOrder(colInt(r, 1), colInt(r, 2)) })
    }

    public func insertSeat(c: Connection, seat: OrderSeat): Unit {
        execute(c, "INSERT INTO t_order_seat(order_id,screening_id,row_no,col_no,seat_type,unit_price)" +
            " VALUES(?,?,?,?,?,?)",
            ["${seat.orderId}", "${seat.screeningId}", "${seat.rowNo}", "${seat.colNo}", seat.seatType,
             formatYuan(seat.unitPriceCents)])
        ()
    }

    // 临时锁的过期时间直接取自订单的 pay_deadline，避免两处时间不一致
    public func insertLock(c: Connection, orderId: Int64, screeningId: Int64, rowNo: Int64, colNo: Int64): Unit {
        execute(c, "INSERT INTO t_seat_lock(order_id,screening_id,row_no,col_no,expires_at)" +
            " VALUES(?,?,?,?,(SELECT pay_deadline FROM t_order WHERE order_id=?))",
            ["${orderId}", "${screeningId}", "${rowNo}", "${colNo}", "${orderId}"])
        ()
    }

    public func listSeats(c: Connection, orderId: Int64): ArrayList<OrderSeat> {
        queryList<OrderSeat>(c, "SELECT CAST(order_id AS CHAR),CAST(screening_id AS CHAR),CAST(row_no AS CHAR)," +
            "CAST(col_no AS CHAR),seat_type,CAST(CAST(unit_price*100 AS SIGNED) AS CHAR) FROM t_order_seat" +
            " WHERE order_id=? ORDER BY row_no,col_no", ["${orderId}"], { r => mapSeat(r) })
    }

    // 查询某座位的有效占用并加锁：是下单防超卖的最终仲裁点
    public func findOccupancy(c: Connection, screeningId: Int64, rowNo: Int64, colNo: Int64): ?SeatOccupancy {
        queryOne<SeatOccupancy>(c, "SELECT CAST(o.order_id AS CHAR),o.status," +
            "CAST(IF(o.status='Pending' AND o.pay_deadline<=NOW(3),1,0) AS CHAR),d.seat_type" +
            " FROM t_order_seat d JOIN t_order o ON o.order_id=d.order_id" +
            " WHERE d.screening_id=? AND d.row_no=? AND d.col_no=? AND d.occupy_tag=1 FOR UPDATE",
            ["${screeningId}", "${rowNo}", "${colNo}"],
            { r => SeatOccupancy(colInt(r, 1), col(r, 2), colInt(r, 3) == 1, col(r, 4)) })
    }

    // 座位图所需的全部有效占用，不带 FOR UPDATE，避免浏览请求加锁
    public func listOccupancy(c: Connection, screeningId: Int64): ArrayList<SeatState> {
        queryList<SeatState>(c, "SELECT CAST(d.row_no AS CHAR),CAST(d.col_no AS CHAR)," +
            "CAST(o.order_id AS CHAR),o.status,CAST(IF(o.status='Pending' AND o.pay_deadline<=NOW(3),1,0) AS CHAR)" +
            " FROM t_order_seat d JOIN t_order o ON o.order_id=d.order_id" +
            " WHERE d.screening_id=? AND d.occupy_tag=1", ["${screeningId}"],
            { r => SeatState(colInt(r, 1), colInt(r, 2), colInt(r, 3), col(r, 4), colInt(r, 5) == 1) })
    }

    // 释放座位：只写释放时间，不删除明细，历史订单仍可查证
    public func releaseSeats(c: Connection, orderId: Int64): Unit {
        execute(c, "UPDATE t_order_seat SET released_at=NOW(3) WHERE order_id=? AND released_at IS NULL",
            ["${orderId}"])
        ()
    }

    public func deleteLocks(c: Connection, orderId: Int64): Unit {
        execute(c, "DELETE FROM t_seat_lock WHERE order_id=?", ["${orderId}"])
        ()
    }

    // 票房统计：销售口径按支付时间，退款口径按退款时间，二者分别求和避免 JOIN 放大金额
    public func statistics(c: Connection, dateFrom: String, dateTo: String, cinemaId: Int64): SalesStatistics {
        let joinHall = " JOIN t_screening s ON s.screening_id=o.screening_id" +
            " JOIN t_hall h ON h.hall_id=s.hall_id"
        let cinemaFilter = if (cinemaId > 0) { " AND h.cinema_id=${cinemaId}" } else { "" }
        let range = " AND o.paid_at>=? AND o.paid_at<DATE_ADD(?,INTERVAL 1 DAY)"
        let paidArgs = [dateFrom, dateTo]
        let screenings = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_screening s" +
            " JOIN t_hall h ON h.hall_id=s.hall_id WHERE s.start_time>=? AND s.start_time<DATE_ADD(?,INTERVAL 1 DAY)" +
            (if (cinemaId > 0) { " AND h.cinema_id=${cinemaId}" } else { "" }), paidArgs)
        let orders = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order o" + joinHall +
            " WHERE o.status IN ('Paid','Refunded')" + range + cinemaFilter, paidArgs)
        let sales = scalarInt(c, "SELECT IFNULL(CAST(CAST(SUM(o.total_amount*100) AS DECIMAL(65,0)) AS CHAR),'0') FROM t_order o" +
            joinHall + " WHERE o.status IN ('Paid','Refunded')" + range + cinemaFilter, paidArgs)
        let tickets = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order_seat d" +
            " JOIN t_order o ON o.order_id=d.order_id" + joinHall +
            " WHERE o.status IN ('Paid','Refunded')" + range + cinemaFilter, paidArgs)
        let refunds = scalarInt(c, "SELECT IFNULL(CAST(CAST(SUM(o.total_amount*100) AS DECIMAL(65,0)) AS CHAR),'0') FROM t_order o" +
            joinHall + " WHERE o.status='Refunded' AND o.refunded_at>=? AND o.refunded_at<DATE_ADD(?,INTERVAL 1 DAY)" +
            cinemaFilter, paidArgs)
        let refundTickets = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order_seat d" +
            " JOIN t_order o ON o.order_id=d.order_id" + joinHall +
            " WHERE o.status='Refunded' AND o.refunded_at>=? AND o.refunded_at<DATE_ADD(?,INTERVAL 1 DAY)" +
            cinemaFilter, paidArgs)
        SalesStatistics(screenings, orders, tickets, sales, refunds, refundTickets)
    }
}
