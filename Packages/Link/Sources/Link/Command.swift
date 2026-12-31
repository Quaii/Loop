import WhoopProtocol

/// Everything Loop can say to a band. Nothing here erases it, turns it off or updates it, and because
/// frames are only ever built from this list, such a command cannot be sent by mistake either.
/// Restarting keeps what the band has stored. It and the new name only go out when the person asks for them.
enum Command: UInt8, CaseIterable {
    case liveHeart = 3, version = 7, setClock = 10, getClock = 11, maverickBuzz = 19, stopHistory = 20, history = 22, historyStored = 23, battery = 26, restart = 29, range = 34,
         hello4 = 35, rawMotion = 63, setAlarm = 66, getAlarm = 67, runAlarm = 68, clearAlarm = 69, name = 76, rename = 77, buzz = 79, leaveFastSync = 97, stopBuzz = 122, traceWrist = 123, traceControl = 124, traceKeep = 125, traceLive = 139, rename5 = 140, hello5 = 145

    func frame(_ family: DeviceFamily, seq: UInt8, _ body: [UInt8]) -> [UInt8] {
        family == .whoop5 ? puffinCommandFrame(cmd: rawValue, seq: seq, payload: body) : frameFromPayload(body, type: 35, seq: seq, cmd: rawValue)
    }
}
