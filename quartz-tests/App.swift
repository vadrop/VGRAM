import UIKit
typealias ViewController = UIViewController
struct AccountContext {
    var sharedContext: Self { self }
    var currentPresentationData: Self { self }
    var strings: Self { self }
    var baseLanguageCode: String { "ru" }
    func with<T>(_ f: (Self) -> T) -> T { f(self) }
}
func vadoGramNotifySettingsChanged() {}
enum VGColorPickerHelper { static func present(initialHex: String?, completion: @escaping (String) -> Void) {} }
var performTap: ((String,ViewController?) -> Void)?
func vadoGramListController(context: AccountContext, title: (String) -> String, favoriteScope: String?, favoriteFocus: String?, sections: (String) -> [VadoGramListSection], tap: @escaping (String, ViewController?) -> Void, toggle: (String, Bool) -> Void) -> UIViewController {
    performTap = tap
    let groups = sections("ru")
    assert(groups.count >= 3)
    return UIViewController()
}

@main
class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        let host = vgGradientSettings(context: AccountContext())
        host.view.backgroundColor = UIColor(white: 0.09, alpha: 1)
        host.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.makeKeyAndVisible()
        let label = UILabel(frame: CGRect(x: 0,y: 112,width: window.bounds.width,height: 56))
        label.textAlignment = .center
        label.textColor = .white
        label.text = "Градиент списка чатов"
        host.view.addSubview(label)
        UIView.setAnimationsEnabled(false)
        func log(_ text: String) { FileHandle.standardError.write(Data((text+"\n").utf8)) }
        log("Initialized")
        let actions = ["speed","style","apply/0","apply/1","apply/2"]
        for (i, name) in actions.enumerated() {
            let start = Double(i) * 3.5 + 5.5
            DispatchQueue.main.asyncAfter(deadline:.now()+start) { log("Tapping "+name); performTap?(name,host) }
            DispatchQueue.main.asyncAfter(deadline:.now()+start+1.6) {
                log("Checking "+name)
                guard let nav = host.presentedViewController as? UINavigationController, let picker = nav.topViewController as? UITableViewController else { fatalError("Missing picker") }
                let expected = i < 2 ? 3 : 2
                precondition(picker.tableView.numberOfRows(inSection: 0) == expected)
                let row = [2,1,0,1,0][i]
                picker.tableView(picker.tableView, didSelectRowAt: IndexPath(row: row,section: 0))
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+start+3.13) {
                log("Applied "+name)
                let defaults = UserDefaults.standard
                let k = "vadogram.gradient."
                precondition(defaults.bool(forKey: k+"enabled"))
                precondition(defaults.integer(forKey: k+"speed") == 2)
                precondition(defaults.bool(forKey:k+"animation"))
                if i > 0 { precondition(defaults.integer(forKey: k+"style") == 1) }
                if i >= 2 { precondition(defaults.stringArray(forKey:k+"colors")?.first == ["705fff","5c3cb6","343434"][i-2]) }
                if i == 4 { try! "PASS".write(to: FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("result.txt"), atomically:true, encoding:.utf8) }
            }
        }
        return true
    }
}
