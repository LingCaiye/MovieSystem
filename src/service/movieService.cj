package MovieSystem.service

import MovieSystem.enums.*
import MovieSystem.exception.*
import MovieSystem.database.*
import std.collection.*
import MovieSystem.common.*
import MovieSystem.entity.*
import MovieSystem.repository.*

/*
 * 影片与影院查询服务（用户侧）。
 * 只读业务：分页浏览、详情、影院列表；不做写操作，因此无需事务。
 */
public class MovieService {
    private let db: Database
    private let movies: MovieRepository
    private let cinemas: CinemaRepository

    public init(db: Database, movies: MovieRepository, cinemas: CinemaRepository) {
        this.db = db
        this.movies = movies
        this.cinemas = cinemas
    }

    // 影片分页：status 为空表示全部上架状态，不包括已下架
    public func listMovies(status: String, page: Int64, pageSize: Int64): PageResult<Movie> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        if (status != "" && status != MOVIE_COMING && status != MOVIE_ON_SHOW) {
            throw validationError("status 只允许 Coming 或 OnShow")
        }
        db.connection<PageResult<Movie>>({ c => movies.page(c, status, false, safePage, safeSize) })
    }

    // 影片详情：已下架影片对用户不可见
    public func movieDetail(movieId: Int64): Movie {
        let movie = match (db.connection<?Movie>({ c => movies.findById(c, movieId) })) {
            case Some(found) => found
            case None => throw notFound("影片不存在")
        }
        if (movie.status == MOVIE_OFFLINE) { throw notFound("影片已下架") }
        movie
    }

    // 影院列表：可按城市筛选
    public func listCinemas(city: String, page: Int64, pageSize: Int64): PageResult<Cinema> {
        let (safePage, safeSize) = normalizePage(page, pageSize)
        if (city.size > 20) { throw validationError("城市名称过长") }
        db.connection<PageResult<Cinema>>({ c => cinemas.page(c, city, safePage, safeSize) })
    }
}
