package MovieSystem.job

import MovieSystem.utils.*
import MovieSystem.database.*
import std.collection.*
import std.sync.*
import MovieSystem.entity.*
import MovieSystem.repository.*
import MovieSystem.service.*

/*
 * 超时订单清理任务（ExpiryJob）。
 *
 * 设计要点：
 *   1. 服务就绪后每 30 秒执行一轮，单轮最多处理 100 笔候选订单；
 *   2. 候选查询不加锁，逐笔开启短事务，避免长事务阻塞下单；
 *   3. 每笔都在事务内重新加锁并读取状态，多实例重复执行也安全；
 *   4. 失败只记录日志，下一轮重试；座位可用性另有惰性释放保证。
 */
public class ExpiryJob {
    private let db: Database
    private let orders: OrderRepository
    private let users: UserRepository
    private let orderService: OrderService
    private let intervalSeconds: Int64

    public init(db: Database, orders: OrderRepository, users: UserRepository,
                orderService: OrderService, intervalSeconds: Int64) {
        this.db = db
        this.orders = orders
        this.users = users
        this.orderService = orderService
        this.intervalSeconds = if (intervalSeconds < 5) { 30 } else { intervalSeconds }
    }

    // 常驻循环：分段休眠，停机标志置位后最多等待 1 秒退出
    public func run(stopping: AtomicBool): Unit {
        while (!stopping.load()) {
            try {
                sweepOnce()
            } catch (error: Exception) {
                logWarn("expiry_batch_failed ${error}")
            }
            var waited: Int64 = 0
            while (waited < intervalSeconds && !stopping.load()) {
                sleep(Duration.second)
                waited += 1
            }
        }
        logInfo("expiry_job_stopped")
    }

    // 执行一轮清理，返回本轮成功释放的订单数
    public func sweepOnce(): Int64 {
        let candidates = db.connection<ArrayList<ExpiredOrder>>({ c => orders.listExpired(c, 100) })
        var cleaned: Int64 = 0
        for (candidate in candidates) {
            try {
                if (orderService.expire(candidate.orderId, candidate.screeningId)) {
                    cleaned += 1
                }
            } catch (_: Exception) {
                // 单笔失败不影响整轮；下一轮仍会被扫描到
                logWarn("expiry_failed orderId=${candidate.orderId}")
            }
        }
        try {
            db.connection<Int64>({ c => users.deleteExpiredSessions(c) })
        } catch (_: Exception) {
            logWarn("session_cleanup_failed")
        }
        logInfo("expiry_sweep candidates=${candidates.size} cleaned=${cleaned}")
        cleaned
    }
}
