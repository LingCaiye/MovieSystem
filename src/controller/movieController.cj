package MovieSystem.controller

import MovieSystem.service.*
import MovieSystem.vo.*

/*
 * 影片与影院控制器（用户侧，只读）。
 */
public class MovieController {
    private let movies: MovieService

    public init(movies: MovieService) {
        this.movies = movies
    }

    // GET /api/v1/movies?status=OnShow&page=1&pageSize=20
    public func list(rc: RequestContext): ApiResult {
        let result = movies.listMovies(rc.query("status", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { movie => movieJson(movie) }))
    }

    // GET /api/v1/movies/{id}
    public func detail(rc: RequestContext): ApiResult {
        ok(movieJson(movies.movieDetail(rc.pathId())))
    }

    // GET /api/v1/cinemas?city=西安
    public func cinemas(rc: RequestContext): ApiResult {
        let result = movies.listCinemas(rc.query("city", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { cinema => cinemaJson(cinema) }))
    }
}
