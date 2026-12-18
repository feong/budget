import BiteSkins
import Foundation

// 把皮肤要用的照片全部拍好，写进 BiteSkins/Resources：
//   swift run -c release SkinStudio                 全部重拍
//   swift run -c release SkinStudio orange jar-     只拍名字这样开头的
//   swift run -c release SkinStudio 'sheep$'        只拍叫这个名字的
//   swift run -c release SkinStudio --draft sheep-  粗糙但很快，用来试样子
//   --out <文件夹>                                  写到别处
var names: [String] = [], care = 1.0
var folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "BiteSkins/Resources")
var words = Array(CommandLine.arguments.dropFirst())
while !words.isEmpty {
    let word = words.removeFirst()
    switch word {
    case "--draft": care = 0.15
    case "--out" where !words.isEmpty: folder = URL(filePath: words.removeFirst())
    default: names.append(word)
    }
}
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
setvbuf(stdout, nil, _IOLBF, 0)

let list = Assignments(stage: try Stage(), care: care).all.filter { job in
    names.isEmpty || names.contains { $0.hasSuffix("$") ? job.file == $0.dropLast() : job.file.hasPrefix($0) }
}
let started = Date()
for (index, job) in list.enumerated() {
    let file = folder.appending(path: job.file + ".heic")
    try Print.strip(try job.cells.map { try $0() }).save(to: file)
    let size = (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1000
    print("\(index + 1)/\(list.count)  \(job.file)  \(size) KB  \(Int(Date().timeIntervalSince(started))) s")
}
