import UIKit

@main
class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    let world = VGWorldView(frame: .zero)
    var edges: [VGQuartz] = []
    let host = UIViewController()
    var lens = UIView()
    func tile(_ frame: CGRect, _ style: VGQuartz.Surface, _ radius: CGFloat, _ title: String, _ parent: UIView) -> UIView {
        let v = UIView(frame: frame)
        if style == .control {
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialDark))
            blur.frame = v.bounds
            blur.clipsToBounds = true
            blur.layer.cornerRadius = radius
            v.insertSubview(blur, at: 0)
        }
        parent.addSubview(v)
        let stone = VGQuartz()
        edges.append(stone)
        stone.layer.zPosition = 1
        stone.attach(v.layer, size: frame.size, radius: radius, dark: true, surface: style)
        if style == .avatar { v.layer.cornerRadius = radius; v.backgroundColor = UIColor(white: 0.13, alpha: 0.9) }
        let label = UILabel(frame: v.bounds)
        label.textColor = .white
        label.text = title
        label.textAlignment = .center
        label.font = .systemFont(ofSize: frame.height < 30 ? 11 : 15, weight: .semibold)
        v.addSubview(label)
        return v
    }

    func scene(_ material: VGMaterial) {
        VGMaterial.select(material)
        precondition(VGQuartz.color == 0xff939eae && VGMaterial.current == material)
        edges.removeAll()
        for v in host.view.subviews where v !== world { v.removeFromSuperview() }
        world.material = material
        let w = host.view.bounds.width, h = host.view.bounds.height
        _ = tile(CGRect(x:w/2-34,y:46,width:68,height:21),.badge,6,"VGRAM",host.view)
        _ = tile(CGRect(x:15,y:84,width:66,height:42),.control,21,"Изм.",host.view)
        for i in 0..<4 {
            _ = tile(CGRect(x:w-61-CGFloat(i)*48,y:84,width:42,height:42),.control,21,["↗","≡","◉","+"][i],host.view)
        }
        let rows = ["Избранное","Дизайн","Заметки","Музыка","vPROJECT","Канал","Альбом","Новости","Арт","VGRAM","Чаты","Друзья","Звук"]
        for (i,s) in rows.enumerated() {
            if CGFloat(i)*63+143 > h-192 { break }
            let y = CGFloat(i)*63+143
            _ = tile(CGRect(x:19,y:y,width:46,height:46),.avatar,23,String(s.prefix(1)),host.view)
            let label = UILabel(frame:CGRect(x:84,y:y,width:w-128,height:22))
            label.text = s
            label.textColor = .white
            label.font = .systemFont(ofSize:16, weight:.semibold)
            host.view.addSubview(label)
            let sub = UILabel(frame:label.frame.offsetBy(dx:0,dy:22))
            sub.text = "Обновление оформления"
            sub.font = .systemFont(ofSize:14)
            sub.textColor = UIColor(white:0.76,alpha:1)
            host.view.addSubview(sub)
            let line = UIView(frame:CGRect(x:84,y:y+54,width:w-100,height:0.5))
            line.backgroundColor = UIColor.white.withAlphaComponent(0.14)
            host.view.addSubview(line)
            if i == 4 { _ = tile(CGRect(x:w-46,y:y+12,width:22,height:22),.badge,11,"9",host.view) }
        }
        if material == .crystal { _ = tile(CGRect(x:14,y:h-153,width:w-28,height:40),.control,20,"",host.view) }
        for i in 0..<4 {
            let width = (w-28)/4
            let frame = CGRect(x:17+CGFloat(i)*width,y:h-151,width:width-6,height:36)
            if material == .aurora { VGFolderGlass().place(in: host.view,frame:frame);host.view.bringSubviewToFront(host.view.subviews[0]) }
            _ = tile(frame, i == 0 ? .selection : .row, 18, ["Все","college","Личные","work"][i],host.view)
        }
        _ = tile(CGRect(x:23,y:h-98,width:w-118,height:60),.control,30,"",host.view)
        _ = tile(CGRect(x:w-83,y:h-98,width:60,height:60),.control,30,"⌕",host.view)
        lens = tile(CGRect(x:27,y:h-95,width:(w-125)/3,height:54),.selection,27,"Чаты",host.view)
        VGQuartz.refresh()
    }
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        self.window = window
        host.view.backgroundColor = .black
        window.rootViewController = host
        window.makeKeyAndVisible()
        world.frame = host.view.bounds
        host.view.addSubview(world)
        UserDefaults.standard.set("ff939eae",forKey: "vadogram.gradientTheme")
        VGMaterial.select(nil)
        precondition(VGMaterial.current == nil)
        scene(.crystal)
        DispatchQueue.main.asyncAfter(deadline: .now()+5.4) {
            UserDefaults.standard.set("fff579a5",forKey: "vadogram.gradientTheme")
            VGQuartz.refresh()
            precondition(VGMaterial.current == .crystal)
            let card = UIView(frame:CGRect(x:8,y:216,width:self.host.view.bounds.width-16,height:228))
            card.layer.cornerRadius = 18
            card.backgroundColor = .black
            self.host.view.addSubview(card)
            let first = self.tile(CGRect(x:16,y:36,width:220,height:60),.incoming,17,"Вечером на связи?",card)
            let second = self.tile(CGRect(x:card.bounds.width-232,y:116,width:216,height:60),.outgoing,17,"Да, после семи",card)
            for v in [first,second] {
                v.layer.cornerRadius = 17
                v.backgroundColor = v === first ? UIColor(white:0.15,alpha:1) : UIColor(red:0.42,green:0.16,blue:0.33,alpha:1)
            }
        }
        for frame in 0...150 {
            DispatchQueue.main.asyncAfter(deadline: .now()+1.0+Double(frame)/30) {
                VGMaterial.scroll(CGFloat(frame) * 4)
            }
        }
        for (delay,index) in [(3.0,1),(5.0,2),(8.0,0),(11.0,1),(13.0,2),(15.0,1)] {
            DispatchQueue.main.asyncAfter(deadline: .now()+delay) {
                if delay == 8 { UserDefaults.standard.set("ff939eae",forKey:"vadogram.gradientTheme"); self.scene(.aurora); return }
                VGMaterial.pulse(self.lens.layer, at: CGPoint(x:self.lens.bounds.midX,y:27),lens:true)
                UIView.animate(withDuration:0.5,delay:0,usingSpringWithDamping:0.83,initialSpringVelocity:0,options:[],animations:{
                    self.lens.frame.origin.x = 27 + CGFloat(index)*self.lens.bounds.width
                })
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+14) {
            let p = VGRoomPanel(video:true,ru:true)
            self.host.view.addSubview(p)
            p.position()
            p.title.text = "Смотрим вместе"
            p.detail.text = "0:15 / 1:00"
            p.progress.value = 0.25
            DispatchQueue.main.asyncAfter(deadline: .now()+1.5) { p.fold.sendActions(for: .touchUpInside) }
        }
        return true
    }
}
