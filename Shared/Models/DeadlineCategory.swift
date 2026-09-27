import Foundation

struct DeadlineCategory: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var symbolName: String
    var colorName: String
    var sortOrder: Int
    var parentCategoryId: UUID?
}
