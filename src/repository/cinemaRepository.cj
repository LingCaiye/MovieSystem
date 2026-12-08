package MovieSystem.repository

import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import MovieSystem.common.*
import MovieSystem.entity.*

/*
 * 影院与影厅仓储接口。
 * 两者是“影院 1—N 影厅”的聚合关系，放在同一文件便于对照表结构。
 */
public interface CinemaRepository {
    func page(c: Connection, city: String, page: Int64, pageSize: Int64): PageResult<Cinema>
    func findById(c: Connection, cinemaId: Int64): ?Cinema
    func insert(c: Connection, cinema: Cinema): Int64
    func update(c: Connection, cinema: Cinema, version: Int64): Bool
}

public interface HallRepository {
    func listByCinema(c: Connection, cinemaId: Int64): ArrayList<Hall>
    func findById(c: Connection, hallId: Int64): ?Hall
    func lockById(c: Connection, hallId: Int64): ?Hall
    func insert(c: Connection, hall: Hall): Int64
    func update(c: Connection, hall: Hall, version: Int64): Bool
}

public class MySqlCinemaRepository <: CinemaRepository {
    private let columns = "SELECT CAST(cinema_id AS CHAR),name,address,phone,city,CAST(version AS CHAR) FROM t_cinema"

    private func map(r: QueryResult): Cinema {
        Cinema(colInt(r, 1), col(r, 2), col(r, 3), col(r, 4), col(r, 5), colInt(r, 6))
    }

    public func page(c: Connection, city: String, page: Int64, pageSize: Int64): PageResult<Cinema> {
        let offset = offsetOf(page, pageSize)
        var filter = " WHERE 1=1"
        let args = ArrayList<String>()
        if (city != "") {
            filter += " AND city=?"
            args.add(city)
        }
        let items = queryList<Cinema>(c, columns + filter + " ORDER BY cinema_id LIMIT ${pageSize} OFFSET ${offset}",
            args.toArray(), { r => map(r) })
        let total = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_cinema" + filter, args.toArray())
        PageResult<Cinema>(items, page, pageSize, total)
    }

    public func findById(c: Connection, cinemaId: Int64): ?Cinema {
        queryOne<Cinema>(c, columns + " WHERE cinema_id=?", ["${cinemaId}"], { r => map(r) })
    }

    public func insert(c: Connection, cinema: Cinema): Int64 {
        insertId(c, "INSERT INTO t_cinema(name,address,phone,city) VALUES(?,?,?,?)",
            [cinema.name, cinema.address, cinema.phone, cinema.city])
    }

    public func update(c: Connection, cinema: Cinema, version: Int64): Bool {
        let affected = execute(c, "UPDATE t_cinema SET name=?,address=?,phone=?,city=?,version=version+1" +
            " WHERE cinema_id=? AND version=?", [cinema.name, cinema.address, cinema.phone, cinema.city,
            "${cinema.cinemaId}", "${version}"])
        affected == 1
    }
}

public class MySqlHallRepository <: HallRepository {
    private let columns = "SELECT CAST(hall_id AS CHAR),CAST(cinema_id AS CHAR),name," +
        "CAST(seat_layout AS CHAR),CAST(version AS CHAR) FROM t_hall"

    private func map(r: QueryResult): Hall {
        Hall(colInt(r, 1), colInt(r, 2), col(r, 3), col(r, 4), colInt(r, 5))
    }

    public func listByCinema(c: Connection, cinemaId: Int64): ArrayList<Hall> {
        queryList<Hall>(c, columns + " WHERE cinema_id=? ORDER BY hall_id", ["${cinemaId}"], { r => map(r) })
    }

    public func findById(c: Connection, hallId: Int64): ?Hall {
        queryOne<Hall>(c, columns + " WHERE hall_id=?", ["${hallId}"], { r => map(r) })
    }

    // 排片前锁定影厅行，避免同一影厅被并发写入重叠场次
    public func lockById(c: Connection, hallId: Int64): ?Hall {
        queryOne<Hall>(c, columns + " WHERE hall_id=? FOR UPDATE", ["${hallId}"], { r => map(r) })
    }

    public func insert(c: Connection, hall: Hall): Int64 {
        insertId(c, "INSERT INTO t_hall(cinema_id,name,seat_layout) VALUES(?,?,?)",
            ["${hall.cinemaId}", hall.name, hall.seatLayout])
    }

    public func update(c: Connection, hall: Hall, version: Int64): Bool {
        let affected = execute(c, "UPDATE t_hall SET name=?,seat_layout=?,version=version+1" +
            " WHERE hall_id=? AND version=?", [hall.name, hall.seatLayout, "${hall.hallId}", "${version}"])
        affected == 1
    }
}
