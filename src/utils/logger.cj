package MovieSystem.utils

/*
 * 极简日志。
 * 课程项目不做日志框架；统一前缀便于反向代理按行采集，
 * 严禁把口令、完整令牌写入日志（调用方只传事件名与标识）。
 */
public func logInfo(event: String): Unit {
    println("[INFO] ${event}")
}

public func logWarn(event: String): Unit {
    println("[WARN] ${event}")
}

public func logError(event: String): Unit {
    println("[ERROR] ${event}")
}
