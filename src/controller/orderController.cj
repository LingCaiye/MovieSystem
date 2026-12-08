package MovieSystem.controller

import MovieSystem.service.*
import MovieSystem.vo.*

/*
 * 订单控制器（需登录）。
 * 下单需要 Idempotency-Key 请求头；支付、取消、退票按订单状态幂等。
 */
public class OrderController {
    private let orders: OrderService

    public init(orders: OrderService) {
        this.orders = orders
    }

    // POST /api/v1/orders
    public func create(rc: RequestContext): ApiResult {
        let user = rc.requireUser()
        let result = orders.create(user, rc.header("Idempotency-Key"), rc.json())
        // 首次创建返回 201，幂等重放返回 200
        ApiResult(if (result.replay) { 200u16 } else { 201u16 }, orderJson(result.detail))
    }

    // GET /api/v1/orders?status=Pending
    public func list(rc: RequestContext): ApiResult {
        let user = rc.requireUser()
        let result = orders.list(user, rc.query("status", ""), rc.page(), rc.pageSize())
        ok(pageJson(result, { order => orderSummaryJson(order) }))
    }

    // GET /api/v1/orders/{id}
    public func detail(rc: RequestContext): ApiResult {
        ok(orderJson(orders.detail(rc.requireUser(), rc.pathId())))
    }

    // POST /api/v1/orders/{id}/pay | cancel | refund
    public func pay(rc: RequestContext): ApiResult {
        ok(orderJson(orders.change(rc.requireUser(), rc.pathId(), "pay")))
    }

    public func cancel(rc: RequestContext): ApiResult {
        ok(orderJson(orders.change(rc.requireUser(), rc.pathId(), "cancel")))
    }

    public func refund(rc: RequestContext): ApiResult {
        ok(orderJson(orders.change(rc.requireUser(), rc.pathId(), "refund")))
    }
}
