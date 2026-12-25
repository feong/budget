import BiteCore
import BiteSkins
import Foundation

// 把皮肤要用的照片全部拍好，写进 BiteSkins/Resources：
//   swift run -c release SkinStudio                 全部重拍
//   swift run -c release SkinStudio orange jar-     只拍名字这样开头的
//   swift run -c release SkinStudio 'sheep$'        只拍叫这个名字的
//   swift run -c release SkinStudio --draft sheep-  粗糙但很快，用来试样子
//   --cells 3                                      每个文件只拍前 3 格，试样子用，和 --out 一起用
//   --out <文件夹>                                  写到别处
//   --icons --out <文件夹>                          不拍照片，画 App 图标（`Icons`），名字是哪几种皮肤
var names: [String] = [], care = 1.0, most = Int.max, drawing = false
var folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "BiteSkins/Resources")
var words = Array(CommandLine.arguments.dropFirst())
while !words.isEmpty {
    let word = words.removeFirst()
    switch word {
    case "--draft": care = 0.15
    case "--icons": drawing = true
    case "--cells" where !words.isEmpty: most = max(Int(words.removeFirst()) ?? most, 1)
    case "--out" where !words.isEmpty: folder = URL(filePath: words.removeFirst())
    default: names.append(word)
    }
}
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
setvbuf(stdout, nil, _IOLBF, 0)

// 没有容器的几种（锦鲤的水，羊、热气球、企鹅、水母、螃蟹、水豚、刺猬和它们待的地方）的照片拿 App 里那几套画，用的标本是编译时带进来的：重拍了标本，要重新编译再拍它们。
let stage = try Stage(), painters = await Painters(stage.device)
if drawing {
    // App 图标，由 `Design/AppIcon/make_icon.py` 调用。
    let icons = Icons(stage: stage, care: care, paint: painters)
    for id in SkinID.allCases where names.isEmpty || names.contains(id.rawValue) {
        for light in Icons.Light.allCases { try icons.draw(id, light).save(to: folder.appending(path: "\(id.rawValue)\(light.rawValue).png")) }
        print("图标  \(id.rawValue)")
    }
    exit(0)
}
let list = Assignments(stage: stage, care: care, paint: painters).all.filter { job in
    names.isEmpty || names.contains { $0.hasSuffix("$") ? job.file == $0.dropLast() : job.file.hasPrefix($0) }
}
let started = Date()
for (index, job) in list.enumerated() {
    let file = folder.appending(path: job.file + ".heic")
    try Print.strip(try job.cells.prefix(most).map { try $0() }).save(to: file)
    let size = (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1000
    print("\(index + 1)/\(list.count)  \(job.file)  \(size) KB  \(Int(Date().timeIntervalSince(started))) s")
}
