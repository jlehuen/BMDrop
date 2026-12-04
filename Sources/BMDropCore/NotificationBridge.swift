import Foundation

/// Cross-process notification bridge between BMDropShare.appex and BMDrop.app.
public enum NotificationBridge {
    public static let databaseDidChangeName = Notification.Name("fr.lehuen.bmdrop.databaseDidChange")

    public static func postDatabaseDidChange(bookmarkId: String? = nil) {
        var userInfo: [AnyHashable: Any] = [:]
        if let bookmarkId {
            userInfo["bookmarkId"] = bookmarkId
        }
        DistributedNotificationCenter.default().postNotificationName(
            databaseDidChangeName,
            object: nil,
            userInfo: userInfo.isEmpty ? nil : userInfo,
            deliverImmediately: true
        )
    }
}
