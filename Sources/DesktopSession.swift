import AppKit
import SwiftUI
import CoreGraphics

@MainActor final class DesktopSession: ObservableObject {
    @Published private(set) var active=false
    @Published var notice=""
    private var flag: CaptureFlag?
    private var session=UUID()
    private var previous: UInt32?
    private var assigned: [Int:DesktopAction]=[:], held:[Int:DesktopAction]=[:]
    private var counts:[Int:Int]=[:], mouseCounts:[DesktopKind:Int]=[:]
    private var token:NSObjectProtocol?
    private let source=CGEventSource(stateID:.privateState)
    private let modifiers:[(Int,Int,CGEventFlags)]=[(1,59,.maskControl),(2,58,.maskAlternate),(4,56,.maskShift),(8,55,.maskCommand)]
    func start(_ mapping:[Int:DesktopAction]) {
        stop()
        guard !mapping.isEmpty, DeviceMode.detect() == .white else {notice="请选择含 Mac 键鼠动作的预设，并切回白灯。"; return}
        if !CGPreflightPostEventAccess() {
            _=CGRequestPostEventAccess()
            guard CGPreflightPostEventAccess() else {notice="在系统设置的「隐私与安全性 → 辅助功能」允许黑武士配置台，然后重新打开应用。";return}
        }
        let run=CaptureFlag(), generation=UUID()
        flag=run;session=generation;assigned=mapping;previous=nil;active=true; notice="Mac 键鼠映射已启用。"
        token=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in
            Task { @MainActor in self?.releaseAll() }
        }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var failure=""
            do {
                let pad=try USBReports(mode:1,recording:true)
                while run.active {
                    guard let b=try pad.read(ms:200),b.count==4 else{continue}
                    let mask=b.enumerated().reduce(UInt32(0)){$0 | UInt32($1.element) << ($1.offset*8)}
                    DispatchQueue.main.async{[weak self] in if self?.session==generation {self?.consume(mask)}}
                }
            } catch {failure=error.localizedDescription}
            let detail=failure
            DispatchQueue.main.async { [weak self] in
                guard let self,self.session==generation else{return}
                self.stop();if !detail.isEmpty {self.notice=detail}
            }
        }
    }
    func stop() {
        session=UUID();flag?.stop();flag=nil;releaseAll()
        if let token {NSWorkspace.shared.notificationCenter.removeObserver(token);self.token=nil}
        assigned=[:];previous=nil;active=false;notice=""
    }
    private func consume(_ mask:UInt32) {
        let old=previous;previous=mask
        guard let old,active else{return}
        if mask & (1<<6) != 0 && mask & ((1<<4)|(1<<5)|(1<<7)|(1<<8)) != 0 {
            stop();notice="检测到板载预设切换，Mac 键鼠映射已停止。";return
        }
        guard !NSApp.isActive else{releaseAll();return}
        for (id,action) in assigned where ((old^mask) & (1<<id)) != 0 {
            if mask & (1<<id) != 0 {
                held[id]=action;emit(action,down:true)
            } else if let prior=held.removeValue(forKey:id) {emit(prior,down:false)}
        }
    }
    private func releaseAll() {
        let values=Array(held.values);held.removeAll()
        for a in values {emit(a,down:false)}
    }
    private func flags()->CGEventFlags {
        modifiers.reduce(into:CGEventFlags()){ value,item in if counts[item.1,default:0]>0 {value.insert(item.2)} }
    }
    private func key(_ code:Int,_ down:Bool) {
        let before=counts[code,default:0],after=down ? before+1:max(0,before-1)
        counts[code]=after
        guard (before==0) != (after==0),let e=CGEvent(keyboardEventSource:source,virtualKey:CGKeyCode(code),keyDown:down) else{return}
        e.flags=flags();e.post(tap:.cghidEventTap)
    }
    private func emit(_ action:DesktopAction,down:Bool) {
        if action.kind == .key {
            let mods=modifiers.filter{action.modifiers & $0.0 != 0}
            if down {for m in mods {key(m.1,true)};key(action.code,true)}
            else {key(action.code,false);for m in mods.reversed(){key(m.1,false)}}
            return
        }
        if action.kind == .scrollUp || action.kind == .scrollDown {
            if down {CGEvent(scrollWheelEvent2Source:source,units:.line,wheelCount:1,wheel1:action.kind == .scrollUp ? 1:-1,wheel2:0,wheel3:0)?.post(tap:.cghidEventTap)}
            return
        }
        let before=mouseCounts[action.kind,default:0],after=down ? before+1:max(0,before-1)
        mouseCounts[action.kind]=after
        guard (before==0) != (after==0),let point=CGEvent(source:nil)?.location else{return}
        let type:CGEventType,button:CGMouseButton
        switch action.kind {
        case .left:type=down ? .leftMouseDown:.leftMouseUp;button = .left
        case .right:type=down ? .rightMouseDown:.rightMouseUp;button = .right
        default:type=down ? .otherMouseDown:.otherMouseUp;button = .center
        }
        CGEvent(mouseEventSource:source,mouseType:type,mouseCursorPosition:point,mouseButton:button)?.post(tap:.cghidEventTap)
    }
}
