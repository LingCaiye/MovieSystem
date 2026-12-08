package MovieSystem.controller

import MovieSystem.utils.*
import MovieSystem.exception.*
import std.collection.*
import stdx.encoding.json.*
import stdx.net.http.*
import MovieSystem.entity.*

/*
 * 控制器层的请求上下文。
 * 把 HttpContext 中与业务无关的细节（读请求体、解析查询串、取路径参数、鉴权结果）
 * 收拢到一个对象里，控制器方法因此只保留“取参数 -> 调服务 -> 返回结果”三步。
 */

// 控制器返回值：HTTP 状态码 + 已序列化的 data
public class ApiResult {
    public let status: UInt16
    public let data: JsonValue

    public init(status: UInt16, data: JsonValue) {
        this.status = status
        this.data = data
    }
}

public func ok(data: JsonValue): ApiResult { ApiResult(200u16, data) }
public func created(data: JsonValue): ApiResult { ApiResult(201u16, data) }

public class RequestContext {
    public let http: HttpContext
    public let traceId: String
    private let pathParams: ArrayList<(String, String)>
    public var identity: ?Identity = None

    public init(http: HttpContext, traceId: String, pathParams: ArrayList<(String, String)>) {
        this.http = http
        this.traceId = traceId
        this.pathParams = pathParams
    }

    // 路径参数，如 /orders/{id} 中的 id
    public func path(name: String): String {
        for ((key, value) in pathParams) {
            if (key == name) { return value }
        }
        ""
    }

    // 路径中的数字主键，格式非法时返回 400
    public func pathId(): Int64 { parseId(path("id")) }

    public func header(name: String): String {
        http.request.headers.getFirst(name) ?? ""
    }

    // 查询参数，未出现时返回 fallback
    public func query(name: String, fallback: String): String {
        let raw = http.request.url.rawQuery ?? ""
        for (part in raw.split("&")) {
            let pair = part.split("=", 2)
            if (pair.size == 2 && unescape(pair[0]) == name) {
                return unescape(pair[1])
            }
        }
        fallback
    }

    public func queryId(name: String, fallback: Int64): Int64 {
        let value = query(name, "")
        if (value == "") { return fallback }
        parseId(value)
    }

    public func queryInt(name: String, fallback: Int64): Int64 {
        let value = query(name, "")
        if (value == "") { return fallback }
        parseInt(value, name)
    }

    public func page(): Int64 { queryInt("page", 1) }
    public func pageSize(): Int64 { queryInt("pageSize", 20) }

    // 读取 JSON 请求体；强制 application/json，限制 64 KiB
    public func json(): JsonObject {
        let contentType = header("Content-Type").split(";")[0].trimAscii().toAsciiLower()
        if (contentType != "application/json") {
            throw ApiException(415u16, "UNSUPPORTED_MEDIA_TYPE", "请使用 application/json")
        }
        let buffer = Array<UInt8>(4096, repeat: 0)
        let content = ArrayList<UInt8>()
        while (true) {
            let count = http.request.body.read(buffer)
            if (count <= 0) { break }
            if (content.size + count > 65536) {
                throw ApiException(413u16, "BODY_TOO_LARGE", "请求体不能超过 64 KiB")
            }
            for (i in 0..count) {
                content.add(buffer[i])
            }
        }
        try {
            JsonValue.fromStr(String.fromUtf8(content.toArray())).asObject()
        } catch (_: Exception) {
            throw validationError("请求体须为 UTF-8 JSON 对象")
        }
    }

    public func requireUser(): Identity {
        match (identity) {
            case Some(value) => value
            case None => throw authRequired("请先登录")
        }
    }

    public func requireAdmin(): Identity {
        let user = requireUser()
        user.requireAdmin()
        user
    }
}

// 查询串百分号解码
func unescape(value: String): String {
    let input = value.toArray()
    let output = ArrayList<UInt8>()
    var i = 0
    while (i < input.size) {
        let byte = input[i]
        if (byte == 37) {
            if (i + 2 >= input.size) { throw validationError("查询字符串编码错误") }
            output.add(nibble(input[i + 1]) * 16 + nibble(input[i + 2]))
            i += 3
        } else {
            output.add(if (byte == 43) { 32u8 } else { byte })
            i += 1
        }
    }
    try {
        String.fromUtf8(output.toArray())
    } catch (_: Exception) {
        throw validationError("查询字符串编码错误")
    }
}

func nibble(value: UInt8): UInt8 {
    if (value >= 48 && value <= 57) { return value - 48 }
    if (value >= 65 && value <= 70) { return value - 55 }
    if (value >= 97 && value <= 102) { return value - 87 }
    throw validationError("查询字符串编码错误")
}
