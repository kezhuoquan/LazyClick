import Darwin
import Foundation
import LazyClickCore

final class TraceFollower {
    private let context: FeedContext
    private var descriptor: Int32 = -1
    private var inode: ino_t = 0
    private var offset: off_t = 0
    private var parser = HCITraceParser()
    private var sweeps = 0

    init(context: FeedContext) {
        self.context = context
    }

    func run() -> Never {
        TraceController.ensureTraces()
        micLog("feeding \(TraceController.path)")
        while true {
            context.pacer.paceOnce(to: context.ring)
            var pathInfo = stat()
            if stat(TraceController.path, &pathInfo) == 0,
                descriptor < 0 || pathInfo.st_ino != inode
            {
                let next = Darwin.open(TraceController.path, O_RDONLY)
                if next >= 0 {
                    if descriptor >= 0 { Darwin.close(descriptor) }
                    descriptor = next
                    inode = pathInfo.st_ino
                    offset = pathInfo.st_size
                    parser.reset()
                    TraceController.discardRotatedTraces()
                    micLog("following \(TraceController.path) size=\(pathInfo.st_size)")
                }
            }
            sweeps += 1
            if sweeps == 500 {
                sweeps = 0
                TraceController.discardRotatedTraces()
            }
            guard descriptor >= 0 else {
                usleep(200_000)
                continue
            }

            var info = stat()
            if fstat(descriptor, &info) != 0 || info.st_ino != inode || info.st_size < offset {
                Darwin.close(descriptor)
                descriptor = -1
                continue
            }
            guard info.st_size != offset else {
                usleep(4_000)
                continue
            }

            var chunk = [UInt8](repeating: 0, count: 4_096)
            let count = chunk.withUnsafeMutableBufferPointer { buffer in
                pread(descriptor, buffer.baseAddress, buffer.count, offset)
            }
            if count < 0 {
                Darwin.close(descriptor)
                descriptor = -1
                continue
            }
            guard count > 0 else {
                usleep(4_000)
                continue
            }
            offset += off_t(count)
            for packet in parser.ingest(chunk.prefix(count)) {
                context.processor.process(packet)
            }
        }
    }
}
