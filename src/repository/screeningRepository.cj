package MovieSystem.repository

import MovieSystem.utils.*
import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import MovieSystem.common.*
import MovieSystem.entity.*

/*
 * 场次仓储接口。
 * 场次是排片与购票的核心表：用户端按影片/影院/日期查询，
 * 管理端写入前需要检查同影厅时间冲突，下单时需要锁场次行。
 */
public interface ScreeningRepository {
    func page(c: Connection, movieId: Int64, cinemaId: Int64, date: String,
              includeStopped: Bool, page: Int64, pageSize: Int64): PageResult<ScreeningView>
    func findById(c: Connection, screeningId: Int64): ?Screening
    func findViewById(c: Connection, screeningId: Int64): ?ScreeningView
    func lockById(c: Connection, screeningId: Int64): ?Screening
    func insert(c: Connection, screening: Screening): Int64
    func update(c: Connection, screening: Screening, version: Int64): Bool
    func stop(c: Connection, screeningId: Int64, version: Int64): Bool
    func hasConflict(c: Connection, hallId: Int64, startTime: String, endTime: String, excludeId: Int64): Bool
    func sellable(c: Connection, screeningId: Int64): Bool
    func countOrders(c: Connection, screeningId: Int64): Int64
    func delete(c: Connection, screeningId: Int64): Bool
}

public class MySqlScreeningRepository <: ScreeningRepository {
    // 列表查询联出影片、影院、影厅名称，避免客户端二次请求
    private let viewColumns = "SELECT CAST(s.screening_id AS CHAR),CAST(s.movie_id AS CHAR),m.title," +
        "CAST(k.cinema_id AS CHAR),k.name,CAST(s.hall_id AS CHAR),h.name," +
        "DATE_FORMAT(s.start_time,'%Y-%m-%dT%H:%i:%s+08:00'),DATE_FORMAT(s.end_time,'%Y-%m-%dT%H:%i:%s+08:00')," +
        "CAST(CAST(s.base_price*100 AS SIGNED) AS CHAR),s.language,s.screen_type,s.status,CAST(s.price_version AS CHAR),CAST(s.version AS CHAR)" +
        " FROM t_screening s JOIN t_movie m ON m.movie_id=s.movie_id" +
        " JOIN t_hall h ON h.hall_id=s.hall_id JOIN t_cinema k ON k.cinema_id=h.cinema_id"
    private let entityColumns = "SELECT CAST(screening_id AS CHAR),CAST(movie_id AS CHAR),CAST(hall_id AS CHAR)," +
        "DATE_FORMAT(start_time,'%Y-%m-%dT%H:%i:%s+08:00'),DATE_FORMAT(end_time,'%Y-%m-%dT%H:%i:%s+08:00')," +
        "CAST(CAST(base_price*100 AS SIGNED) AS CHAR),language,screen_type,status,CAST(seat_layout_snapshot AS CHAR)," +
        "CAST(price_version AS CHAR),CAST(version AS CHAR) FROM t_screening"

    private func mapView(r: QueryResult): ScreeningView {
        ScreeningView(colInt(r, 1), colInt(r, 2), col(r, 3), colInt(r, 4), col(r, 5), colInt(r, 6), col(r, 7),
            col(r, 8), col(r, 9), colInt(r, 10), col(r, 11), col(r, 12), col(r, 13), colInt(r, 14), colInt(r, 15))
    }

    private func map(r: QueryResult): Screening {
        Screening(colInt(r, 1), colInt(r, 2), colInt(r, 3), col(r, 4), col(r, 5), colInt(r, 6), col(r, 7),
            col(r, 8), col(r, 9), col(r, 10), colInt(r, 11), colInt(r, 12))
    }

    public func page(c: Connection, movieId: Int64, cinemaId: Int64, date: String,
                     includeStopped: Bool, page: Int64, pageSize: Int64): PageResult<ScreeningView> {
        let offset = offsetOf(page, pageSize)
        var filter = " WHERE 1=1"
        let args = ArrayList<String>()
        if (movieId > 0) {
            filter += " AND s.movie_id=?"
            args.add("${movieId}")
        }
        if (cinemaId > 0) {
            filter += " AND k.cinema_id=?"
            args.add("${cinemaId}")
        }
        if (date != "") {
            filter += " AND s.start_time>=? AND s.start_time<DATE_ADD(?,INTERVAL 1 DAY)"
            args.add(date)
            args.add(date)
        }
        if (includeStopped) {
            filter += " AND s.start_time>NOW(3)"
        } else {
            filter += " AND s.status='Open' AND s.start_time>NOW(3) AND m.status<>'Offline'"
        }
        let items = queryList<ScreeningView>(c, viewColumns + filter +
            " ORDER BY s.start_time,s.screening_id LIMIT ${pageSize} OFFSET ${offset}", args.toArray(), { r => mapView(r) })
        let total = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_screening s" +
            " JOIN t_hall h ON h.hall_id=s.hall_id JOIN t_cinema k ON k.cinema_id=h.cinema_id" +
            " JOIN t_movie m ON m.movie_id=s.movie_id" + filter, args.toArray())
        PageResult<ScreeningView>(items, page, pageSize, total)
    }

    public func findById(c: Connection, screeningId: Int64): ?Screening {
        queryOne<Screening>(c, entityColumns + " WHERE screening_id=?", ["${screeningId}"], { r => map(r) })
    }

    public func findViewById(c: Connection, screeningId: Int64): ?ScreeningView {
        queryOne<ScreeningView>(c, viewColumns + " WHERE s.screening_id=?", ["${screeningId}"], { r => mapView(r) })
    }

    // 下单事务内的锁定读：同一场次的并发下单在这里串行化
    public func lockById(c: Connection, screeningId: Int64): ?Screening {
        queryOne<Screening>(c, entityColumns + " WHERE screening_id=? FOR UPDATE", ["${screeningId}"], { r => map(r) })
    }

    public func insert(c: Connection, screening: Screening): Int64 {
        insertId(c, "INSERT INTO t_screening(movie_id,hall_id,start_time,end_time,base_price,language,screen_type," +
            "status,seat_layout_snapshot,price_version,version) VALUES(?,?,?,?,?,?,?,'Open',?,1,1)",
            ["${screening.movieId}", "${screening.hallId}", screening.startTime, screening.endTime,
             formatYuan(screening.basePriceCents), screening.language, screening.screenType, screening.layoutSnapshot])
    }

    // 修改排片：任何改动都提升 price_version，使旧报价与旧购物车失效
    public func update(c: Connection, screening: Screening, version: Int64): Bool {
        let affected = execute(c, "UPDATE t_screening SET movie_id=?,hall_id=?,start_time=?,end_time=?,base_price=?,language=?," +
            "screen_type=?,status=?,seat_layout_snapshot=?,price_version=price_version+1,version=version+1" +
            " WHERE screening_id=? AND version=?",
            ["${screening.movieId}", "${screening.hallId}", screening.startTime, screening.endTime,
             formatYuan(screening.basePriceCents), screening.language, screening.screenType,
             screening.status, screening.layoutSnapshot, "${screening.screeningId}", "${version}"])
        affected == 1
    }

    public func stop(c: Connection, screeningId: Int64, version: Int64): Bool {
        let affected = execute(c, "UPDATE t_screening SET status='Stopped',version=version+1" +
            " WHERE screening_id=? AND version=?", ["${screeningId}", "${version}"])
        affected == 1
    }

    // 时间重叠判定：newStart < oldEnd 且 newEnd > oldStart
    public func hasConflict(c: Connection, hallId: Int64, startTime: String, endTime: String, excludeId: Int64): Bool {
        scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_screening WHERE hall_id=? AND screening_id<>?" +
            " AND start_time<? AND end_time>? AND status='Open'",
            ["${hallId}", "${excludeId}", endTime, startTime]) > 0
    }

    // 可售判定：场次开放、影片未下架、尚未开场
    public func sellable(c: Connection, screeningId: Int64): Bool {
        scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_screening s" +
            " JOIN t_movie m ON m.movie_id=s.movie_id WHERE s.screening_id=? AND s.status='Open'" +
            " AND m.status<>'Offline' AND s.start_time>NOW(3)", ["${screeningId}"]) > 0
    }

    public func countOrders(c: Connection, screeningId: Int64): Int64 {
        scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_order WHERE screening_id=?", ["${screeningId}"])
    }

    public func delete(c: Connection, screeningId: Int64): Bool {
        execute(c, "DELETE FROM t_screening WHERE screening_id=?", ["${screeningId}"]) == 1
    }
}
