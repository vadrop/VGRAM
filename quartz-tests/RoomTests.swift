import Foundation
@main struct Tests {
 static func main() {
 let t = VGRoomState.now
 var a = VGRoomState(file: 24, video: false, author: 10, now: t)
 var b = VGRoomState(text:a.text(ru:true),author:10,now:t)!
 precondition(a == b)
 a.set(true,seconds:10,by:10,at:t+250)
 precondition(a.supersedes(b))
 b = VGRoomState(text:a.text(ru:false),author:10,now:t+500)!
 precondition(b.position(at:t+1250)==11)
 b.set(false,seconds:11,by:12,at:t+1250)
 precondition(b.supersedes(a) && !a.supersedes(b) && b.position(at:t+7000)==11)
 a = b
 a.set(true,seconds:23,by:10,at:t+2000)
 b.set(false,seconds:3,by:12,at:t+2000)
 precondition(b.supersedes(a) && !a.supersedes(b))
 a = b
 precondition(a.enqueue(99,by:10,at:t+2100))
 precondition(a.enqueue(66,by:10,at:t+2200))
 precondition(a.enqueue(99,by:10,at:t+2300))
 precondition(!a.enqueue(24,by:10,at:t+2400))
 precondition(a.files == [24,99,66])
 a.advance(by:10, at:t+2500)
 precondition(a.files == [99,66] && a.playing)
 precondition(VGRoomState(text:a.text(ru:true), author:10, now:t+3000)==a)
 precondition(VGRoomState(text:a.text(ru:true), author:10, now:t+30000000)==nil)
 precondition(VGRoomState(text:a.text(ru:true)+"x", author:10, now:t+3000)==nil)
 let other = VGRoomState(file: 99,video:true,author:10,now:t+3100)
 precondition(!other.supersedes(a))
 print("Room snapshots, participant changes, conflicts, seek, catch-up, pause, queue, next and stale invite checks passed")
 }
}
