import CoreServices
import Foundation

package nonisolated func changes(in places: [URL]) -> AsyncStream<Void> {
    AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
        guard !places.isEmpty else { return continuation.finish() }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(continuation as AnyObject).toOpaque(),
            retain: nil,
            release: { info in
                info.map { Unmanaged<AnyObject>.fromOpaque($0).release() }
            },
            copyDescription: nil)
        let notify: FSEventStreamCallback = { _, info, _, _, _, _ in
            let listener = info.map { Unmanaged<AnyObject>.fromOpaque($0) }
            (listener?.takeUnretainedValue() as? AsyncStream<Void>.Continuation)?.yield()
        }
        let paths = places.map { $0.path(percentEncoded: false) } as CFArray
        let flags = kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagWatchRoot
        guard
            let created = FSEventStreamCreate(
                nil, notify, &context, paths,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
                FSEventStreamCreateFlags(flags))
        else { return continuation.finish() }
        nonisolated(unsafe) let stream = created
        FSEventStreamSetDispatchQueue(stream, .global(qos: .utility))
        FSEventStreamStart(stream)
        continuation.onTermination = { _ in
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
