import ActivityKit
import Foundation

struct ChargingActivity113:ActivityAttributes {
    struct ContentState:Codable,Hashable {
        var soc:Double?
        var power:Double?
        var energy:Double?
        var amount:Double?
        var updatedAt:Date
        var ended:Bool
    }
    var accountScope:String
    var sessionID:String
    var chargerName:String
}
