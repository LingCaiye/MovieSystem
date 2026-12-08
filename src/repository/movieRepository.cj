package MovieSystem.repository

import MovieSystem.database.*
import std.collection.*
import std.database.sql.*
import MovieSystem.common.*
import MovieSystem.entity.*

/*
 * 影片仓储接口。
 * 用户端只查询上架影片，管理端可以查询全部状态，因此把 includeOffline 作为参数。
 */
public interface MovieRepository {
    func page(c: Connection, status: String, includeOffline: Bool, page: Int64, pageSize: Int64): PageResult<Movie>
    func findById(c: Connection, movieId: Int64): ?Movie
    func insert(c: Connection, movie: Movie): Int64
    func update(c: Connection, movie: Movie, version: Int64): Bool
}

public class MySqlMovieRepository <: MovieRepository {
    private let columns = "SELECT CAST(movie_id AS CHAR),title,poster_url,CAST(duration AS CHAR),genre," +
        "CAST(rating AS CHAR),DATE_FORMAT(release_date,'%Y-%m-%d'),director,actors,synopsis,status," +
        "CAST(version AS CHAR) FROM t_movie"

    private func map(r: QueryResult): Movie {
        Movie(colInt(r, 1), col(r, 2), col(r, 3), colInt(r, 4), col(r, 5), col(r, 6), col(r, 7),
            col(r, 8), col(r, 9), col(r, 10), col(r, 11), colInt(r, 12))
    }

    public func page(c: Connection, status: String, includeOffline: Bool,
                     page: Int64, pageSize: Int64): PageResult<Movie> {
        let offset = offsetOf(page, pageSize)
        var filter = " WHERE 1=1"
        let args = ArrayList<String>()
        if (status != "") {
            filter += " AND status=?"
            args.add(status)
        }
        if (!includeOffline) {
            filter += " AND status<>'Offline'"
        }
        let items = queryList<Movie>(c, columns + filter + " ORDER BY release_date DESC,movie_id DESC" +
            " LIMIT ${pageSize} OFFSET ${offset}", args.toArray(), { r => map(r) })
        let total = scalarInt(c, "SELECT CAST(COUNT(*) AS CHAR) FROM t_movie" + filter, args.toArray())
        PageResult<Movie>(items, page, pageSize, total)
    }

    public func findById(c: Connection, movieId: Int64): ?Movie {
        queryOne<Movie>(c, columns + " WHERE movie_id=?", ["${movieId}"], { r => map(r) })
    }

    public func insert(c: Connection, movie: Movie): Int64 {
        insertId(c, "INSERT INTO t_movie(title,poster_url,duration,genre,rating,release_date,director,actors,synopsis,status)" +
            " VALUES(?,?,?,?,?,?,?,?,?,?)",
            [movie.title, movie.posterUrl, "${movie.duration}", movie.genre, movie.rating, movie.releaseDate,
             movie.director, movie.actors, movie.synopsis, movie.status])
    }

    // 乐观锁更新：版本号不匹配说明已被其他管理员修改
    public func update(c: Connection, movie: Movie, version: Int64): Bool {
        let affected = execute(c, "UPDATE t_movie SET title=?,poster_url=?,duration=?,genre=?,rating=?," +
            "release_date=?,director=?,actors=?,synopsis=?,status=?,version=version+1" +
            " WHERE movie_id=? AND version=?",
            [movie.title, movie.posterUrl, "${movie.duration}", movie.genre, movie.rating, movie.releaseDate,
             movie.director, movie.actors, movie.synopsis, movie.status, "${movie.movieId}", "${version}"])
        affected == 1
    }
}
