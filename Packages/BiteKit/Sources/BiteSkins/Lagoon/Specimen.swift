import CoreGraphics

/// 标本：一条笔直的锦鲤，照片里只有本色，没有光，也不带胸鳍。水里的鱼（`Lagoon`）没有哪一条的姿势是定好的，
/// 所以不拍整条的样子，App 里把标本贴在一条会弯的带子上，胸鳍另外拍一片，自己划水；光照着鱼这会儿朝哪边现打。
///
/// 三个文件，一格一样：每种花纹的身子、每种花纹的一片胸鳍，还有一条白鱼，灯绕着它转一圈，每个方向各一格，
/// 记的是身上每一处有多亮。长度按身长 100 算，照片用皮肤画布的坐标，鱼在正中，头朝右。
package enum Specimen {
    package static let length: CGFloat = 100
    /// 几种花纹，灯转一圈拍几格。
    package static let coats = 10, lamps = 12
    /// 身子：从尾巴尖后面到嘴尖前面，左右到腹鳍外面。胸鳍：根在画布正中，朝右张开。
    package static let body = CGRect(x: 110, y: 152, width: 114, height: 36), fin = CGRect(x: 167, y: 159, width: 26, height: 22)
    /// 一点拍几个像素。最长的一条在最大的手机上差不多一点对一点。光是糊的，小一半多就够。
    package static let detail = 5.5, soft = 2.5
    /// 深浅那几格里白是多亮：摊平在灯下是 1，迎着灯的那面更亮。
    package static let brightest: Float = 1.3

    package static let coat = "koi-coat", pectoral = "koi-fin", light = "koi-light"

    /// 嘴尖在照片里横着的位置，从左到右 0…1；身长在照片里占多宽。
    static let snout = (170 + length / 2 - body.minX) / body.width, span = length / body.width
}
