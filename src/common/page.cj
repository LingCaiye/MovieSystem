package MovieSystem.common

import std.collection.*

/*
 * 统一分页结果。
 * 控制器把它序列化为 data.items / page / pageSize / total，
 * 仓储层只负责取当前页数据与总数。
 */
public class PageResult<T> {
    public let items: ArrayList<T>
    public let page: Int64
    public let pageSize: Int64
    public let total: Int64

    public init(items: ArrayList<T>, page: Int64, pageSize: Int64, total: Int64) {
        this.items = items
        this.page = page
        this.pageSize = pageSize
        this.total = total
    }
}
