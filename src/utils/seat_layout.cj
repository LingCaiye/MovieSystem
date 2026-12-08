package MovieSystem.utils

import MovieSystem.exception.*
import std.collection.*
import stdx.encoding.json.*
import MovieSystem.common.*

/*
 * 座位布局模型。
 * 影厅布局用 JSON 字符串数组保存，每个字符代表一个物理位置：
 *   N 普通座、V VIP 座、C 情侣座、_ 过道（不生成可售座位）。
 * 场次创建时把影厅布局复制为快照，此后修改影厅布局不影响已排场次。
 */
public class SeatLayout {
    public let rows: ArrayList<String>

    public init(rows: ArrayList<String>) {
        this.rows = rows
    }

    public func rowCount(): Int64 { rows.size }

    // 行宽取最长一行，短行末尾视为无座位
    public func width(): Int64 {
        var max: Int64 = 0
        for (line in rows) {
            if (line.size > max) { max = line.size }
        }
        max
    }

    // 不校验过道，调用方需先用 markerAt 取得字符再判断
    public func markerAt(rowNo: Int64, colNo: Int64): UInt8 {
        if (rowNo < 1 || rowNo > rowCount() || colNo < 1) {
            throw validationError("座位坐标超出布局")
        }
        let line = rows[rowNo - 1].toArray()
        if (colNo > line.size) {
            throw validationError("座位坐标超出布局")
        }
        line[colNo - 1]
    }
}

// 解析并校验布局：行数 1~30，各行列数一致，字符仅允许 N/V/C/_，可售座位 1~300
public func parseLayout(raw: String): SeatLayout {
    var array: JsonArray = JsonArray()
    try {
        array = JsonValue.fromStr(raw).asArray()
    } catch (_: Exception) {
        throw validationError("座位布局须为 JSON 字符串数组")
    }
    if (array.size() < 1 || array.size() > 30) {
        throw validationError("座位布局行数须为 1~30")
    }
    let rows = ArrayList<String>()
    var width: Int64 = 0
    var seats: Int64 = 0
    for (index in 0..array.size()) {
        let line = array[index].asString().getValue()
        if (line.size < 1 || line.size > 60) {
            throw validationError("单行座位数须为 1~60")
        }
        if (width == 0) { width = line.size }
        if (line.size != width) {
            throw validationError("座位布局各行长度必须一致")
        }
        for (byte in line.toArray()) {
            if (byte == SEAT_NORMAL || byte == SEAT_VIP || byte == SEAT_COUPLE) {
                seats += 1
            } else if (byte != SEAT_AISLE) {
                throw validationError("布局中只允许 N、V、C、_ 四种字符")
            }
        }
        rows.add(line)
    }
    if (seats < 1 || seats > 300) {
        throw validationError("可售座位数须为 1~300")
    }
    SeatLayout(rows)
}

// 布局字符 -> 座位类型
public func seatTypeOf(marker: UInt8): String {
    if (marker == SEAT_VIP) { return "Vip" }
    if (marker == SEAT_COUPLE) { return "Couple" }
    "Normal"
}

// 座位类型 -> 计价倍率（百分比），普通 100、VIP 150、情侣 180
public func rateOf(marker: UInt8): Int64 {
    if (marker == SEAT_VIP) { return RATE_VIP }
    if (marker == SEAT_COUPLE) { return RATE_COUPLE }
    RATE_NORMAL
}

// 单座报价：基准价按倍率放大后四舍五入到分
public func quotePrice(baseCents: Int64, marker: UInt8): Int64 {
    applyRate(baseCents, rateOf(marker))
}
