import Foundation
import UIKit

final class MJPEGStreamClient: NSObject, URLSessionDataDelegate {
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var buffer = Data()
    private let decodeQueue = DispatchQueue(label: "com.zoot.cast.decode", qos: .userInteractive)
    private let frameLock = NSLock()
    private var pendingImage: CGImage?
    private var currentURL: URL?

    var onStatusChange: ((String) -> Void)?

    func connect(baseURLString: String) {
        disconnect()
        guard let url = URL(string: "\(baseURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/stream?t=\(Int(Date().timeIntervalSince1970 * 1000))") else {
            return
        }
        currentURL = url
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 3600 * 24
        let opQueue = OperationQueue()
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInteractive
        session = URLSession(configuration: config, delegate: self, delegateQueue: opQueue)
        task = session?.dataTask(with: url)
        task?.resume()
        DispatchQueue.main.async { self.onStatusChange?("已连接") }
    }

    func disconnect() {
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        decodeQueue.async {
            self.buffer.removeAll(keepingCapacity: false)
        }
    }

    func popLatestCGImage() -> CGImage? {
        frameLock.lock()
        let img = pendingImage
        pendingImage = nil
        frameLock.unlock()
        return img
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        decodeQueue.async { [weak self] in
            guard let self = self else { return }
            self.buffer.append(data)
            self.extractFrames()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let err = error as NSError?, err.code == NSURLErrorCancelled {
            return
        }
        DispatchQueue.main.async {
            self.onStatusChange?("重连中...")
        }
        if let base = currentURL?.deletingLastPathComponent().absoluteString {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.connect(baseURLString: base)
            }
        }
    }

    private func extractFrames() {
        let soi = Data([0xFF, 0xD8])
        let eoi = Data([0xFF, 0xD9])
        var latestJPEG: Data?

        while true {
            guard let start = buffer.range(of: soi) else {
                if buffer.count > 2_000_000 { buffer.removeAll(keepingCapacity: true) }
                break
            }
            guard let end = buffer.range(of: eoi, in: start.upperBound..<buffer.endIndex) else {
                if start.lowerBound > buffer.startIndex {
                    buffer.removeSubrange(buffer.startIndex..<start.lowerBound)
                }
                break
            }
            latestJPEG = buffer.subdata(in: start.lowerBound..<end.upperBound)
            buffer.removeSubrange(buffer.startIndex..<end.upperBound)
        }

        if let jpeg = latestJPEG, let uiImg = UIImage(data: jpeg), let cg = uiImg.cgImage {
            frameLock.lock()
            pendingImage = cg
            frameLock.unlock()
        }
    }
}
