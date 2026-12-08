package MovieSystem.utils

/*
 * 密码与随机数。
 * 具体算法由 native/auth_crypto.c 提供（OpenSSL PBKDF2-HMAC-SHA256、RAND_bytes），
 * 这里只做 C 字符串与仓颉字符串之间的安全转换，并保证堆内存一定被释放。
 */

foreign func movie_random_hex(length: Int32): CString
foreign func movie_password_hash(password: CString, salt: CString, iterations: Int32): CString
foreign func movie_equal_hash(actual: CString, expected: CString): Int32
foreign func movie_free(value: CString): Unit

func owned(value: CString): String {
    if (value.isNull()) { throw Exception("密码学操作失败") }
    try { unsafe { value.toString() } } finally { unsafe { movie_free(value) } }
}

// 生成 length 字节的安全随机数，返回十六进制串
public func randomHex(length: Int32): String {
    owned(unsafe { movie_random_hex(length) })
}

// 生成 128 位随机盐（32 个十六进制字符）
public func newSalt(): String { randomHex(16) }

// 计算口令哈希，迭代次数随用户记录保存，便于日后提高强度
public func hashPassword(password: String, salt: String, iterations: Int32): String {
    let plain = unsafe { LibC.mallocCString(password) }
    let encodedSalt = unsafe { LibC.mallocCString(salt) }
    try {
        owned(unsafe { movie_password_hash(plain, encodedSalt, iterations) })
    } finally {
        unsafe { LibC.free(plain); LibC.free(encodedSalt) }
    }
}

// 常量时间比较，用于登录校验
public func equalHash(actual: String, expected: String): Bool {
    let left = unsafe { LibC.mallocCString(actual) }
    let right = unsafe { LibC.mallocCString(expected) }
    try {
        unsafe { movie_equal_hash(left, right) == 1 }
    } finally {
        unsafe { LibC.free(left); LibC.free(right) }
    }
}

// 会话令牌：32 字节随机数，数据库只保存其 SHA-256 摘要
public func newSessionToken(): String { randomHex(32) }

// 取票码：8 字节随机数的十六进制串，可读且不可预测
public func newTicketCode(): String { randomHex(8) }
