package MovieSystem.exception

/*
 * 业务异常。
 * Controller / Service / Repository 三层遇到可预期的业务错误时统一抛出本异常，
 * 由路由层捕获并转换为标准错误响应；响应体只暴露稳定的错误码和面向用户的提示，
 * 不包含 SQL、堆栈或连接信息。
 */
public class ApiException <: Exception {
    public let status: UInt16   // HTTP 状态码
    public let code: String     // 业务错误码，如 SEAT_CONFLICT
    public let detail: String   // 面向用户的中文提示

    public init(status: UInt16, code: String, detail: String) {
        super(detail)
        this.status = status
        this.code = code
        this.detail = detail
    }
}

// 常用错误构造器：把状态码与错误码的对应关系集中在一处
public func validationError(detail: String): ApiException { ApiException(400u16, "VALIDATION_ERROR", detail) }
public func authRequired(detail: String): ApiException { ApiException(401u16, "AUTH_REQUIRED", detail) }
public func forbidden(detail: String): ApiException { ApiException(403u16, "FORBIDDEN", detail) }
public func notFound(detail: String): ApiException { ApiException(404u16, "NOT_FOUND", detail) }
public func conflict(code: String, detail: String): ApiException { ApiException(409u16, code, detail) }
public func unavailable(code: String, detail: String): ApiException { ApiException(503u16, code, detail) }
