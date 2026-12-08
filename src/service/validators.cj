package MovieSystem.service

import MovieSystem.utils.*
import MovieSystem.exception.*

/*
 * 服务层共用的参数校验。
 * 日期、时间区间等文本参数在这里统一校验格式，避免把非法值传给数据库。
 */

// 校验并返回 YYYY-MM-DD 日期，允许空串表示“不限”
public func checkDate(raw: String, name: String): String {
    if (raw == "") { return "" }
    let parts = raw.split("-")
    if (parts.size != 3 || parts[0].size != 4 || parts[1].size != 2 || parts[2].size != 2) {
        throw validationError("${name} 须为 YYYY-MM-DD")
    }
    let year = parseInt(parts[0], name + " 年份")
    let month = parseInt(parts[1], name + " 月份")
    let day = parseInt(parts[2], name + " 日期")
    if (year < 1970 || year > 2100 || month < 1 || month > 12 || day < 1) {
        throw validationError("${name} 超出有效范围")
    }
    let leapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    let days = [31, if (leapYear) { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    if (day > days[month - 1]) { throw validationError("${name} 日期无效") }
    raw
}

// 接收 +08:00 的 ISO 8601 时间，转换为 MySQL DATETIME 的本地表示
public func checkDateTime(raw: String, name: String): String {
    if (!raw.endsWith("+08:00")) {
        throw validationError("${name} 须带 +08:00 偏移")
    }
    let segments = raw.split("T")
    if (segments.size != 2 || segments[0].size != 10) {
        throw validationError("${name} 须为 ISO 8601 时间")
    }
    checkDate(segments[0], name)
    let zonedTime = segments[1].split("+")
    if (zonedTime.size != 2) { throw validationError("${name} 时区格式错误") }
    let clock = zonedTime[0].split(":")
    if (clock.size != 3 || clock[0].size != 2 || clock[1].size != 2 || clock[2].size != 2) {
        throw validationError("${name} 时间部分格式错误")
    }
    let hour = parseInt(clock[0], name + " 小时")
    let minute = parseInt(clock[1], name + " 分钟")
    let second = parseInt(clock[2], name + " 秒")
    if (hour > 23 || minute > 59 || second > 59) {
        throw validationError("${name} 超出有效范围")
    }
    segments[0] + " " + zonedTime[0]
}

// 分页参数归一化：页码从 1 起，每页默认 20、最大 100
public func normalizePage(page: Int64, pageSize: Int64): (Int64, Int64) {
    if (page < 1) { throw validationError("页码须大于 0") }
    let size = if (pageSize < 1) { 20 } else { pageSize }
    if (size > 100) { throw validationError("每页最多 100 条") }
    (page, size)
}
