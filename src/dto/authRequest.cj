package MovieSystem.dto

public class LoginRequest {
    public let phone: String
    public let password: String

    public init(phone: String, password: String) {
        this.phone = phone
        this.password = password
    }
}

public class RegisterRequest {
    public let phone: String
    public let password: String
    public let nickname: String

    public init(phone: String, password: String, nickname: String) {
        this.phone = phone
        this.password = password
        this.nickname = nickname
    }
}
