package MovieSystem.utils

import MovieSystem.exception.*
/*
 * 金额工具。
 * 数据库金额字段为 DECIMAL，服务端一律换算为“分”并用 Int64 运算，
 * 只在响应序列化时格式化为两位小数字符串，避免浮点误差。
 */

// 分 -> "45.00"
public func formatYuan(cents: Int64): String {
    let negative = cents < 0
    let value = if (negative) { -cents } else { cents }
    let fraction = value % 100
    let text = "${value / 100}." + (if (fraction < 10) { "0${fraction}" } else { "${fraction}" })
    if (negative) { "-" + text } else { text }
}

// "45.5" / "45" / "45.50" -> 4550 / 4500 / 4550，仅用于参数校验与测试数据
public func parseYuan(raw: String): Int64 {
    let parts = raw.split(".")
    if (parts.size < 1 || parts.size > 2) { throw validationError("金额格式错误") }
    let yuan = parseInt(parts[0], "金额")
    var cents: Int64 = 0
    if (parts.size == 2) {
        let fraction = parts[1]
        if (fraction.size == 0 || fraction.size > 2) { throw validationError("金额小数位错误") }
        cents = parseInt(fraction, "金额")
        if (fraction.size == 1) { cents = cents * 10 }
    }
    yuan * 100 + cents
}

// 按百分比倍率计价并四舍五入到分：普通座 100，VIP 150，情侣座 180
public func applyRate(base: Int64, rate: Int64): Int64 {
    (base * rate + 50) / 100
}
