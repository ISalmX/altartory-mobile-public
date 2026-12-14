import SwiftUI
import WidgetKit
import ActivityKit

@main struct TartoryLiveBundle113:WidgetBundle {
    var body:some Widget {TartoryChargingWidget113()}
}
struct TartoryChargingWidget113:Widget {
    private func value(_ n:Double?,_ digits:Int=1)->String {
        guard let n,n.isFinite else{return "—"}
        return n.formatted(.number.precision(.fractionLength(digits)))
    }
    var body:some WidgetConfiguration {
        ActivityConfiguration(for:ChargingActivity113.self){context in
            VStack(alignment:.trailing,spacing:12){
                HStack{
                    Image(systemName:context.state.ended ? "checkmark.circle.fill":"bolt.fill").foregroundStyle(.yellow)
                    Text(context.state.ended ? "انتهت جلسة الشحن":"الترتوري · جلسة شحنك").font(.headline)
                    Spacer()
                    Text(value(context.state.soc,0)+"%").font(.title2.bold()).monospacedDigit()
                }
                HStack{
                    metric("المبلغ د.أ",value(context.state.amount,3))
                    Spacer();metric("الطاقة kWh",value(context.state.energy,2))
                    Spacer();metric("القدرة kW",value(context.state.power))
                }
                HStack{
                    Text(context.attributes.chargerName+" · #"+context.attributes.sessionID).lineLimit(1)
                    Spacer()
                    if context.isStale {Text("قراءة قديمة · افتح التطبيق").foregroundStyle(.orange)}
                    else{Text(context.state.updatedAt,style:.time).monospacedDigit()}
                }.font(.caption2)
            }.padding(16).foregroundStyle(.white)
             .activityBackgroundTint(Color(red:0.07,green:0.11,blue:0.13))
             .activitySystemActionForegroundColor(.white)
             .environment(\.layoutDirection,.rightToLeft)
        }dynamicIsland:{context in
            DynamicIsland{
                DynamicIslandExpandedRegion(.leading){Label("الترتوري",systemImage:"bolt.fill").foregroundStyle(.yellow)}
                DynamicIslandExpandedRegion(.trailing){Text(value(context.state.soc,0)+"%").monospacedDigit()}
                DynamicIslandExpandedRegion(.bottom){
                    HStack{Text(value(context.state.energy,2)+" kWh");Spacer();Text(value(context.state.amount,3)+" د.أ")}.font(.subheadline).monospacedDigit()
                }
            }compactLeading:{Image(systemName:"bolt.fill").foregroundStyle(.yellow)}
             compactTrailing:{Text(value(context.state.soc,0)+"%").font(.caption).monospacedDigit()}
             minimal:{Image(systemName:"bolt.fill").foregroundStyle(.yellow)}
             .keylineTint(.yellow)
        }
    }
    private func metric(_ title:String,_ text:String)->some View{
        VStack(alignment:.trailing,spacing:4){Text(title).font(.caption2).foregroundStyle(.gray);Text(text).font(.headline).monospacedDigit()}
    }
}
