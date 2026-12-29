import BiteCore
import BiteSkins
import CoreGraphics
import Foundation
import Metal
import SwiftUI

/// 要拍的一个文件：叫什么，里面从左到右每一格怎么拍。名字和取景都从皮肤里来，这里只管布景。
@MainActor struct Assignment {
    var file: String
    var cells: [() throws -> Print]
}

private extension Skin {
    /// 垫在底下的容器。没有容器的（`Skin.wild`）别用。
    func holder(count: Int, scheme: ColorScheme) -> Photo { back(count: count, scheme: scheme)! }
}

/// App 里画水、草地、天、雪地、海、沙滩、温泉、落叶地的那几套，不会动的地方用的照片和图标都拿它们画。标本还没拍过时没有。
@MainActor struct Painters {
    let water: LagoonPaint?, grass: MeadowPaint?, sky: SkyPaint?, snow: SnowPaint?, sea: SeaPaint?, sand: BeachPaint?, spring: OnsenPaint?, leaves: GrovePaint?

    init(_ device: MTLDevice) async {
        (water, grass, sky, snow) = (await LagoonPaint.make(device), await MeadowPaint.make(device), await SkyPaint.make(device), await SnowPaint.make(device))
        (sea, sand, spring, leaves) = (await SeaPaint.make(device), await BeachPaint.make(device), await OnsenPaint.make(device), await GrovePaint.make(device))
    }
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
    private var desks: [Float: Float] = [:]
    private let paint: Painters

    init(stage: Stage, care: Double, paint: Painters) {
        (self.stage, self.care, self.paint) = (stage, care, paint)
    }

    var all: [Assignment] { orange + blueberry + strawberry + pomegranate + sheep + cash + flower + koi + chocolate + balloon + penguin + jellyfish + crab + capybara + hedgehog + piggy + jar + safe + pig }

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
                      scale: Double? = nil, samples: Double = 96) throws -> Negative {
        var shot = shot
        shot.flags = flags
        return try stage.shoot(scene, frame: frame, scale: scale ?? self.scale, samples: max(4, Int(samples * care)), shot: shot, spots: spots)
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
                       adding: UInt32 = Part.piece, scale: Double? = nil, samples: Double = 160,
                       shade: Float = 1) -> () throws -> Print {
        { [self] in
            let with = try take(scene, photo.frame, flags | adding, shot, spots, scale: scale, samples: samples)
            let without = try take(scene, photo.frame, flags, shot, spots, scale: scale, samples: samples)
            return Print.piece(with, over: without, rough: scene == "koi" ? .water : nil, shade: shade)
        }
    }

    /// 存放处里用的单独一份，八个样子排成一条：正方形，东西占中间，`reach` 是它的中心到边有多远。
    /// `spots` 给每一格要的摆法，不给就是正中一份。
    private func tokens(_ skin: any Skin, _ scene: String, reach: CGFloat, center: CGPoint? = nil, flags: UInt32 = Part.desk, samples: Double = 256, shade: Float = 1,
                        spots: ((Int, CGRect) -> [SIMD4<Float>])? = nil, _ shot: (Int) -> Shot) -> Assignment {
        let side = reach * 2 * TokenView.margin, center = center ?? middle
        let frame = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let cell = skin.token(0)
        return Assignment(file: cell.file, cells: (0..<cell.count).map { index in
            piece(scene, Photo(cell, of: frame, frame: frame), shot(index), spots?(index, frame) ?? place([middle]), flags: flags,
                  scale: 184 / side, samples: samples, shade: shade)
        })
    }

    // MARK: 橘子

    private var orange: [Assignment] {
        let skin = Skins.skin(.orange)
        var list: [Assignment] = []
        for count in Board.counts {
            var shot = Shot()
            shot.count = Int32(count)
            let back = skin.holder(count: count, scheme: .light)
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
                let back = skin.holder(count: count, scheme: scheme)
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
            var shot = shot(skin.holder(count: count, scheme: scheme).subject)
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

    // MARK: 猪猪储蓄罐

    /// 金币直接躺在页面上。正面、背面几种份数共用一张，和蓝莓一样；背面的珐琅浅色、深色各一张。压过的痕迹每种份数一张，拿平的页面来比，
    /// 两种底色上浓淡不一样：浅的上面看的是暗的那道边，黑的上面看的是亮的那道。
    private var piggy: [Assignment] {
        let skin = Skins.skin(.piggy), most = Board.counts.upperBound
        func coins(_ photo: (Int) -> Photo, back: Bool, night: Bool) -> Assignment {
            Assignment(file: photo(0).cell.file, cells: (0..<most).map { index in
                let photo = photo(index)
                var shot = Shot()
                (shot.count, shot.variant, shot.f, shot.h) = (1, Int32(index), back ? 1 : 0, night ? 1 : 0)
                return piece("piggy", centered(photo.natural), shot, place([middle], size: skin.scale(count: most) / photo.zoom), flags: Part.desk)
            })
        }
        func trace(_ count: Int, _ scheme: ColorScheme) -> Assignment {
            let photo = skin.holder(count: count, scheme: scheme), night = scheme == .dark
            return Assignment(file: photo.cell.file, cells: [{ [self] in
                var shot = Shot()
                shot.count = Int32(count)
                let pressed = try take("piggy", photo.frame, Part.holder | Part.desk, shot, laid(skin, count), samples: 192)
                let flat = try take("piggy", photo.frame, Part.desk, shot, laid(skin, count), samples: 192)
                return Print.trace(pressed, over: flat, ink: night ? .zero : SIMD3(0.42, 0.20, 0.22), dark: night ? 1.0 : 0.75, light: night ? 1.5 : 1.1)
            }])
        }
        return Board.counts.flatMap { [trace($0, .light), trace($0, .dark)] } + [
            coins({ skin.piece($0, of: most) }, back: false, night: false),
            coins({ skin.asleep($0, of: most, scheme: .light)! }, back: true, night: false),
            coins({ skin.asleep($0, of: most, scheme: .dark)! }, back: true, night: true),
            tokens(skin, "piggy", reach: 27) { index in
                var shot = Shot()
                (shot.count, shot.variant, shot.g) = (1, Int32(index), 1)
                return shot
            },
        ]
    }

    // MARK: 石榴

    private var pomegranate: [Assignment] {
        let skin = Skins.skin(.pomegranate)
        var list: [Assignment] = []
        for count in Board.counts {
            var shot = Shot()
            shot.count = Int32(count)
            let back = skin.holder(count: count, scheme: .light), centers = place(skin.spots(count: count))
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

    // MARK: 热气球

    /// 小组件、换样子的卡片用的球和天，拿 App 里那套（`SkyPaint`）画：样子才一模一样。夜里的另有一套，球自己亮着。
    private var balloon: [Assignment] {
        let skin = BalloonSkin(), most = Board.counts.upperBound
        /// 第 `index` 只，连吊篮的正中在取景的哪里照 `photo` 来，球伞的半径 `size` 点。
        func one(_ index: Int, _ photo: Photo, _ scheme: ColorScheme, cloud: Bool = false, size: Double, scale: Double) -> () throws -> Print {
            { [self] in
                let frame = photo.frame.offsetBy(dx: -photo.subject.midX, dy: -photo.subject.midY)
                guard let picture = paint.sky?.portrait(BalloonSkin.stances[index], night: scheme == .dark, cloud: cloud, in: frame, size: size, scale: scale) else { throw Trouble("热气球画不出来") }
                return try Print(picture)
            }
        }
        func fleet(_ scheme: ColorScheme, cloud: Bool) -> Assignment {
            let photos = (0..<most).map { ((cloud ? skin.asleep($0, of: most, scheme: scheme) : nil) ?? skin.piece($0, of: most)).lit(skin, scheme) }
            return Assignment(file: photos[0].cell.file, cells: photos.enumerated().map { one($0, $1.natural, scheme, cloud: cloud, size: BalloonSkin.radius * BalloonSkin.shot, scale: scale) })
        }
        return [ColorScheme.light, .dark].flatMap { scheme -> [Assignment] in
            let token = skin.token(0).lit(skin, scheme), square = CGRect(x: -50, y: -50, width: 100, height: 100)
            return [
                fleet(scheme, cloud: false), fleet(scheme, cloud: true),
                // 单独一只，连吊篮比方框高一点点。
                Assignment(file: token.file, cells: (0..<token.count).map { one($0, Photo(token, of: square, frame: square), scheme, size: 1.10 * 100 / TokenView.margin / 3.19, scale: 1.84) }),
            ] + [skin.scene(scheme)].compactMap { $0 }.map { photo in
                Assignment(file: photo.cell.file, cells: [{ [self] in
                    guard let picture = paint.sky?.sky(photo.frame.size, night: scheme == .dark, scale: 1.5) else { throw Trouble("天画不出来") }
                    return try Print(picture)
                }])
            }
        }
    }

    // MARK: 企鹅、螃蟹、水豚、刺猬

    /// 从斜上方看一片平地的几种，小组件、换样子的卡片用的动物和地，拿 App 里那几套画：样子才一模一样。
    /// 正中在脚底下的地往上 `waist` 个单位；`long` 是单独一只（存放处的一份）最长的一边有几个单位，比方框大一点点。
    private func ground(_ skin: any Skin, waist: CGFloat, shot: CGFloat, long: Double,
                        portrait: @escaping (_ index: Int, _ asleep: Bool, CGRect, _ size: Double, _ scale: Double) -> CGImage?,
                        field: @escaping (CGSize, _ night: Bool, _ scale: Double) -> CGImage?) -> [Assignment] {
        let most = Board.counts.upperBound
        /// 第 `index` 只，正中在取景的哪里照 `photo` 来，一单位画 `size` 点。
        func one(_ index: Int, _ photo: Photo, asleep: Bool = false, size: Double, scale: Double) -> () throws -> Print {
            {
                let frame = photo.frame.offsetBy(dx: -photo.subject.midX, dy: -photo.subject.midY - Double(waist) * size)
                guard let picture = portrait(index, asleep, frame, size, scale) else { throw Trouble("\(skin.id) 画不出来") }
                return try Print(picture)
            }
        }
        func flock(asleep: Bool) -> Assignment {
            let photos = (0..<most).map { (asleep ? skin.asleep($0, of: most, scheme: .light) : nil) ?? skin.piece($0, of: most) }
            return Assignment(file: photos[0].cell.file, cells: photos.enumerated().map { one($0, $1.natural, asleep: asleep, size: Double(shot), scale: scale) })
        }
        let token = skin.token(0), square = CGRect(x: -50, y: -50, width: 100, height: 100)
        return [
            flock(asleep: false), flock(asleep: true),
            Assignment(file: token.file, cells: (0..<token.count).map { one($0, Photo(token, of: square, frame: square), size: 1.10 * 100 / TokenView.margin / long, scale: 1.84) }),
        ] + [ColorScheme.light, .dark].compactMap { scheme in
            skin.scene(scheme).map { photo in
                Assignment(file: photo.cell.file, cells: [{
                    guard let picture = field(photo.frame.size, scheme == .dark, 1.5) else { throw Trouble("\(skin.id) 的地画不出来") }
                    return try Print(picture)
                }])
            }
        }
    }

    private var penguin: [Assignment] {
        ground(PenguinSkin(), waist: PenguinSkin.waist, shot: PenguinSkin.shot, long: 80) { [paint] in
            paint.snow?.portrait(PenguinSkin.stances[$0], asleep: $1, order: $0, in: $2, size: $3, scale: $4)
        } field: { [paint] in paint.snow?.field($0, night: $1, scale: $2) }
    }

    private var crab: [Assignment] {
        ground(CrabSkin(), waist: CrabSkin.waist, shot: CrabSkin.shot, long: 108) { [paint] in
            paint.sand?.portrait(CrabSkin.stances[$0], asleep: $1, order: $0, in: $2, size: $3, scale: $4)
        } field: { [paint] in paint.sand?.field($0, night: $1, scale: $2) }
    }

    private var capybara: [Assignment] {
        ground(CapybaraSkin(), waist: CapybaraSkin.waist, shot: CapybaraSkin.shot, long: 98) { [paint] in
            paint.spring?.portrait(CapybaraSkin.stances[$0], asleep: $1, order: $0, in: $2, size: $3, scale: $4)
        } field: { [paint] in paint.spring?.field($0, night: $1, scale: $2) }
    }

    private var hedgehog: [Assignment] {
        ground(HedgehogSkin(), waist: HedgehogSkin.waist, shot: HedgehogSkin.shot, long: 86) { [paint] in
            paint.leaves?.portrait(HedgehogSkin.stances[$0], asleep: $1, order: $0, in: $2, size: $3, scale: $4)
        } field: { [paint] in paint.leaves?.field($0, night: $1, scale: $2) }
    }

    // MARK: 水母

    /// 小组件、换样子的卡片用的水母和海，拿 App 里那套（`SeaPaint`）画：样子才一模一样。夜里的另有一套，水母自己亮着。
    private var jellyfish: [Assignment] {
        let skin = JellyfishSkin(), most = Board.counts.upperBound
        /// 第 `index` 只，连触手的正中在取景的哪里照 `photo` 来，伞的半径 `size` 点。
        func one(_ index: Int, _ photo: Photo, _ scheme: ColorScheme, asleep: Bool = false, size: Double, scale: Double) -> () throws -> Print {
            { [self] in
                let frame = photo.frame.offsetBy(dx: -photo.subject.midX, dy: -photo.subject.midY + Double(JellyfishSkin.mouth / JellyfishSkin.radius) * size)
                guard let picture = paint.sea?.portrait(JellyfishSkin.stances[index], night: scheme == .dark, asleep: asleep, order: index, in: frame, size: size, scale: scale) else { throw Trouble("水母画不出来") }
                return try Print(picture)
            }
        }
        func school(_ scheme: ColorScheme, asleep: Bool) -> Assignment {
            let photos = (0..<most).map { ((asleep ? skin.asleep($0, of: most, scheme: scheme) : nil) ?? skin.piece($0, of: most)).lit(skin, scheme) }
            return Assignment(file: photos[0].cell.file, cells: photos.enumerated().map { one($0, $1.natural, scheme, asleep: asleep, size: Double(JellyfishSkin.radius * JellyfishSkin.shot), scale: scale) })
        }
        return [ColorScheme.light, .dark].flatMap { scheme -> [Assignment] in
            let token = skin.token(0).lit(skin, scheme), square = CGRect(x: -50, y: -50, width: 100, height: 100)
            return [
                school(scheme, asleep: false), school(scheme, asleep: true),
                // 单独一只，连触手比方框高一点点。
                Assignment(file: token.file, cells: (0..<token.count).map { one($0, Photo(token, of: square, frame: square), scheme, size: 1.10 * 100 / TokenView.margin / 3.5, scale: 1.84) }),
            ] + [skin.scene(scheme)].compactMap { $0 }.map { photo in
                Assignment(file: photo.cell.file, cells: [{ [self] in
                    guard let picture = paint.sea?.sea(photo.frame.size, night: scheme == .dark, scale: 1.5) else { throw Trouble("海画不出来") }
                    return try Print(picture)
                }])
            }
        }
    }

    // MARK: 羊

    /// 小组件、换样子的卡片用的羊和草地，拿 App 里那套（`MeadowPaint`）画：样子才一模一样。拍好标本、重新编译过才画得出来。
    private var sheep: [Assignment] {
        let skin = SheepSkin()
        func scene(_ scheme: ColorScheme) -> Assignment? {
            guard let photo = skin.scene(scheme) else { return nil }
            return Assignment(file: photo.cell.file, cells: [{ [self] in
                guard let picture = paint.grass?.lawn(photo.frame.size, plain: SheepSkin.plain, night: scheme == .dark ? 1 : 0, scale: 1.5) else { throw Trouble("草地画不出来") }
                return try Print(picture)
            }])
        }
        /// 一只羊，身子正中在取景的哪里照 `photo` 来，一单位画 `size` 点。
        func sheep(_ index: Int, _ photo: Photo, asleep: Bool = false, size: Double, scale: Double) -> () throws -> Print {
            { [self] in
                let frame = photo.frame.offsetBy(dx: -photo.subject.midX, dy: -photo.subject.midY)
                let stance = SheepSkin.stances[index % SheepSkin.stances.count]
                guard let picture = paint.grass?.portrait(stance, asleep: asleep, order: index, in: frame, size: size, scale: scale)
                else { throw Trouble("羊画不出来") }
                return try Print(picture)
            }
        }
        /// 十只一条，醒着的和趴着睡的各一条。
        func flock(asleep: Bool) -> Assignment {
            let most = Board.counts.upperBound
            let photos = (0..<most).map { (asleep ? skin.asleep($0, of: most, scheme: .light) : nil) ?? skin.piece($0, of: most) }
            return Assignment(file: photos[0].cell.file, cells: photos.enumerated().map { sheep($0, $1.natural, asleep: asleep, size: SheepSkin.shot, scale: scale) })
        }
        let side = 31 * 2 * TokenView.margin, token = skin.token(0)
        let square = CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
        return fleece + [ColorScheme.light, .dark].compactMap(scene) + [
            flock(asleep: false), flock(asleep: true),
            Assignment(file: token.file, cells: (0..<token.count).map { sheep($0, Photo(token, of: square, frame: square), size: 1, scale: 184 / side) }),
        ]
    }

    /// 活的羊、活的草地用的标本（`Fleece`）。
    private var fleece: [Assignment] {
        let body: UInt32 = 2048, puff: UInt32 = 4096, tile: UInt32 = 8192, sprig: UInt32 = 16384, height: UInt32 = 1024
        // 从斜上方看，地上的进深要按仰角放长。
        let slope = Float(38) * .pi / 180
        var field = slab(CGRect(x: -30, y: -30, width: 400, height: 400), corner: 40)
        field.elevation = slope
        field.b /= sin(slope)
        field.d /= sin(slope)
        /// 一团毛转着圈拍，底下垫着草地：肚子底下映着草的绿。
        func round(_ file: String, _ frame: CGRect, _ flag: UInt32, _ turns: ClosedRange<Int>, of all: Int) -> Assignment {
            Assignment(file: file, cells: turns.map { turn in
                { [self] in
                    var shot = field
                    shot.f = Float(turn) / Float(all) * 2 * .pi
                    var film = try take("sheep", frame, Part.piece | Part.holder | flag, shot, scale: Fleece.detail, samples: 192)
                    film.holder = film.holder.map { _ in .zero }
                    return .solid(film)
                }
            })
        }
        let rows = stride(from: 0, to: Fleece.turns, by: Fleece.row).map { first in
            round("\(Fleece.wool)-\(first / Fleece.row)", Fleece.body, body, first...(first + Fleece.row - 1), of: Fleece.turns)
        }
        var turf = Shot()
        turf.elevation = slope
        turf.a = Float(Fleece.lawn.width / 2)
        turf.b = Float(Fleece.lawn.height / 2) / sin(slope)
        return rows + [
            round(Fleece.tuft, Fleece.puff, puff, 0...(Fleece.puffs - 1), of: Fleece.puffs),
            // 一格是颜色，一格是每个像素看到的那一点草离地多高。
            Assignment(file: Fleece.grass, cells: [0, height].map { flag in
                { [self] in
                    let film = try take("sheep", Fleece.lawn, Part.holder | tile | flag, turf, scale: Fleece.turf, samples: flag > 0 ? 32 : 128)
                    return flag > 0 ? .level(film) : .solid(film)
                }
            }),
            Assignment(file: Fleece.flower, cells: (0..<Fleece.blooms).map { index in
                { [self] in
                    var shot = field
                    shot.variant = Int32(index)
                    shot.f = index < Fleece.daisies ? 0 : 1
                    var film = try take("sheep", Fleece.bloom, Part.holder | sprig, shot, scale: Fleece.petal, samples: 256)
                    film.holder = film.holder.map { _ in .zero }
                    return .solid(film)
                }
            }),
        ]
    }

    // MARK: 钞票

    private var cash: [Assignment] {
        let skin = Skins.skin(.cash)
        var list: [Assignment] = []
        for count in Board.counts {
            let back = skin.holder(count: count, scheme: .light)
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
            let back = skin.holder(count: count, scheme: .light)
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
        let skin = KoiSkin(), big: UInt32 = 8, small: UInt32 = 16
        var shot = Shot()
        shot.count = 1
        /// 一条一张，底下只有水底接着影子。
        var list = Board.counts.map { count in
            Assignment(file: skin.piece(0, of: count).cell.file, cells: (0..<count).map { index in
                piece("koi", skin.piece(index, of: count), shot, laid(skin.swim(index, of: count), kind: index), flags: Part.desk, shade: 0.5)
            })
        }
        if let lotus = skin.cover(count: 6, scheme: .light)?.photo {
            list.append(Assignment(file: lotus.cell.file, cells: [piece("koi", lotus, shot, [.zero, .zero], flags: Part.desk, adding: big, samples: 192, shade: 0.6)]))
        }
        // 小荷叶的照片正中是原点，和 340 见方的画布正中对上。
        var lilies = Lilies.photo
        lilies.frame = lilies.frame.offsetBy(dx: middle.x - lilies.subject.midX, dy: middle.y - lilies.subject.midY)
        list.append(Assignment(file: lilies.cell.file, cells: [piece("koi", lilies, shot, [.zero, .zero], flags: Part.desk, adding: small, samples: 256, shade: 0.6)]))
        // 单独一条：八种花纹，怎么摆照皮肤里说的来。
        let coats = [0, 2, 1, 5, 3, 4, 7, 6]
        list.append(tokens(skin, "koi", reach: 30, shade: 0.6, spots: { [self] index, frame in laid(skin.swim(token: index).placed(in: frame), kind: coats[index]) }) { _ in
            var shot = shot
            shot.g = 1
            return shot
        })
        return list + specimens + still
    }

    /// 不会动的地方用的一片水：App 里画水的那套（`LagoonPaint`），一条鱼都不放，停在一刻。
    private var still: [Assignment] {
        [ColorScheme.light, .dark].compactMap { scheme in
            guard let photo = KoiSkin().scene(scheme) else { return nil }
            return Assignment(file: photo.cell.file, cells: [{ [self] in
                let lagoon = Lagoon()
                lagoon.arrange(.init(size: photo.frame.size, leaf: .zero, leafRadius: 0, words: .zero, clear: .zero, floor: photo.frame.height))
                lagoon.fill(.init(pages: [], stored: 0))
                lagoon.night = scheme == .dark ? 1 : 0
                for frame in 0...600 { lagoon.advance(to: Double(frame) / 60) }
                guard let picture = paint.water?.picture(lagoon.shot, scale: 1.5) else { throw Trouble("水画不出来") }
                return try Print(picture)
            }])
        }
    }

    /// 水里自己游的鱼用的标本（`Specimen`）：一条笔直的，只要本色；一片胸鳍；一条白鱼，灯绕着它转一圈。
    private var specimens: [Assignment] {
        let naked: UInt32 = 512
        func shot(_ part: Float, lamp: Int = 0) -> Shot {
            var shot = Shot()
            shot.count = 1
            shot.d = part
            shot.f = Float(lamp) / Float(Specimen.lamps) * 2 * .pi
            return shot
        }
        func fish(_ kind: Int) -> [SIMD4<Float>] { [SIMD4(0, 0, 0, Float(Specimen.length)), SIMD4(0, Float(kind), Float(kind) * 1.9, 1)] }
        func coats(_ file: String, _ frame: CGRect, _ part: Float) -> Assignment {
            Assignment(file: file, cells: (0..<Specimen.coats).map { kind in
                { [self] in .coat(try take("koi", frame, Part.piece | naked, shot(part), fish(kind), scale: Specimen.detail, samples: 256)) }
            })
        }
        return [
            coats(Specimen.coat, Specimen.body, 1), coats(Specimen.pectoral, Specimen.fin, 2),
            Assignment(file: Specimen.light, cells: (0..<Specimen.lamps).map { lamp in
                { [self] in
                    .tone(try take("koi", Specimen.body, Part.piece | Part.desk, shot(1, lamp: lamp), fish(10), scale: Specimen.soft, samples: 512),
                          open: try desk(Shot().elevation), brightest: Specimen.brightest)
                }
            }),
        ]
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
            let back = skin.holder(count: count, scheme: .light).subject, bar = (0..<count).reduce(CGRect.null) { $0.union(skin.piece($1, of: count).subject) }
            var shot = slab(bar, corner: 0)
            shot.e = Float((back.width - bar.width) / 2)
            shot.count = Int32(count)
            return shot
        }
        var list: [Assignment] = []
        for count in Board.counts {
            let shot = bar(count), blocks = laid(count), back = skin.holder(count: count, scheme: .light)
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

    /// 玻璃小猪：身子和罐子一样前后两半分开拍，前一半上接着瓷鼻子、瓷脚和投币口。耳朵叠在玻璃外面，眼睛会动，都单拍。
    private var pig: [Assignment] {
        // App 里摆得高一点，拍的时候脚底还在原来的地方。
        let photos = StoreKind.pig.photos.map { store($0.moved(by: CGSize(width: 0, height: StoreKind.raised))) }
        let china: UInt32 = 2, open: UInt32 = 8, smile: UInt32 = 16, ears: UInt32 = 32
        var shot = Shot()
        shot.elevation = Self.level
        func half(_ variant: Int32, _ photo: Photo) throws -> Print {
            var dark = shot
            dark.variant = variant
            dark.backdrop = 0
            var light = dark
            light.backdrop = 1 / Develop.exposure
            return Print.tinted(black: try take("pig", photo.frame, 1, dark, samples: 400), white: try take("pig", photo.frame, 1, light, samples: 400))
        }
        func solid(_ flag: UInt32, _ photo: Photo) -> () throws -> Print {
            { [self] in .solid(try take("pig", photo.frame, flag, shot, samples: 256)) }
        }
        return [
            Assignment(file: photos[0].cell.file, cells: [{ [self] in
                let film = try take("pig", photos[0].frame, 1 | china | Part.desk, shot)
                return Print.shadow(film, open: try desk(shot.elevation), strength: 0.5, fade: 120).under(try half(2, photos[0]))
            }]),
            Assignment(file: photos[1].cell.file, cells: [{ try half(1, photos[1]).under(try solid(china, photos[1])()) }]),
            Assignment(file: photos[2].cell.file, cells: [solid(ears, photos[2])]),
            Assignment(file: photos[3].cell.file, cells: [solid(open, photos[3])]),
            Assignment(file: photos[4].cell.file, cells: [solid(smile, photos[4])]),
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
