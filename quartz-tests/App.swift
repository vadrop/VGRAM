import UIKit

@main
class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var finishes: [VGQuartz] = []
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        let vc = UIViewController()
        window.rootViewController = vc
        let width = window.bounds.width
        vc.view.backgroundColor = .black
        for i in 0..<6 {
            let dark = i < 3
            let outgoing = i % 3 == 1
            let panel = UIView(frame: CGRect(x: 0, y: 100 + CGFloat(i) * 74, width: width, height: 74))
            panel.backgroundColor = UIColor(white: dark ? 0.06 : 0.95, alpha: 1)
            vc.view.addSubview(panel)
            let length: CGFloat = i % 3 == 2 ? 158 : min(285, width - 50)
            let label = UILabel(frame: CGRect(x: outgoing ? width - length - 20 : 20, y: 15, width: length, height: 44))
            label.text = i % 3 == 2 ? "Моно" : (outgoing ? "Да, после семи" : "Вечером на связи?")
            label.textAlignment = .center
            label.layer.cornerRadius = 17
            label.layer.backgroundColor = UIColor(white: dark ? 0.15 : 1, alpha: 1).cgColor
            label.textColor = dark ? .white : .black
            panel.addSubview(label)
            let q = VGQuartz()
            q.previewColor = [UInt32(0xffad70f5), 0xff48d4af, 0xff808080][i % 3]
            q.attach(label.layer, size: label.bounds.size, radius: 17, dark: dark, weight: 1.09, surface: outgoing ? .outgoing : .incoming)
            finishes.append(q)
        }
        window.makeKeyAndVisible()
        return true
    }
}
