package MovieSystem.common

/*
 * 全局常量。
 * 状态值与数据库 ENUM、接口协议保持一致；集中定义可避免魔法字符串散落在各层。
 */

// 业务限制：每单 1~6 座，每人最多 3 笔待支付订单，支付有效期 15 分钟
public let MAX_SEATS_PER_ORDER: Int64 = 6
public let MAX_PENDING_ORDERS: Int64 = 3

// 计价倍率（百分比）
public let RATE_NORMAL: Int64 = 100
public let RATE_VIP: Int64 = 150
public let RATE_COUPLE: Int64 = 180

// 座位布局字符：N 普通、V VIP、C 情侣、_ 过道
public let SEAT_NORMAL: UInt8 = 78
public let SEAT_VIP: UInt8 = 86
public let SEAT_COUPLE: UInt8 = 67
public let SEAT_AISLE: UInt8 = 95
