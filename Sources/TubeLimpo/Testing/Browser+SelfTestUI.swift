#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ecrãs: chama os de cada tema.
extension Browser {
    func uiTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_HEALTH"] == "1" { healthSteps(i); return }
        if env["TL_TEST_TOOLS"] == "1" { toolSteps(i); return }
        if let what = env["TL_TEST_STATS"] { statsSteps(i, what); return }
        if env["TL_TEST_GROUPS"] == "1" { groupSteps(i); return }
        pageSteps(i, env)
        profileSteps(i, env)
        watchSteps(i, env)
        bigModeSteps(i, env)
        navigationSteps(i, env)
    }
}
#endif
