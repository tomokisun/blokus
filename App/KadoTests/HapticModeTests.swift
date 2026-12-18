import Foundation
import Testing

@testable import Kado

struct HapticModeTests {
  @Test func previousSwitchesKeepThePlayersChoice() throws {
    let reader = JSONDecoder()
    for enabled in [false, true] {
      let json = Data(#"{"speed":"fast","hints":false,"haptics":\#(enabled)}"#.utf8)
      let legacy = try reader.decode(Preferences.self, from: json)
      #expect(legacy.haptics == (enabled ? .full : .off))
      #expect(!legacy.hints && legacy.speed == .fast)
    }
    #expect(Preferences().haptics == .full)
  }

  @Test(arguments: HapticMode.allCases)
  func savingAnyPresetKeepsItsExactIntensity(_ choice: HapticMode) throws {
    let prefs = Preferences(haptics: choice)
    let data = try JSONEncoder().encode(prefs)
    #expect(try JSONDecoder().decode(Preferences.self, from: data) == prefs)
    #expect(HapticMode.full.gain > HapticMode.subtle.gain)
    #expect(HapticMode.subtle.gain > HapticMode.off.gain)
    #expect(HapticMode.off.gain == 0)
  }
}
