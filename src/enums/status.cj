package MovieSystem.enums

// 用户角色与状态
public let ROLE_CUSTOMER = "Customer"
public let ROLE_ADMIN = "Admin"
public let USER_ENABLED = "Enabled"
public let USER_DISABLED = "Disabled"

// 影片状态
public let MOVIE_COMING = "Coming"
public let MOVIE_ON_SHOW = "OnShow"
public let MOVIE_OFFLINE = "Offline"

// 场次状态
public let SCREENING_OPEN = "Open"
public let SCREENING_STOPPED = "Stopped"

// 订单状态机：Pending -> Paid -> Refunded，或 Pending -> Cancelled / Expired
public let ORDER_PENDING = "Pending"
public let ORDER_PAID = "Paid"
public let ORDER_CANCELLED = "Cancelled"
public let ORDER_EXPIRED = "Expired"
public let ORDER_REFUNDED = "Refunded"
