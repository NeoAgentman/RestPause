import AppKit
import RestCore

extension AppDelegate {
    func runPauseChecks() {
        timer?.invalidate()
        let base = Date(timeIntervalSince1970: 40000)
        var time = base
        currentTime = { time }
        activitySnapshot = { (nil, nil) }
        inputIdle = { 0 }
        var failed = false
        func check(_ label: String, _ passed: Bool) {
            print("PAUSE \(label): \(passed ? "PASS" : "FAIL")")
            if !passed { failed = true }
        }
        func pauseOptions() -> [NSMenuItem] {
            item.menu?.items.first { $0.title == "暂停计时" }?.submenu?.items ?? []
        }
        func click(_ menuItem: NSMenuItem?) {
            guard let menuItem, let action = menuItem.action else { check("menu item exists", false); return }
            NSApp.sendAction(action, to: menuItem.target, from: menuItem)
        }
        func pause(_ minutes: Int) { click(pauseOptions().first { $0.title == "\(minutes) 分钟" }) }
        func resumeItem() -> NSMenuItem? { item.menu?.items.first { $0.title.hasPrefix("继续计时") } }
        func toggle() { if enabled { pause(15) } else { click(resumeItem()) } }
        func prepare(viewing: Bool = false, duration: TimeInterval = 3600) {
            hideWarning(); hideViewingReminder()
            enabled = true; pauseEnd = nil; resumedAt = nil; rebuildMenu(); inputIdle = { 0 }
            locked = false; displaysSleeping = false; warned = false
            session = Session(); session.workDuration = duration
            session.setViewingMode(viewing)
            time = base; tick()
            for second in 1...120 { time = base.addingTimeInterval(Double(second)); tick() }
        }
        // Use the real menu items and the production tick path.
        prepare()
        toggle()
        check("pause retains 120 seconds and shows paused status", !enabled && session.elapsed == 120 && item.button?.title == " 暂停")
        time = base.addingTimeInterval(130); tick()
        check("paused ticks do not count", session.elapsed == 120)
        toggle()
        check("resume retains 120 seconds without counting pause", enabled && session.elapsed == 120 && item.button?.title == " 58")
        time = base.addingTimeInterval(131); tick()
        check("next second continues from saved progress", session.elapsed == 121)
        for _ in 0..<3 { toggle(); toggle() }
        check("repeated toggles neither reset nor add time", session.elapsed == 121)

        prepare()
        toggle()
        time = base.addingTimeInterval(121); screenLocked()
        time = base.addingTimeInterval(800); displaysDidSleep(); tick()
        check("long pause and absence notifications retain progress", session.elapsed == 120)
        screenUnlocked(); displaysDidWake(); toggle()
        check("resume after long pause retains progress", session.elapsed == 120)
        time = base.addingTimeInterval(801); tick()
        check("long pause is excluded from resumed usage", session.elapsed == 121)

        prepare(viewing: true, duration: 120)
        snoozeViewingReminder()
        toggle()
        time = base.addingTimeInterval(900); tick(); toggle()
        check("viewing pause preserves mode and snooze", session.viewingMode && session.elapsed == 120 && session.secondsUntilReminder == 600 && viewingReminder == nil)
        time = base.addingTimeInterval(901); tick()
        check("viewing snooze continues counting after resume", session.elapsed == 121 && session.secondsUntilReminder == 599)

        prepare(duration: 180)
        check("warning is visible before pause", warning?.isVisible == true)
        toggle()
        check("pause hides warning", warning == nil)
        time = base.addingTimeInterval(140); toggle()
        check("resume restores pending one-minute warning", session.elapsed == 120 && warning?.isVisible == true)

        // Deliver a single click through the window, as when another app is active.
        func clickClose() {
            guard let panel = warning,
                  let button = panel.contentView?.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "关闭" }) else { return }
            let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return }
            NSApp.postEvent(up, atStart: true) // Ends the button's tracking loop.
            panel.sendEvent(down)
        }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func focusUnchanged() -> Bool {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            return !NSApp.isActive && NSApp.keyWindow == nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == foreground
        }
        prepare(duration: 180)
        let closing = warning
        check("showing warning keeps focus in the current app", closing?.isVisible == true && focusUnchanged())
        clickClose()
        check("one click closes warning", closing?.isVisible == false && warning == nil)
        check("closing keeps focus in the current app", focusUnchanged())
        check("closing leaves timing unchanged", enabled && session.elapsed == 120 && session.restEnd == nil && item.button?.title == " 1")
        time = base.addingTimeInterval(121); tick()
        check("closed warning stays hidden while counting", session.elapsed == 121 && warning == nil)
        toggle(); toggle(); tick()
        check("closed warning stays hidden after pause and resume", enabled && session.elapsed == 121 && warning == nil)
        toggleViewingMode(); toggleViewingMode()
        check("closed warning stays hidden after viewing mode toggles", !session.viewingMode && warning == nil)
        preview(); endRest(); tick()
        check("closed warning stays hidden after ending a preview", session.elapsed == 121 && warning == nil)
        for second in 122...179 { time = base.addingTimeInterval(Double(second)); tick() }
        check("break does not start early after closing", session.restEnd == nil && warning == nil)
        time = base.addingTimeInterval(180); tick()
        check("break starts on time after closing", session.restEnd == time.addingTimeInterval(session.restDuration) && !windows.isEmpty)
        time = base.addingTimeInterval(480); tick()
        check("break ends normally", session.restEnd == nil && session.elapsed == 0 && windows.isEmpty)
        for second in 481...601 { time = base.addingTimeInterval(Double(second)); tick() }
        check("next round shows warning again", session.elapsed == 120 && warning?.isVisible == true)

        prepare(viewing: true, duration: 120)
        toggle()
        check("pause hides due viewing reminder", viewingReminder == nil)
        time = base.addingTimeInterval(140); toggle()
        check("resume restores due viewing reminder", session.elapsed == 120 && viewingReminder?.isVisible == true)

        prepare()
        locked = true // Keep this deadline check from displaying a cover or playing music.
        session.beginRest(now: time, duration: 10)
        let end = session.restEnd
        toggle()
        check("pausing usage preserves an existing rest deadline", session.restEnd == end)
        time = base.addingTimeInterval(130); tick()
        check("existing rest completes while usage is paused", !enabled && session.restEnd == nil && session.elapsed == 0)

        prepare()
        check("menu offers 5, 10 and 15 minute pauses", pauseOptions().map(\.title) == ["5 分钟", "10 分钟", "15 分钟"])
        for minutes in [5, 10, 15] {
            prepare()
            let end = 120 + Double(minutes * 60)
            pause(minutes)
            check("\(minutes) minute pause shows when it ends", resumeItem()?.title.contains("自动继续") == true)
            time = base.addingTimeInterval(end - 1); tick()
            check("\(minutes) minute pause holds until its limit", !enabled && session.elapsed == 120)
            let stale = resumeItem()
            time = base.addingTimeInterval(end); tick()
            check("\(minutes) minute pause resumes on its own", enabled && session.elapsed == 120 && item.button?.title == " 58" && pauseOptions().count == 3)
            click(stale)
            check("resume item left open past the limit does not pause again", enabled)
            time = base.addingTimeInterval(end + 1); tick()
            check("counting continues after the \(minutes) minute pause", session.elapsed == 121)
        }

        prepare()
        pause(5)
        time = base.addingTimeInterval(180); click(resumeItem())
        time = base.addingTimeInterval(200); pause(10)
        time = base.addingTimeInterval(420); tick()
        check("resuming early cancels the old limit", !enabled)
        time = base.addingTimeInterval(800); tick()
        check("a new pause uses its own limit", enabled)

        prepare()
        pause(10)
        inputIdle = { time.timeIntervalSince(base) - 120 }
        time = base.addingTimeInterval(720); tick()
        check("inactivity during a pause keeps progress on automatic resume", enabled && session.elapsed == 120)
        for second in 721...1019 { time = base.addingTimeInterval(Double(second)); tick() }
        check("inactivity after resume counts from the resume", session.elapsed == 419)
        time = base.addingTimeInterval(1020); tick()
        check("a full break of inactivity after resume still resets", session.elapsed == 0 && !session.started)

        prepare()
        pause(5); screenLocked()
        time = base.addingTimeInterval(420); tick()
        check("limit reached while locked keeps progress", enabled && session.elapsed == 120)
        time = base.addingTimeInterval(430); screenUnlocked(); tick()
        time = base.addingTimeInterval(431); tick()
        check("counting continues after unlock", session.elapsed == 121)

        hideWarning(); hideViewingReminder()
        cleanup()
        exit(failed ? 1 : 0)
    }
}
