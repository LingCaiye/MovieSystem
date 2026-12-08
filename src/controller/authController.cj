package MovieSystem.controller

import stdx.encoding.json.*
import MovieSystem.dto.*
import MovieSystem.service.*
import MovieSystem.utils.text
import MovieSystem.vo.*

/*
 * 认证控制器：注册、登录、当前用户。
 * 控制器只做三件事：读取请求 -> 调用服务 -> 组装响应，不含业务规则与 SQL。
 */
public class AuthController {
    private let auth: AuthService

    public init(auth: AuthService) {
        this.auth = auth
    }

    // POST /api/v1/auth/register
    public func register(rc: RequestContext): ApiResult {
        let body = rc.json()
        let user = auth.register(RegisterRequest(text(body, "phone"), text(body, "password"),
            text(body, "nickname")))
        created(userJson(user))
    }

    // POST /api/v1/auth/login
    public func login(rc: RequestContext): ApiResult {
        let body = rc.json()
        let result = auth.login(LoginRequest(text(body, "phone"), text(body, "password")))
        let out = JsonObject()
        out.put("token", JsonString(result.token))
        out.put("expiresAt", JsonString(result.expiresAt))
        out.put("user", userJson(result.user))
        ok(out)
    }

    // GET /api/v1/auth/me
    public func me(rc: RequestContext): ApiResult {
        ok(userJson(auth.currentUser(rc.requireUser())))
    }

    public func logout(rc: RequestContext): ApiResult {
        auth.logout(rc.header("Authorization"))
        ok(JsonNull())
    }
}
