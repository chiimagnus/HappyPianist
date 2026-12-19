import Foundation

enum MacRecitalLibrary {
    static let directory = URL.applicationSupportDirectory.appending(path: "HappyPianist/StudyRecitals", directoryHint: .isDirectory)
}
