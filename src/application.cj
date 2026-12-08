package MovieSystem

import MovieSystem.database.*
import MovieSystem.config.*
import MovieSystem.controller.*
import MovieSystem.job.*
import MovieSystem.middleware.Router
import MovieSystem.repository.*
import MovieSystem.service.*

/*
 * 组合根（Composition Root）。
 *
 * 依赖装配只在这里发生，装配顺序固定为：
 *   Repository（数据访问实现） -> Service（业务实现） -> Controller -> Router
 * 各层只依赖下一层的接口，因此替换仓储实现（例如测试用的内存实现）
 * 或为服务编写单元测试时都不需要改动控制器。
 */
public class Application {
    public let config: Config
    public let db: Database
    public let authService: AuthService
    public let router: Router
    public let expiryJob: ExpiryJob

    public init(config: Config) {
        let database = Database(config)

        // 1. 仓储层
        let users: UserRepository = MySqlUserRepository()
        let movies: MovieRepository = MySqlMovieRepository()
        let cinemas: CinemaRepository = MySqlCinemaRepository()
        let halls: HallRepository = MySqlHallRepository()
        let screenings: ScreeningRepository = MySqlScreeningRepository()
        let orders: OrderRepository = MySqlOrderRepository()

        // 2. 服务层
        let authService = AuthService(database, users)
        let movieService = MovieService(database, movies, cinemas)
        let screeningService = ScreeningService(database, screenings, orders)
        let orderService = OrderService(database, users, screenings, orders)
        let adminService = AdminService(database, movies, cinemas, halls, screenings, orders)

        // 3. 控制器层
        let authController = AuthController(authService)
        let movieController = MovieController(movieService)
        let screeningController = ScreeningController(screeningService)
        let orderController = OrderController(orderService)
        let adminController = AdminController(adminService)

        // 4. 路由与后台任务
        this.config = config
        this.db = database
        this.authService = authService
        this.router = Router(database, authService, authController, movieController,
            screeningController, orderController, adminController)
        this.expiryJob = ExpiryJob(database, orders, users, orderService, config.expiryScanSeconds)
    }
}
