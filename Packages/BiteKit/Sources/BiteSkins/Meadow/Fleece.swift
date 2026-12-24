import CoreGraphics

/// 标本：App 里活的羊、活的草地（`Meadow`）是拿这几样拼起来的，都由 `SkinStudio` 拍好。
///
/// 羊身上那团毛绕着圈拍，朝哪边都有一张；头顶那撮毛单独拍一小团。脸、耳朵、腿是现画的（`meadow.msl`），所以能迈步、低头、扭头。
/// 草皮只拍一块，四边接得上，一块接一块铺满屏幕；每个像素看到的那一点草有多高也拍下来，风一吹，越高的地方偏得越多，
/// 羊蹄也是照它埋进草里的。长度按羊自己的单位算（身子连头大约 50），照片用皮肤画布的坐标，都在正中。
package enum Fleece {
    /// 一团毛转一圈拍几张，头顶那撮拍几张。第 `n` 张朝着 `n / turns` 圈：0 朝右，往画面深处转为正。
    package static let turns = 32, puffs = 12
    package static let body = square(56, 46), puff = square(18, 18)
    /// 一条照片里放几张：排成一长条太宽。
    package static let row = 8
    /// 一单位拍几个像素。最大的羊在屏幕上一单位大约 6 个像素，毛是软的，差一点看不出来。
    package static let detail = 5.0

    /// 草皮横竖一样大，看着是正方形；地上的深度是它除以镜头仰角的正弦。
    package static let lawn = square(360, 360)
    package static let turf = 4.0
    /// 草皮里记的高度，1 是多高。
    package static let tall = 10.0

    /// 草里的小花：前几种是雏菊，后几种是毛茛。
    package static let blooms = 8, daisies = 5
    package static let bloom = square(9, 9)
    package static let petal = 8.0

    package static let wool = "flock-wool", tuft = "flock-tuft", grass = "flock-lawn", flower = "flock-bloom"

    private static func square(_ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: 170 - width / 2, y: 170 - height / 2, width: width, height: height)
    }
}
