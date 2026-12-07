import SwiftUI

/// The words under the fuel correction in Settings › Truck: what the factor does, and
/// whether the fill-ups, under Recordings › Fill-ups, set it by themselves.
struct FillUpSettingsNote: View {
    @EnvironmentObject private var fillUps: FillUpStore

    var body: some View {
        Text(text)
    }

    private var text: String {
        let what = "The fuel correction multiplies the fuel worked out from airflow, so the trip figures match the pump."
        if fillUps.setsCorrection {
            return what + " Fill-ups, in Recordings › Fill-ups, set it by themselves while that is on, which it is now: a figure typed here is replaced at the next fill-up."
        }
        return what + " Fill-ups, in Recordings › Fill-ups, can set it by themselves; that is off now, so the figure typed here stays. If the pump took 5% more than a trip showed, enter 1.05."
    }
}
