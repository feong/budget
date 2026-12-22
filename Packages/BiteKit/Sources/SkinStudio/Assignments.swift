import BiteCore
import BiteSkins
import CoreGraphics
import Foundation
import SwiftUI

/// 要拍的一个文件：叫什么，里面从左到右每一格怎么拍。名字和取景都从皮肤里来，这里只管布景。
@MainActor struct Assignment {
    var file: String
    var cells: [() throws -> Print]
}

/// 全部要拍的照片。
@MainActor final class Assignments {
    private let stage: Stage
    /// 每个像素射多少条光线的倍数。1 是成品，0.1 用来快速看一眼。
    private let care: Double
    /// 每点多少像素。最大的手机上一块板大约要 3.4。小组件按它算读几成（`Board.photoScale`）。
    private let scale = Double(Board.photoDensity)
    /// 上一个拍好的空橘子（空石榴），同一种份数的每一瓣（每一格）都拿它当底。
    private var empty: (file: String, film: Negative)?
    /// 草地上每只羊平时的底片：头挪开的几格从它搬身子。
    private var calms: [Int: Film] = [:]
    /// 没有羊的草地。每只羊都拍在正中，底下是同一块，拍一次就够。
    private var lawn: Negative?
    private var desks: [Float: Float] = [:]

    init(stage: Stage, care: Double) {
        self.stage = stage
        self.care = care
    }

    var all: [Assignment] { orange + blueberry + strawberry + pomegranate + sheep + cash + flower + koi + chocolate + jar + pen + pond + safe }

    // MARK: 怎么拍

    private struct Part {
        /// `cover` 是还没轮到的日子盖着的东西：整个的橘子和石榴的上半个、皮夹的盖、碟子和木板的盖。
        static let piece: UInt32 = 1, holder: UInt32 = 2, desk: UInt32 = 4, cover: UInt32 = 8
    }

    /// 画布坐标换成场景里的坐标：原点在画布正中，y 往上。`size` 是一份画成原来的几倍（`Skin.scale`），一个个分开摆的几种场景用。
    private func place(_ points: [CGPoint], size: CGFloat = 0) -> [SIMD4<Float>] {
        points.map { SIMD4(Float($0.x - Board.side / 2), Float(Board.side / 2 - $0.y), 0, Float(size)) }
    }
    /// 一种份数的每一份：在哪、多大。
    private func laid(_ skin: any Skin, _ count: Int) -> [SIMD4<Float>] { place(skin.spots(count: count), size: skin.scale(count: count)) }
    private let middle = CGPoint(x: Board.side / 2, y: Board.side / 2)

    private func take(_ scene: String, _ frame: CGRect, _ flags: UInt32, _ shot: Shot, _ spots: [SIMD4<Float>] = [],
                      scale: Double? = nil, samples: Double = 96, steady: Bool = false) throws -> Negative {
        var shot = shot
        shot.flags = flags
        return try stage.shoot(scene, frame: frame, scale: scale ?? self.scale, samples: max(4, Int(samples * care)), shot: shot, spots: spots,
                               steady: steady)
    }

    /// 只曝光，每轮放一遍。`base` 是同一个取景、只有一小块不一样的另一张（见 `Stage.expose`）。
    private func expose(_ scene: String, _ frame: CGRect, _ flags: UInt32, _ shot: Shot, _ spots: [SIMD4<Float>], samples: Double,
                        like base: Film? = nil) throws -> Film {
        var shot = shot
        shot.flags = flags
        return try stage.expose(scene, frame: frame, scale: scale, samples: max(4, Int(samples * care)), shot: shot, spots: spots,
                                steady: true, like: base)
    }

    /// 没有东西挡着时，桌面有多亮。只和镜头的仰角有关。
    private func desk(_ elevation: Float) throws -> Float {
        if let known = desks[elevation] { return known }
        var shot = Shot()
        shot.elevation = elevation
        let bare = try take("jar", CGRect(x: 160, y: 160, width: 20, height: 20), Part.desk, shot, scale: 2, samples: 2000)
        let light = bare.table.reduce(Float(0)) { $0 + $1.brightness / max($1.w, 0.01) } / Float(bare.table.count)
        desks[elevation] = light
        return light
    }

    /// 容器，连同它落在桌面上的影子。
    private func holder(_ scene: String, _ photo: Photo, _ shot: Shot, _ spots: [SIMD4<Float>], flags: UInt32 = Part.holder,
                        fade: Float = 40) -> Assignment {
        Assignment(file: photo.cell.file, cells: [{ [self] in
            let film = try take(scene, photo.frame, flags | Part.desk, shot, spots)
            return Print.shadow(film, open: try desk(shot.elevation), strength: 0.8, fade: fade).under(.solid(film))
        }])
    }

    /// 一份，连同它落在容器上的影子。`flags` 是容器那几样。
    private func piece(_ scene: String, _ photo: Photo, _ shot: Shot, _ spots: [SIMD4<Float>], flags: UInt32 = Part.holder,
                       adding: UInt32 = Part.piece, scale: Double? = nil, samples: Double = 160, steady: Bool = false,
                       shade: Float = 1) -> () throws -> Print {
        { [self] in
            let with = try take(scene, photo.frame, flags | adding, shot, spots, scale: scale, samples: samples, steady: steady)
            let without = try take(scene, photo.frame, flags, shot, spots, scale: scale, samples: samples, steady: steady)
            return Print.piece(with, over: without, rough: scene == "sheep" ? .grass : nil, shade: shade)
        }
    }

    /// 存放处里用的单独一份，八个样子排成一条：正方形，东西占中间，`reach` 是它的中心到边有多远。
    /// `spots` 给每一格要的摆法，不给就是正中一份。
    private func tokens(_ skin: any Skin, _ scene: String, reach: CGFloat, center: CGPoint? = nil, flags: UInt32 = Part.desk, samples: Double = 256,
                        spots: ((Int, CGRect) -> [SIMD4<Float>])? = nil, _ shot: (Int) -> Shot) -> Assignment {
        let side = reach * 2 * TokenView.margin, center = center ?? middle
        let frame = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let cell = skin.token(0)
        return Assignment(file: cell.file, cells: (0..<cell.count).map { index in
            piece(scene, Photo(cell, of: frame, frame: frame), shot(index), spots?(index, frame) ?? place([middle]), flags: flags,
                  scale: 184 / side, samples: samples)
        })
    }

    // MARK: 橘子

    private var orange: [Assignment] {
        let skin = Skins.skin(.orange)
        var list: [Assignment] = []
        for count in Board.counts {
            var shot = Shot()
            shot.count = Int32(count)
            let back = skin.back(count: count, scheme: .light)
            let bare = { [self] in
                if let empty, empty.file == back.cell.file { return empty.film }
                let film = try take("orange", back.frame, Part.holder | Part.desk, shot)
                empty = (back.cell.file, film)
                return film
            }
            list.append(Assignment(file: back.cell.file, cells: [{ [self] in
                let film = try bare()
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.8).under(.solid(film))
            }]))
            list.append(Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                let frame = skin.piece(index, of: count).frame
                var one = shot
                one.variant = Int32(index + 1)
                return { [self] in
                    let with = try take("orange", frame, Part.piece | Part.holder | Part.desk, one, samples: 128)
                    let x = Int(((frame.minX - back.frame.minX) * scale).rounded()), y = Int(((frame.minY - back.frame.minY) * scale).rounded())
                    return Print.piece(with, over: try bare().crop(x: x, y: y, width: with.width, height: with.height))
                }
            }))
        }
        // 没切开的上半个，和它比半个橘子多投下的影子。几瓣都一样，拍一张。
        if let whole = skin.cover(count: Board.counts.lowerBound, scheme: .light)?.photo {
            var shot = Shot()
            shot.count = 8
            list.append(Assignment(file: whole.cell.file, cells: [piece("orange", whole, shot, [], flags: Part.holder | Part.desk, adding: Part.cover)]))
        }
        return list + [tokens(skin, "segment", reach: 26) { index in
            var shot = Shot()
            shot.variant = Int32(index)
            return shot
        }]
    }

    // MARK: 蓝莓和草莓

    /// 一块放在桌上的板（碟子、木板）：场景里用的半宽、半高、中心、圆角。
    private func slab(_ edge: CGRect, corner: CGFloat) -> Shot {
        var shot = Shot()
        shot.a = Float(edge.width / 2)
        shot.b = Float(edge.height / 2)
        shot.c = Float(edge.midX - middle.x)
        shot.d = Float(middle.y - edge.midY)
        shot.e = Float(min(corner, edge.width / 2, edge.height / 2))
        return shot
    }

    /// 挪到场景正中来拍。坑和影子都一样，所以拍一遍，摆到哪里都合适。
    private func centered(_ photo: Photo, at center: CGPoint? = nil) -> Photo {
        let center = center ?? middle
        return photo.moved(by: CGSize(width: center.x - photo.subject.midX, height: center.y - photo.subject.midY))
    }

    /// 一颗颗坐在坑里的。几种份数共用一张，按最常用的大小拍（`Photo.natural`），份数少的画大些、份数多的画小些，坑也跟着大小变。
    private func fruits(_ skin: any Skin, _ scene: String) -> Assignment {
        let most = Board.counts.upperBound
        return Assignment(file: skin.piece(0, of: most).cell.file, cells: (0..<most).map { index in
            let photo = skin.piece(index, of: most)
            var shot = slab(CGRect(x: 0, y: 0, width: 340, height: 340), corner: 30)
            shot.count = 1
            shot.variant = Int32(index)
            return piece(scene, centered(photo.natural), shot, place([middle], size: skin.scale(count: most) / photo.zoom))
        })
    }

    /// 一只碟子、一块木板：每种份数的坑都不一样，浅色、深色各一张。
    private func holders(_ skin: any Skin, _ scene: String, _ shot: @escaping (CGRect) -> Shot) -> [Assignment] {
        Board.counts.flatMap { count in
            [ColorScheme.light, .dark].map { scheme in
                let back = skin.back(count: count, scheme: scheme)
                var shot = shot(back.subject)
                shot.count = Int32(count)
                shot.h = scheme == .dark ? 1 : 0
                return holder(scene, back, shot, laid(skin, count))
            }
        }
    }

    /// 盖在上面的盖子、布，和它投下的影子。几份都是同一只，浅色、深色各一张。
    private func covers(_ skin: any Skin, _ scene: String, _ shot: @escaping (CGRect) -> Shot) -> [Assignment] {
        let count = 6
        return [ColorScheme.light, .dark].compactMap { scheme in
            guard let cover = skin.cover(count: count, scheme: scheme)?.photo else { return nil }
            var shot = shot(skin.back(count: count, scheme: scheme).subject)
            shot.count = Int32(count)
            shot.h = scheme == .dark ? 1 : 0
            return Assignment(file: cover.cell.file, cells: [piece(scene, cover, shot, laid(skin, count),
                                                                   flags: Part.holder | Part.desk, adding: Part.cover, samples: 128)])
        }
    }

    private var blueberry: [Assignment] {
        let skin = Skins.skin(.blueberry)
        func shot(_ dish: CGRect) -> Shot { slab(dish, corner: dish.width / 2) }
        return holders(skin, "blueberry", shot) + covers(skin, "blueberry", shot) + [fruits(skin, "blueberry"), tokens(skin, "blueberry", reach: 25.5) { index in
            var shot = Shot()
            shot.count = 1
            shot.variant = Int32(index)
            shot.g = 1
            return shot
        }]
    }

    private var strawberry: [Assignment] {
        let skin = Skins.skin(.strawberry)
        func shot(_ board: CGRect) -> Shot {
            var shot = slab(board, corner: 34)
            shot.f = 1
            return shot
        }
        return holders(skin, "strawberry", shot) + covers(skin, "strawberry", shot) + [fruits(skin, "strawberry"), tokens(skin, "strawberry", reach: 31) { index in
            var shot = Shot()
            shot.count = 1
            shot.variant = Int32(index)
            shot.g = 1
            return shot
        }]
    }

    // MARK: 石榴

    private var pomegranate: [Assignment] {
        let skin = Skins.skin(.pomegranate)
        var list: [Assignment] = []
        for count in Board.counts {
            var shot = Shot()
            shot.count = Int32(count)
            let back = skin.back(count: count, scheme: .light), centers = place(skin.spots(count: count))
            // 空石榴：每一格都挖空了。拍一格籽的时候拿它当底来比，所以先拍它，留着。
            let bare = { [self] in
                if let empty, empty.file == back.cell.file { return empty.film }
                let film = try take("pomegranate", back.frame, Part.holder | Part.desk, shot, centers)
                empty = (back.cell.file, film)
                return film
            }
            list.append(Assignment(file: back.cell.file, cells: [{ [self] in
                let film = try bare()
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.8).under(.solid(film))
            }]))
            // 一格一张，只拍这一格的籽，摆在它自己的位置上：每一格受光的方向都不一样。
            list.append(Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                let frame = skin.piece(index, of: count).frame
                return { [self] in
                    let seeds = Arils.pack(index, among: centers.map { SIMD2($0.x, $0.y) })
                    var one = shot
                    one.variant = Int32(index + 1)
                    one.a = Arils.spacing / 2
                    one.b = Float(seeds.count / 2)
                    // 这些籽占的方框和最高的籽顶。
                    let bodies = stride(from: 0, to: seeds.count, by: 2).map { seeds[$0] }
                    one.c = bodies.map { $0.x - $0.w }.min()!
                    one.d = bodies.map { $0.y - $0.w }.min()!
                    one.e = bodies.map { $0.x + $0.w }.max()!
                    one.f = bodies.map { $0.y + $0.w }.max()!
                    one.g = bodies.map { $0.z + $0.w }.max()!
                    let with = try take("pomegranate", frame, Part.piece | Part.holder | Part.desk, one, centers + seeds, samples: 160)
                    let x = Int(((frame.minX - back.frame.minX) * scale).rounded()), y = Int(((frame.minY - back.frame.minY) * scale).rounded())
                    return Print.piece(with, over: try bare().crop(x: x, y: y, width: with.width, height: with.height))
                }
            }))
        }
        // 没剖开的上半个，和它比半个石榴多投下的影子。几格都一样，拍一张。
        let five = 5
        if let cover = skin.cover(count: five, scheme: .light)?.photo {
            var shot = Shot()
            shot.count = Int32(five)
            list.append(Assignment(file: cover.cell.file, cells: [piece("pomegranate", cover, shot, place(skin.spots(count: five)),
                                                                     flags: Part.holder | Part.desk, adding: Part.cover)]))
        }
        return list + [tokens(skin, "pomegranate", reach: 23, samples: 400) { index in
            var shot = Shot()
            shot.count = 1
            shot.variant = Int32(index + 20)
            shot.a = 22
            return shot
        }]
    }

    // MARK: 羊

    private static let slope = Float(38) * .pi / 180

    /// 从斜上方看的一块草地。`edge` 是它在画面上的样子，地上的进深要按仰角放长。
    private func meadow(_ edge: CGRect, corner: Float, gaps: Float, inset: Float) -> Shot {
        var shot = slab(edge, corner: 1000)
        shot.elevation = Self.slope
        shot.b /= sin(Self.slope)
        shot.d /= sin(Self.slope)
        shot.e = min(corner, shot.a, shot.b)
        shot.f = gaps
        shot.g = inset
        return shot
    }

    private var sheep: [Assignment] {
        let skin = Skins.skin(.sheep)
        let backFence: UInt32 = 8
        let meadows = Board.counts.map { count in
            let back = skin.back(count: count, scheme: .light)
            var shot = meadow(back.subject, corner: 46, gaps: 6, inset: 18)
            shot.count = Int32(count)
            return holder("sheep", back, shot, laid(skin, count), flags: Part.holder | backFence)
        }
        let field: Shot = {
            var shot = meadow(CGRect(x: 10, y: 60, width: 320, height: 220), corner: 40, gaps: 5, inset: 16)
            shot.count = 1
            return shot
        }()
        let most = Board.counts.upperBound
        // 草地上的每一只：平时那张（`sheep`），和闲着时头一格一格挪到另一头的 8 格（`sheep-head-`）。同一个场景，只挪头。
        // 每轮只放一遍（`steady`），每个像素的随机数只看像素和第几遍，碰不到头的光线每一格都一样，所以头的几格只拍头那边，
        // 身子从平时那张的底片搬过来，一点不变，淡入淡出时羊毛不会闪。两样要一起重拍。
        func pose(_ index: Int, head: Float, like still: Film? = nil) throws -> Film {
            let (frame, spots) = view(index)
            var shot = field
            shot.variant = Int32(index)
            shot.h = head
            return try expose("sheep", frame, Part.holder | Part.piece, shot, spots, samples: 192, like: still)
        }
        func view(_ index: Int) -> (frame: CGRect, spots: [SIMD4<Float>]) {
            let photo = skin.piece(index, of: most)
            return (centered(photo.natural).frame, place([middle], size: skin.scale(count: most) / photo.zoom))
        }
        func calm(_ index: Int) throws -> Film {
            if let ready = calms[index] { return ready }
            let film = try pose(index, head: 0)
            calms[index] = film
            return film
        }
        func finished(_ film: Film) throws -> Print {
            let (frame, spots) = view(0)
            let grass = try lawn ?? take("sheep", frame, Part.holder, field, spots, samples: 192, steady: true)
            lawn = grass
            return Print.piece(try stage.develop(film), over: grass, rough: .grass)
        }
        let flock = Assignment(file: skin.piece(0, of: most).cell.file, cells: (0..<most).map { index in
            { try finished(try calm(index)) }
        })
        let heads = (0..<most).compactMap { index -> Assignment? in
            guard let head = skin.head(index, of: most) else { return nil }
            return Assignment(file: head.frames[0].file, cells: head.frames.indices.map { step in
                { [self] in
                    let film = try pose(index, head: Float(step + 1) / Float(head.frames.count), like: try calm(index))
                    // 这只拍完了，平时那张的底片不用再留着占地方。
                    if step == head.frames.count - 1 { calms[index] = nil }
                    return try finished(film)
                }
            })
        }
        return meadows + [flock] + heads + [tokens(skin, "sheep", reach: 31, flags: Part.holder) { index in
            var shot = field
            shot.variant = Int32(index + 100)
            return shot
        }]
    }

    // MARK: 钞票

    private var cash: [Assignment] {
        let skin = Skins.skin(.cash)
        var list: [Assignment] = []
        for count in Board.counts {
            let back = skin.back(count: count, scheme: .light)
            guard let front = skin.front(count: count) else { continue }
            // 场景的原点在口袋正中。
            let pocket = front.subject, wallet = back.subject, move = CGSize(width: middle.x - pocket.midX, height: middle.y - pocket.midY)
            var shot = Shot()
            shot.a = Float(pocket.width / 2)
            shot.b = Float(pocket.height / 2)
            shot.c = 24
            shot.d = Float(wallet.height / 2)
            shot.e = Float(pocket.midY - wallet.midY)
            list.append(holder("cash", back.moved(by: move), shot, []))
            // 合上时的盖。几张大小一样的皮夹共用一张，拍一次就够。
            if let cover = skin.cover(count: count, scheme: .light)?.photo, !list.contains(where: { $0.file == cover.cell.file }) {
                list.append(Assignment(file: cover.cell.file, cells: [
                    piece("cash", cover.moved(by: move), shot, [], flags: Part.piece | Part.holder | Part.desk | 16, adding: Part.cover, samples: 192),
                ]))
            }
            // 口袋只有一张，拍一次就够。
            if count == Board.counts.lowerBound {
                list.append(Assignment(file: front.cell.file, cells: [
                    piece("cash", front.moved(by: move), shot, [], flags: Part.holder | Part.desk, samples: 256),
                ]))
            }
        }
        let note = centered(skin.piece(0, of: Board.counts.lowerBound))
        list.append(Assignment(file: note.cell.file, cells: [{ [self] in
            let art = try Artwork.banknote()
            var shot = Shot()
            shot.c = Float(art.width)
            shot.d = Float(art.height)
            // 图案接在 16 个空格后面。
            let ink = Array(repeating: SIMD4<Float>.zero, count: 16) + art.pixels
            let with = try take("note", note.frame, Part.piece | Part.desk, shot, ink, samples: 256)
            return Print.piece(with, over: try take("note", note.frame, Part.desk, shot, ink, samples: 256))
        }]))
        return list + [tokens(skin, "note", reach: 20, center: CGPoint(x: middle.x, y: middle.y - 8)) { index in
            var shot = Shot()
            shot.elevation = 12 * .pi / 180
            shot.variant = Int32(index)
            shot.h = 1
            return shot
        }]
    }

    // MARK: 花

    private var flower: [Assignment] {
        let skin = Skins.skin(.flower)
        let petals = Part.piece, calyx = Part.holder, heart: UInt32 = 16, beneath: UInt32 = 32, bald: UInt32 = 64
        // 花瓣伸得比花萼远，底要拍得比花萼那张大：花瓣和它的影子都落在这一块里。
        let bed = CGRect(x: 0, y: 0, width: 365, height: 370)
        var list: [Assignment] = []
        for count in Board.counts {
            var shot = Shot()
            shot.count = Int32(count)
            let back = skin.back(count: count, scheme: .light)
            func cut(_ film: Negative, _ frame: CGRect) -> Negative {
                func pixels(_ x: CGFloat) -> Int { Int((x * scale).rounded()) }
                return film.crop(x: pixels(frame.minX - bed.minX), y: pixels(frame.minY - bed.minY), width: pixels(frame.width), height: pixels(frame.height))
            }
            // 花瓣都摘光了的样子，每一片都拿它当底来比。
            let bare = { [self] in
                if let empty, empty.file == back.cell.file { return empty.film }
                let film = try take("flower", bed, calyx | Part.desk, shot)
                empty = (back.cell.file, film)
                return film
            }
            list.append(Assignment(file: back.cell.file, cells: [{ [self] in
                let film = cut(try bare(), back.frame)
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.8).under(.solid(film))
            }]))
            list.append(Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                let frame = skin.piece(index, of: count).frame
                var one = shot
                one.variant = Int32(index + 1)
                return { [self] in
                    Print.piece(try take("flower", frame, petals | calyx | Part.desk, one, samples: 160), over: cut(try bare(), frame))
                }
            }))
        }
        // 花心只有一张，压在八片花瓣上拍。
        let eight = 8
        var shot = Shot()
        shot.count = Int32(eight)
        if let front = skin.front(count: eight) {
            list.append(Assignment(file: front.cell.file, cells: [piece("flower", front, shot, [], flags: petals | calyx | Part.desk | beneath, adding: heart, samples: 256)]))
        }
        if let cover = skin.cover(count: eight, scheme: .light), let bud = cover.photo {
            list.append(Assignment(file: bud.cell.file, cells: [piece("flower", bud, shot, [], flags: Part.desk, adding: Part.cover, samples: 192)]))
            // 绽开时压在花瓣上面的那一团：不带萼，也不带影子。
            if case .bloom(_, let core) = cover.opening {
                list.append(Assignment(file: core.cell.file, cells: [{ [self] in
                    .solid(try take("flower", core.frame, Part.desk | Part.cover | bald, shot, samples: 192))
                }]))
            }
        }
        return list + [tokens(skin, "flower", reach: 30) { index in
            var shot = Shot()
            shot.count = 8
            shot.variant = Int32(index)
            shot.g = 1
            return shot
        }]
    }

    // MARK: 锦鲤

    /// 一条鱼怎么待着，换成场景里的：y 往上，转的方向也反过来。第二个里是身子弯多少、第几种花纹、尾巴摆到哪了。
    private func laid(_ swim: Swim, kind: Int) -> [SIMD4<Float>] {
        [SIMD4(Float(swim.center.x - middle.x), Float(middle.y - swim.center.y), Float(-swim.heading), Float(swim.length)),
         SIMD4(Float(-swim.curve), Float(kind % 10), Float(kind) * 1.9, 0)]
    }

    private var koi: [Assignment] {
        let skin = Skins.skin(.koi)
        let water: UInt32 = 16
        func shot(_ count: Int, _ scheme: ColorScheme) -> Shot {
            var shot = Shot()
            shot.count = Int32(count)
            shot.a = Float(skin.back(count: count, scheme: scheme).subject.width / 2)
            shot.h = scheme == .dark ? 1 : 0
            return shot
        }
        var list: [Assignment] = []
        for count in Board.counts {
            let fish = (0..<count).compactMap { index in skin.swim(index, of: count).map { laid($0, kind: index) } }.flatMap { $0 }
            let back = skin.back(count: count, scheme: .light)
            // 只有水的盆，每一条都拿它当底来比。
            let bare = { [self] in
                if let empty, empty.file == back.cell.file { return empty.film }
                let film = try take("koi", back.frame, Part.holder | Part.desk, shot(count, .light), fish)
                empty = (back.cell.file, film)
                return film
            }
            /// 盆、它的影子，再盖上水面映的光。
            func full(_ scheme: ColorScheme, _ film: Negative) throws -> Print {
                Print.shadow(film, open: try desk(Shot().elevation), strength: 0.8).under(.solid(film))
                    .under(.shine(try take("koi", back.frame, water, shot(count, scheme), samples: 128)))
            }
            list.append(Assignment(file: back.cell.file, cells: [{ try full(.light, try bare()) }]))
            list.append(Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                let frame = skin.piece(index, of: count).frame
                var one = shot(count, .light)
                one.variant = Int32(index + 1)
                return { [self] in
                    let with = try take("koi", frame, Part.piece | Part.holder | Part.desk, one, fish, samples: 160)
                    let x = Int(((frame.minX - back.frame.minX) * scale).rounded()), y = Int(((frame.minY - back.frame.minY) * scale).rounded())
                    return Print.piece(with, over: try bare().crop(x: x, y: y, width: with.width, height: with.height))
                }
            }))
            list.append(Assignment(file: skin.back(count: count, scheme: .dark).cell.file, cells: [{ [self] in
                try full(.dark, try take("koi", back.frame, Part.holder | Part.desk, shot(count, .dark), fish))
            }]))
        }
        let six = 6
        if let lotus = skin.cover(count: six, scheme: .light)?.photo {
            list.append(Assignment(file: lotus.cell.file, cells: [piece("koi", lotus, shot(six, .light), [.zero, .zero], flags: Part.holder | Part.desk, adding: Part.cover, samples: 192)]))
        }
        // 池塘里单独一条：八种花纹，怎么摆照皮肤里说的来。
        let coats = [0, 2, 1, 5, 3, 4, 7, 6]
        return list + [tokens(skin, "koi", reach: 30, spots: { [self] index, frame in
            skin.swim(token: index).map { laid($0.placed(in: frame), kind: coats[index]) } ?? []
        }) { _ in
            var shot = Shot()
            shot.count = 1
            shot.g = 1
            return shot
        }]
    }

    // MARK: 巧克力

    private var chocolate: [Assignment] {
        let skin = Skins.skin(.chocolate)
        /// 每一块的中心和半宽、半高，场景坐标。
        func laid(_ count: Int) -> [SIMD4<Float>] {
            (0..<count).map { index in
                let block = skin.piece(index, of: count).subject
                return SIMD4(Float(block.midX - middle.x), Float(middle.y - block.midY), Float(block.width / 2), Float(block.height / 2))
            }
        }
        /// 整板巧克力多大、在哪，金箔比它大出多少。
        func bar(_ count: Int) -> Shot {
            let back = skin.back(count: count, scheme: .light).subject, bar = (0..<count).reduce(CGRect.null) { $0.union(skin.piece($1, of: count).subject) }
            var shot = slab(bar, corner: 0)
            shot.e = Float((back.width - bar.width) / 2)
            shot.count = Int32(count)
            return shot
        }
        var list: [Assignment] = []
        for count in Board.counts {
            let shot = bar(count), blocks = laid(count), back = skin.back(count: count, scheme: .light)
            // 掰光了的金箔，每一块都拿它当底来比。
            let bare = { [self] in
                if let empty, empty.file == back.cell.file { return empty.film }
                let film = try take("chocolate", back.frame, Part.holder | Part.desk, shot, blocks, samples: 160)
                empty = (back.cell.file, film)
                return film
            }
            list.append(Assignment(file: back.cell.file, cells: [{ [self] in
                let film = try bare()
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.8).under(.solid(film))
            }]))
            list.append(Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                let frame = skin.piece(index, of: count).frame
                var one = shot
                one.variant = Int32(index + 1)
                return { [self] in
                    let with = try take("chocolate", frame, Part.piece | Part.holder | Part.desk, one, blocks, samples: 160)
                    let x = Int(((frame.minX - back.frame.minX) * scale).rounded()), y = Int(((frame.minY - back.frame.minY) * scale).rounded())
                    return Print.piece(with, over: try bare().crop(x: x, y: y, width: with.width, height: with.height), rough: .foil)
                }
            }))
        }
        let six = 6
        if let wrapper = skin.cover(count: six, scheme: .light)?.photo {
            // 底下的金箔自己也有影子，两层叠起来太深，这一层拍淡一点。
            list.append(Assignment(file: wrapper.cell.file, cells: [
                piece("chocolate", wrapper, bar(six), laid(six), flags: Part.desk, adding: Part.cover, samples: 192, shade: 0.8),
            ]))
        }
        return list + [tokens(skin, "chocolate", reach: 30) { index in
            var shot = Shot()
            shot.count = 1
            shot.variant = Int32(index)
            shot.g = 1
            return shot
        }]
    }

    // MARK: 存放处

    /// 存放处自己的坐标换成画布坐标：正中的底边落在场景的原点。
    private func store(_ photo: Photo) -> Photo { photo.moved(by: CGSize(width: middle.x - 140, height: middle.y - 318)) }

    private static let level = Float(9) * .pi / 180

    private var jar: [Assignment] {
        let photos = StoreKind.jar.photos.map(store)
        func half(_ variant: Int32) -> (Photo) throws -> Print {
            { [self] photo in
                var dark = Shot()
                dark.elevation = Self.level
                dark.variant = variant
                dark.backdrop = 0
                var light = dark
                light.backdrop = 1 / Develop.exposure
                return Print.glass(black: try take("jar", photo.frame, 1, dark, samples: 400), white: try take("jar", photo.frame, 1, light, samples: 400))
            }
        }
        var shot = Shot()
        shot.elevation = Self.level
        return [
            Assignment(file: photos[0].cell.file, cells: [{ [self] in
                // 玻璃透光，影子比实心的淡得多。
                let film = try take("jar", photos[0].frame, 1 | 2 | Part.desk, shot)
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.5, fade: 120).under(try half(2)(photos[0]))
            }]),
            Assignment(file: photos[1].cell.file, cells: [{ try half(1)(photos[1]) }]),
            Assignment(file: photos[2].cell.file, cells: [{ [self] in .solid(try take("jar", photos[2].frame, 2, shot, samples: 256)) }]),
        ]
    }

    private var pen: [Assignment] {
        let photos = StoreKind.pen.photos.map(store)
        let around: UInt32 = 16, front: UInt32 = 32, gate: UInt32 = 64
        let ground = CGRect(x: 6, y: 68, width: 268, height: 240).offsetBy(dx: middle.x - 140, dy: middle.y - 318)
        let shot = meadow(ground, corner: 40, gaps: 5, inset: 12)
        return [
            holder("sheep", photos[0], shot, [], flags: Part.holder | around),
            Assignment(file: photos[1].cell.file, cells: [piece("sheep", photos[1], shot, [], adding: front)]),
            Assignment(file: photos[2].cell.file, cells: [piece("sheep", photos[2], shot, [], adding: gate)]),
        ]
    }

    /// 池塘水面的半宽、半高，和角上圆弧的半径。
    private nonisolated static let water = (half: SIMD2<Double>(110, 132), corner: 88.0)
    /// 离岸多远，水里是负的。和 `pond.msl` 的 `shore` 一样。
    private nonisolated static func shore(_ p: SIMD2<Double>) -> Double {
        let q = SIMD2(abs(p.x), abs(p.y)) - water.half + water.corner, a = atan2(p.y, p.x)
        let box = min(max(q.x, q.y), 0) + hypot(max(q.x, 0), max(q.y, 0)) - water.corner
        return box - 3.6 * sin(a * 2 + 0.7) - 2.8 * sin(a * 3 + 2.1) - 1.4 * sin(a * 5 + 4.4)
    }

    /// 岸上一圈石头，大大小小一块挨一块：在哪、转了多少、多大。
    private static let rocks: [SIMD4<Float>] = {
        let count = 25
        func odd(_ index: Int, _ kind: Double) -> Double {
            let value = sin(Double(index) * 12.9898 + kind * 78.233 + 4.7) * 43_758.5453
            return value - value.rounded(.down)
        }
        /// 从正右边逆时针转 `angle`，离岸 12.5 点的地方。
        func bank(_ angle: Double) -> SIMD2<Double> {
            let way = SIMD2(cos(angle), sin(angle))
            var far = 120.0
            for _ in 0..<12 { far += 12.5 - shore(way * far) }
            return way * far
        }
        let steps = 1440, line = (0...steps).map { bank(Double($0) / Double(steps) * 2 * .pi) }
        var along = [0.0]
        for (a, b) in zip(line, line.dropFirst()) { along.append(along.last! + hypot(b.x - a.x, b.y - a.y)) }
        // 大小先随便定，再一起放大缩小，正好围满一圈。
        let sizes = (0..<count).map { 0.72 + 0.56 * odd($0, 1) }, unit = along.last! / sizes.reduce(0, +)
        var at = 0.0
        return sizes.enumerated().map { index, size in
            let mid = at + size * unit / 2
            at += size * unit
            let step = along.firstIndex { $0 >= mid } ?? steps
            let here = line[step], next = line[min(step + 4, steps)], before = line[max(step - 4, 0)]
            // 顺着岸躺着，各自歪一点，往里往外挪一点。
            let turn = atan2(next.y - before.y, next.x - before.x), out = SIMD2(sin(turn), -cos(turn)) * (odd(index, 2) - 0.5) * 5
            return SIMD4(Float(here.x + out.x), Float(here.y + out.y), Float(turn + (odd(index, 3) - 0.5) * 0.5), Float(size * unit * 0.56))
        }
    }()

    private var pond: [Assignment] {
        let photos = StoreKind.pond.photos.map(store)
        let afloat: UInt32 = 64, lily: UInt32 = 128
        var shot = Shot()
        shot.count = Int32(Self.rocks.count)
        shot.a = Float(Self.water.half.x)
        shot.b = Float(Self.water.half.y)
        shot.e = Float(Self.water.corner)
        // 池塘的中心在存放处画布上的 (140, 164)。
        shot.d = 318 - 164
        return [
            holder("pond", photos[0], shot, Self.rocks),
            Assignment(file: photos[1].cell.file, cells: [piece("pond", photos[1], shot, Self.rocks, adding: afloat, samples: 192)]),
            Assignment(file: photos[2].cell.file, cells: [piece("pond", photos[2], shot, Self.rocks, adding: lily, samples: 192)]),
        ]
    }

    private var safe: [Assignment] {
        let photos = StoreKind.safe.photos.map(store)
        let door: UInt32 = 1, body: UInt32 = 2, dial: UInt32 = 8, pane: UInt32 = 16
        var shot = Shot()
        shot.elevation = Self.level
        return [
            // 拨盘连影子一起拍在柜身上，会转的那一片再单独拍一张盖上去。
            holder("safe", photos[0], shot, [], flags: body | dial, fade: 130),
            Assignment(file: photos[1].cell.file, cells: [{ [self] in .solid(try take("safe", photos[1].frame, dial, shot, samples: 256)) }]),
            Assignment(file: photos[2].cell.file, cells: [{ [self] in
                let frame = photos[2].frame
                let with = try take("safe", frame, door | body, shot, samples: 256), without = try take("safe", frame, body, shot, samples: 256)
                var glass = Print.solid(try take("safe", frame, pane, shot, samples: 32))
                for index in glass.pixels.indices {
                    // 玻璃平平的，只斜着映出两道光。
                    let x = Float(index % glass.width) / Float(scale), y = Float(index / glass.width) / Float(scale)
                    let along = x + y * 0.62
                    func band(_ from: Float, _ to: Float) -> Float {
                        let up = min(max((along - from) / 5, 0), 1), down = min(max((to - along) / 5, 0), 1)
                        return up * down
                    }
                    let shine = 0.035 + 0.13 * band(96, 138) + 0.08 * band(148, 162)
                    glass.pixels[index] = SIMD4(repeating: shine * glass.pixels[index].w)
                }
                return glass.under(Print.piece(with, over: without))
            }]),
        ]
    }
}
