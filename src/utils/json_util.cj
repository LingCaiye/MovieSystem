package MovieSystem.utils

import std.convert.Parsable
import MovieSystem.exception.*
import stdx.encoding.json.*

/*
 * JSON 读取帮助函数。
 * 请求体字段可能缺失或类型不符，这里统一把它转换为 400 业务异常，
 * 使控制器与服务层不必关心 JSON 库的异常类型。
 */

// 读取必填字符串字段
public func text(body: JsonObject, key: String): String {
    try {
        let value = body[key].asString().getValue()
        if (value.size == 0) { throw validationError("字段 ${key} 不能为空") }
        value
    } catch (e: ApiException) {
        throw e
    } catch (_: Exception) {
        throw validationError("字段 ${key} 缺失或类型错误")
    }
}

// 读取可选字符串字段，缺失时返回空串
public func optionalText(body: JsonObject, key: String): String {
    try {
        body[key].asString().getValue()
    } catch (_: Exception) {
        ""
    }
}

// 读取整数（JSON number）字段
public func integer(body: JsonObject, key: String, fallback: Int64): Int64 {
    try {
        body[key].asInt().getValue()
    } catch (_: Exception) {
        fallback
    }
}

// 读取分页参数等字符串形式的整数
public func parseInt(raw: String, name: String): Int64 {
    if (raw.size == 0 || raw.size > 12) { throw validationError("${name} 格式错误") }
    for (byte in raw.toArray()) {
        if (byte < 48 || byte > 57) { throw validationError("${name} 必须是正整数") }
    }
    try {
        Int64.parse(raw)
    } catch (_: Exception) {
        throw validationError("${name} 超出范围")
    }
}

// 数据库主键在接口中一律以字符串传输，避免 ArkTS 数值精度问题
public func parseId(raw: String): Int64 {
    if (raw.size == 0 || raw.size > 19) { throw validationError("ID 格式错误") }
    let digits = raw.toArray()
    if (digits[0] == 48) { throw validationError("ID 必须为正整数") }
    for (digit in digits) {
        if (digit < 48 || digit > 57) { throw validationError("ID 格式错误") }
    }
    try {
        Int64.parse(raw)
    } catch (_: Exception) {
        throw validationError("ID 超出范围")
    }
}

// 构造仅含一个字符串字段的 JSON 对象（用于返回主键）
public func idObject(name: String, value: Int64): JsonValue {
    let out = JsonObject()
    out.put(name, JsonString("${value}"))
    out
}
