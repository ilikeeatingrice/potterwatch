/// How Home folds the Continue listening rows under the large panel (design 7.1).
public enum ContinueFold {
    /// Rows drawn under the large panel while the list is closed.
    public static let rowsWhenClosed = 3

    /// How many of `total` rows are drawn.
    public static func visibleCount(total: Int, isOpen: Bool) -> Int {
        isOpen ? max(0, total) : min(max(0, total), rowsWhenClosed)
    }

    /// The line under the rows: `Show all 20` while closed, `Show fewer` while open, or nil when
    /// every row fits while closed. `rows` is the number of rows under the large panel; `count`
    /// is what "all" means to the owner: every started episode, the large one included.
    public static func line(rows: Int, count: Int, isOpen: Bool) -> String? {
        guard rows > rowsWhenClosed else { return nil }
        return isOpen ? "Show fewer" : "Show all \(count)"
    }
}
