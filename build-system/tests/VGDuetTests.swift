import Foundation

@main
struct VGDuetTests {
    static func main() {
        var queue = VGDuetOrder()
        precondition(queue.insert(.init(first:1,last:4,name:"Лето"),.end))
        precondition(queue.insert(.init(first:-1,last:-1,name:"Гость"),.next))
        precondition(queue.insert(.init(first:-4,last:-2,name:"Осень"),.afterPlaylist))
        precondition(queue.keys == [1,-1,2,3,4,-4,-3,-2])
        queue.remove(1)
        precondition(queue.current == -1)
        precondition(queue.insert(.init(first:5,last:6,name:"Зима"),.afterPlaylist))
        queue.remove(-1)
        precondition(queue.keys == [2,3,4,5,6,-4,-3,-2])
        queue.remove(3)
        precondition(queue.keys == [2,4,5,6,-4,-3,-2])
        var state = VGDuetState(code:"123456")
        state.order = queue
        state.set(false,at:67.125,host:false)
        var titles: [Int:String] = [:]
        let packet = state.status([-3:"Музыка · 2",2:"Чужая подпись"])
        let peer = VGDuetState(text:packet,code:state.code,fromHost:false,names:&titles)!
        precondition(peer.order == queue && peer.position == 67.125 && !peer.playing)
        precondition(titles[-3] == "Музыка · 2" && titles[2] == nil)
        precondition(VGDuetState(text:packet,code:"123457",fromHost:false,names:&titles) == nil)
        state.set(true,at:peer.position,host:true)
        precondition(state.stamp > peer.stamp && state.playing)
        precondition(VGDuetOrder(["A1–40 · Тест","A20 · Дубликат"]) == nil)
        precondition(VGDuetOrder(["B1–4 · Ошибка"]) == nil)
        precondition(VGDuetOrder(["A1–5001 · Много"]) == nil)
        precondition(VGDuetOrder(["A · Пропуск"]) == nil)
        print("Duet queue, attribution, pause, resume and wire format passed")
    }
}
