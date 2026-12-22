import Foundation
import Darwin
import DiskArbitration
import IOKit

/// 传统 Apple USB 大容量存储 iPod 在 DiskArbitration 中的硬件校验结果
public struct ClassicIPodDiskInfo: Sendable {
    public let bsdName: String
    public let wholeBSDName: String
    public let isWhole: Bool
    public let isLeaf: Bool
    public let isMountable: Bool
    public let volumeURL: URL?
    public let usbProductId: Int
    public let usbSerial: String

    public var deviceKey: String {
        let trimmed = usbSerial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed.uppercased()
        }
        return "pid-\(usbProductId)"
    }
}

/// 基于 macOS 原生 DiskArbitration + IOKit 的传统 iPod 无感静默挂载与防卸载拦截管理器。
///
/// 核心职责：
/// 1. 硬件级校验（严格限定 USB VID 0x05ac + 传统大容量存储 iPod PID），绝不触碰 Mac 内置盘或其它外置磁盘。
/// 2. 拦截系统对传统 iPod 的普通可见挂载，改以 `nobrowse` (`MNT_DONTBROWSE`) 后台静默挂载到标准路径，桌面与访达不弹磁盘图标。
/// 3. 通过 `UnmountApproval` / `EjectApproval` 拦截 `AMPDevicesAgent` 在未开启「启用磁盘用途」时的自动卸载与弹出。
/// 4. 当 iPod 块设备已被系统先前弹出（仅剩 USB 连接）时，自动调用 `ipodtune-gpod usb-remount` 触发 IOKit `USBDeviceReEnumerate` 唤醒并接管。
/// 5. 在用户点击「安全断开」或 App 退出时自动放行并安全卸载静默挂载卷。
public final class IPodDiskArbitrationManager: @unchecked Sendable {
    public static let shared = IPodDiskArbitrationManager()

    private static let appleVendorID = 0x05ac

    private let queue = DispatchQueue(label: "com.antigravity.iPodTune.diskArb")
    private var session: DASession?
    private var isStarted = false
    private var isShuttingDown = false

    // 状态集合（全部仅在 `queue` 上访问）
    private var pendingStandardMountBSDNames = Set<String>()
    private var managedSilentBSDNames = Set<String>()
    private var mountedURLByBSDName: [String: URL] = [:]

    private var manuallyDisconnectedKeys = Set<String>()
    private var allowingTeardownWholeBSDs = Set<String>()

    // 自动唤醒冷却记录：deviceKey -> (最近唤醒时间, 本次插线周期内自动尝试次数)
    private var wakeAttempts: [String: (lastTime: Date, count: Int)] = [:]

    // 外部回调（挂载路径变化或静默挂载完成时通知 UI 立即刷新）
    private var mountStateChangedHandler: (@Sendable () -> Void)?

    public init() {}

    public func setOnMountStateChanged(_ handler: (@Sendable () -> Void)?) {
        queue.async {
            self.mountStateChangedHandler = handler
        }
    }

    /// 启动常驻 DiskArbitration 会话与回调
    public func start() {
        queue.sync {
            guard !isStarted else { return }
            guard let daSession = DASessionCreate(kCFAllocatorDefault) else { return }
            self.session = daSession
            self.isStarted = true
            self.isShuttingDown = false

            let ctx = Unmanaged.passUnretained(self).toOpaque()
            DARegisterDiskMountApprovalCallback(daSession, nil, daMountApprovalCallback, ctx)
            DARegisterDiskUnmountApprovalCallback(daSession, nil, daUnmountApprovalCallback, ctx)
            DARegisterDiskEjectApprovalCallback(daSession, nil, daEjectApprovalCallback, ctx)
            DARegisterDiskAppearedCallback(daSession, nil, daDiskAppearedCallback, ctx)
            let watchKeys = [kDADiskDescriptionVolumePathKey] as CFArray
            DARegisterDiskDescriptionChangedCallback(
                daSession,
                nil,
                watchKeys,
                daDiskDescriptionChangedCallback,
                ctx
            )
            DASessionSetDispatchQueue(daSession, queue)

            // 若存在旧版遗留的 nobrowse 挂载卷，异步自动升级为标准健康挂载，消除 AMPDevicesAgent 故障恢复弹窗
            queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.upgradeLegacyNoBrowseMountsOnQueue()
            }
        }
    }

    public func stop() {
        queue.sync {
            guard isStarted, let daSession = session else { return }
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            DAUnregisterCallback(daSession, unsafeBitCast(daMountApprovalCallback as DADiskMountApprovalCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(daSession, unsafeBitCast(daUnmountApprovalCallback as DADiskUnmountApprovalCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(daSession, unsafeBitCast(daEjectApprovalCallback as DADiskEjectApprovalCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(daSession, unsafeBitCast(daDiskAppearedCallback as DADiskAppearedCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(daSession, unsafeBitCast(daDiskDescriptionChangedCallback as DADiskDescriptionChangedCallback, to: UnsafeMutableRawPointer.self), ctx)
            DASessionSetDispatchQueue(daSession, nil)
            session = nil
            isStarted = false
        }
    }

    // MARK: - 手动断开状态管理

    public func markManuallyDisconnected(deviceKey: String) {
        let key = deviceKey.uppercased()
        guard !key.isEmpty else { return }
        queue.sync {
            _ = manuallyDisconnectedKeys.insert(key)
        }
    }

    public func clearManuallyDisconnected(deviceKey: String) {
        let key = deviceKey.uppercased()
        guard !key.isEmpty else { return }
        queue.sync {
            manuallyDisconnectedKeys.remove(key)
            wakeAttempts.removeValue(forKey: key)
        }
    }

    public func isManuallyDisconnected(key: String) -> Bool {
        let norm = key.uppercased()
        return queue.sync {
            manuallyDisconnectedKeys.contains(norm)
        }
    }

    /// 当物理 USB 设备拔出后，自动清理其手动断开记录与冷却计数，下次插线立即恢复无感直连
    public func pruneRemovedUSBDevices(activeKeys: Set<String>) {
        let normalized = Set(activeKeys.map { $0.uppercased() })
        queue.sync {
            manuallyDisconnectedKeys = manuallyDisconnectedKeys.intersection(normalized)
            for key in Array(wakeAttempts.keys) where !normalized.contains(key) {
                wakeAttempts.removeValue(forKey: key)
            }
        }
    }

    public func currentMountedIPodURLs() -> [URL] {
        queue.sync {
            Array(mountedURLByBSDName.values)
        }
    }

    /// 配置 macOS `AMPDeviceDiscoveryAgent` 与 `AMPDevicesAgent` 偏好，阻止插入 iPod 时自动弹出访达管理页
    public func applyFinderAutoPopupSuppression(enabled: Bool) {
        let discoveryDomain = "com.apple.AMPDeviceDiscoveryAgent" as CFString
        let revealKey = "reveal-devices" as CFString
        let devicesDomain = "com.apple.AMPDevicesAgent" as CFString
        let autoSyncKey = "dontAutomaticallySyncIPods" as CFString

        let currentReveal = CFPreferencesCopyAppValue(revealKey, discoveryDomain)
        let currentBool: Bool? = (currentReveal as? NSNumber)?.boolValue

        var didChangeReveal = false
        if enabled {
            if currentBool != false {
                CFPreferencesSetAppValue(revealKey, kCFBooleanFalse, discoveryDomain)
                CFPreferencesAppSynchronize(discoveryDomain)
                didChangeReveal = true
            }
            let currentSync = (CFPreferencesCopyAppValue(autoSyncKey, devicesDomain) as? NSNumber)?.boolValue
            if currentSync != true {
                CFPreferencesSetAppValue(autoSyncKey, kCFBooleanTrue, devicesDomain)
                CFPreferencesAppSynchronize(devicesDomain)
            }
        } else {
            if currentReveal != nil {
                CFPreferencesSetAppValue(revealKey, nil, discoveryDomain)
                CFPreferencesAppSynchronize(discoveryDomain)
                didChangeReveal = true
            }
        }

        // 仅当 reveal-devices 值实际发生变化时，轻重启 AMPDeviceDiscoveryAgent 使其立即加载新配置
        if didChangeReveal {
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
                proc.arguments = ["AMPDeviceDiscoveryAgent"]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                try? proc.run()
                proc.waitUntilExit()
            }
        }
    }

    // MARK: - 主动扫描与无感唤醒

    /// 确保在线的传统 USB iPod 完成标准健康挂载；若块设备已被系统先前弹出，自动触发内核级 USB 重枚举唤醒。
    public func ensureMounted(
        usbDevices: [USBIPodPresence],
        helperURL: URL?,
        forceReconnectKey: String? = nil
    ) async {
        start()

        if let forceKey = forceReconnectKey {
            clearManuallyDisconnected(deviceKey: forceKey)
        }

        let classicDevices = usbDevices.filter { $0.supportsMassStorageSync }
        guard !classicDevices.isEmpty else { return }

        // 第一步：扫描 IOKit 当前是否已存在传统 iPod 的可挂载 IOMedia 分区
        let existingPartitions = discoverClassicIPodPartitions()
        var triggeredDirectMount = false

        for info in existingPartitions where info.isMountable && !info.isWhole {
            if isManuallyDisconnected(key: info.deviceKey) { continue }
            if let existingURL = info.volumeURL {
                if Self.isPathNoBrowse(existingURL.path) {
                    // 升级遗留 nobrowse 挂载为标准健康挂载
                    triggeredDirectMount = true
                    queue.async {
                        self.remountLegacyNoBrowseAsStandardOnQueue(info: info)
                    }
                } else {
                    queue.sync {
                        mountedURLByBSDName[info.bsdName] = existingURL
                    }
                }
            } else {
                triggeredDirectMount = true
                queue.async {
                    self.performStandardMountOnQueue(bsdName: info.bsdName)
                }
            }
        }

        if triggeredDirectMount {
            await waitForMountCompletion(timeoutSeconds: 3.5)
        }

        // 第二步：检查是否仍有未发现任何 IOMedia 块设备的在线传统 iPod（说明已被系统先前 Eject）
        let refreshedPartitions = discoverClassicIPodPartitions()
        let activePartitionKeys = Set(refreshedPartitions.map(\.deviceKey))
        let activePartitionPIDs = Set(refreshedPartitions.map(\.usbProductId))

        var didTriggerUSBWake = false
        for usb in classicDevices {
            let key = usb.uniqueDeviceKey
            if isManuallyDisconnected(key: key) { continue }

            let hasPartition = activePartitionKeys.contains(key) || activePartitionPIDs.contains(usb.usbProductId)
            if hasPartition { continue }

            let isForced = (forceReconnectKey?.uppercased() == key.uppercased())
            guard shouldAttemptAutoWake(deviceKey: key, forced: isForced) else { continue }
            guard let helperURL else { continue }

            recordWakeAttempt(deviceKey: key)
            let ok = await runUSBRemountHelper(helperURL: helperURL, productId: usb.usbProductId)
            if ok {
                didTriggerUSBWake = true
            }
        }

        if didTriggerUSBWake {
            await waitForMountCompletion(timeoutSeconds: 5.5)
        }
    }

    /// 安全断开 iPod（卸载并弹出整盘，使 iPod 屏幕恢复可操作状态，并暂停自动重连直至拔插数据线或点击重新连接）
    public func disconnectIPod(mountURL: URL?, deviceKey: String) async throws {
        start()
        let normKey = deviceKey.uppercased()
        queue.sync {
            _ = manuallyDisconnectedKeys.insert(normKey)
        }

        let targetInfo: ClassicIPodDiskInfo? = {
            if let mountURL {
                if let info = inspectDiskAtVolumeURL(mountURL) {
                    return info
                }
            }
            return discoverClassicIPodPartitions().first {
                $0.deviceKey == normKey && !$0.isWhole && $0.volumeURL != nil
            } ?? discoverClassicIPodPartitions().first {
                $0.deviceKey == normKey
            }
        }()

        guard let info = targetInfo else {
            notifyMountStateChanged()
            return
        }

        queue.sync {
            _ = allowingTeardownWholeBSDs.insert(info.wholeBSDName)
        }
        defer {
            queue.sync {
                allowingTeardownWholeBSDs.remove(info.wholeBSDName)
                managedSilentBSDNames.remove(info.bsdName)
                mountedURLByBSDName.removeValue(forKey: info.bsdName)
            }
            notifyMountStateChanged()
        }

        try await unmountAndEject(bsdName: info.bsdName, wholeBSDName: info.wholeBSDName)
    }

    /// App 退出时清理所有由 iPodTune 静默挂载 (`nobrowse`) 的隐藏卷，不影响用户自己在访达开启磁盘用途的普通可见卷
    public func cleanupSilentMountsOnTermination() {
        let bsdNamesToUnmount: [String] = queue.sync {
            isShuttingDown = true
            return Array(managedSilentBSDNames)
        }
        guard !bsdNamesToUnmount.isEmpty else { return }

        guard let daSession = queue.sync(execute: { self.session }) ?? DASessionCreate(kCFAllocatorDefault) else {
            return
        }

        let group = DispatchGroup()
        for bsd in bsdNamesToUnmount {
            guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, daSession, bsd) else { continue }
            if let desc = DADiskCopyDescription(disk) as? [String: Any],
               let volURL = desc[kDADiskDescriptionVolumePathKey as String] as? URL,
               Self.isPathNoBrowse(volURL.path) {
                group.enter()
                let ctx = Unmanaged.passRetained(UnmountWaitContext(group: group)).toOpaque()
                DADiskUnmount(disk, DADiskUnmountOptions(kDADiskUnmountOptionDefault), daTerminationUnmountCallback, ctx)
            }
        }
        _ = group.wait(timeout: .now() + 1.5)
    }

    // MARK: - 硬件级 IOKit 校验（严格限定 0x05ac 传统 iPod）

    public func inspectClassicIPodDisk(_ disk: DADisk) -> ClassicIPodDiskInfo? {
        let media = DADiskCopyIOMedia(disk)
        guard media != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(media) }

        guard let usbIdentity = findAppleClassicIPodAncestor(for: media) else {
            return nil
        }

        guard let desc = DADiskCopyDescription(disk) as? [String: Any] else {
            return nil
        }

        let bsdName = (desc[kDADiskDescriptionMediaBSDNameKey as String] as? String)
            ?? (DADiskGetBSDName(disk).map { String(cString: $0) } ?? "")
        guard !bsdName.isEmpty else { return nil }

        let isWhole = (desc[kDADiskDescriptionMediaWholeKey as String] as? Bool) ?? false
        let isLeaf = (desc[kDADiskDescriptionMediaLeafKey as String] as? Bool) ?? false
        let isMountable = (desc[kDADiskDescriptionVolumeMountableKey as String] as? Bool) ?? false
        let volumeURL = desc[kDADiskDescriptionVolumePathKey as String] as? URL

        var wholeBSD = bsdName
        if !isWhole, let wholeDisk = DADiskCopyWholeDisk(disk),
           let wholeNamePtr = DADiskGetBSDName(wholeDisk) {
            wholeBSD = String(cString: wholeNamePtr)
        }

        return ClassicIPodDiskInfo(
            bsdName: bsdName,
            wholeBSDName: wholeBSD,
            isWhole: isWhole,
            isLeaf: isLeaf,
            isMountable: isMountable,
            volumeURL: volumeURL,
            usbProductId: usbIdentity.productId,
            usbSerial: usbIdentity.usbSerial
        )
    }

    private func findAppleClassicIPodAncestor(for entry: io_registry_entry_t) -> (productId: Int, usbSerial: String)? {
        var current: io_registry_entry_t = entry
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }

        for _ in 0..<32 {
            if let vid = readIntProperty(entry: current, key: "idVendor"),
               let pid = readIntProperty(entry: current, key: "idProduct") {
                if vid == Self.appleVendorID && USBIPodPresence.isClassicMassStoragePID(pid) {
                    let serial = readStringProperty(entry: current, key: "USB Serial Number")
                        ?? readStringProperty(entry: current, key: "kUSBSerialNumberString")
                        ?? ""
                    return (pid, serial)
                }
                // 一旦遇到非 Apple 传统 iPod 的 USB 设备节点即可立即终止回溯
                return nil
            }

            var parent: io_registry_entry_t = IO_OBJECT_NULL
            let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            if kr != KERN_SUCCESS || parent == IO_OBJECT_NULL {
                break
            }
            IOObjectRelease(current)
            current = parent
        }
        return nil
    }

    private func readIntProperty(entry: io_registry_entry_t, key: String) -> Int? {
        guard let cfVal = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        if let num = cfVal as? NSNumber {
            return num.intValue
        }
        return nil
    }

    private func readStringProperty(entry: io_registry_entry_t, key: String) -> String? {
        guard let cfVal = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return cfVal as? String
    }

    private func discoverClassicIPodPartitions() -> [ClassicIPodDiskInfo] {
        guard let daSession = queue.sync(execute: { self.session }) ?? DASessionCreate(kCFAllocatorDefault) else {
            return []
        }

        var iter: io_iterator_t = IO_OBJECT_NULL
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMedia"), &iter)
        guard kr == KERN_SUCCESS, iter != IO_OBJECT_NULL else { return [] }
        defer { IOObjectRelease(iter) }

        var results: [ClassicIPodDiskInfo] = []
        while true {
            let service = IOIteratorNext(iter)
            if service == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(service) }

            if let disk = DADiskCreateFromIOMedia(kCFAllocatorDefault, daSession, service),
               let info = inspectClassicIPodDisk(disk) {
                results.append(info)
            }
        }
        return results
    }

    private func inspectDiskAtVolumeURL(_ url: URL) -> ClassicIPodDiskInfo? {
        guard let daSession = queue.sync(execute: { self.session }) ?? DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, daSession, url as CFURL) else {
            return nil
        }
        return inspectClassicIPodDisk(disk)
    }

    // MARK: - DiskArbitration 内部回调处理（运行于 `queue`）

    fileprivate func handleMountApproval(disk: DADisk) -> Unmanaged<DADissenter>? {
        guard let info = inspectClassicIPodDisk(disk) else { return nil }
        guard info.isMountable && !info.isWhole else { return nil }

        // 仅在用户主动点击「安全断开」后阻止自动重挂；正常接入直接放行系统标准健康挂载
        if manuallyDisconnectedKeys.contains(info.deviceKey) {
            let d = DADissenterCreate(kCFAllocatorDefault, DAReturn(kDAReturnNotPermitted), "Disconnected by user" as CFString)
            return Unmanaged.passRetained(d)
        }

        return nil
    }

    fileprivate func handleUnmountOrEjectApproval(disk: DADisk) -> Unmanaged<DADissenter>? {
        guard let info = inspectClassicIPodDisk(disk) else { return nil }
        if isShuttingDown { return nil }
        if allowingTeardownWholeBSDs.contains(info.wholeBSDName) || manuallyDisconnectedKeys.contains(info.deviceKey) {
            return nil
        }

        let d = DADissenterCreate(kCFAllocatorDefault, DAReturn(kDAReturnBusy), "iPodTune 正在免磁盘模式直连管理此 iPod" as CFString)
        return Unmanaged.passRetained(d)
    }

    fileprivate func handleDiskAppeared(disk: DADisk) {
        guard let info = inspectClassicIPodDisk(disk) else { return }
        guard info.isMountable && !info.isWhole else { return }

        if let url = info.volumeURL {
            if Self.isPathNoBrowse(url.path) {
                remountLegacyNoBrowseAsStandardOnQueue(info: info)
            } else {
                mountedURLByBSDName[info.bsdName] = url
                notifyMountStateChanged()
            }
        } else if !manuallyDisconnectedKeys.contains(info.deviceKey),
                  !pendingStandardMountBSDNames.contains(info.bsdName) {
            pendingStandardMountBSDNames.insert(info.bsdName)
            let bsd = info.bsdName
            queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.performStandardMountOnQueue(bsdName: bsd)
            }
        }
    }

    fileprivate func handleDiskDescriptionChanged(disk: DADisk) {
        guard let info = inspectClassicIPodDisk(disk) else { return }
        guard !info.isWhole else { return }

        if let url = info.volumeURL {
            let changed = mountedURLByBSDName[info.bsdName] != url
            mountedURLByBSDName[info.bsdName] = url
            if Self.isPathNoBrowse(url.path) {
                managedSilentBSDNames.insert(info.bsdName)
            } else {
                managedSilentBSDNames.remove(info.bsdName)
            }
            if changed {
                notifyMountStateChanged()
            }
        } else if mountedURLByBSDName.removeValue(forKey: info.bsdName) != nil {
            managedSilentBSDNames.remove(info.bsdName)
            notifyMountStateChanged()
        }
    }

    private func upgradeLegacyNoBrowseMountsOnQueue() {
        guard let daSession = session, !isShuttingDown else { return }
        var iter: io_iterator_t = IO_OBJECT_NULL
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMedia"), &iter)
        guard kr == KERN_SUCCESS, iter != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(iter) }

        while true {
            let service = IOIteratorNext(iter)
            if service == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(service) }
            if let disk = DADiskCreateFromIOMedia(kCFAllocatorDefault, daSession, service),
               let info = inspectClassicIPodDisk(disk),
               info.isMountable, !info.isWhole,
               let volURL = info.volumeURL,
               Self.isPathNoBrowse(volURL.path) {
                remountLegacyNoBrowseAsStandardOnQueue(info: info)
            }
        }
    }

    private func remountLegacyNoBrowseAsStandardOnQueue(info: ClassicIPodDiskInfo) {
        guard let daSession = session, !isShuttingDown else { return }
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, daSession, info.bsdName) else { return }
        guard !pendingStandardMountBSDNames.contains(info.bsdName) else { return }
        pendingStandardMountBSDNames.insert(info.bsdName)
        allowingTeardownWholeBSDs.insert(info.wholeBSDName)

        let ctx = Unmanaged.passRetained(LegacyRemountContext(
            manager: self,
            bsdName: info.bsdName,
            wholeBSDName: info.wholeBSDName
        )).toOpaque()
        DADiskUnmount(disk, DADiskUnmountOptions(kDADiskUnmountOptionDefault), daLegacyUnmountDoneCallback, ctx)
    }

    fileprivate func handleLegacyUnmountFinished(bsdName: String, wholeBSDName: String) {
        allowingTeardownWholeBSDs.remove(wholeBSDName)
        managedSilentBSDNames.remove(bsdName)
        queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.performStandardMountOnQueue(bsdName: bsdName)
        }
    }

    private func performStandardMountOnQueue(bsdName: String) {
        guard let daSession = session, !isShuttingDown else { return }
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, daSession, bsdName) else {
            pendingStandardMountBSDNames.remove(bsdName)
            return
        }

        if let info = inspectClassicIPodDisk(disk) {
            if manuallyDisconnectedKeys.contains(info.deviceKey) {
                pendingStandardMountBSDNames.remove(bsdName)
                return
            }
            if let existingURL = info.volumeURL, !Self.isPathNoBrowse(existingURL.path) {
                pendingStandardMountBSDNames.remove(bsdName)
                mountedURLByBSDName[bsdName] = existingURL
                notifyMountStateChanged()
                return
            }
        }

        let ctx = Unmanaged.passRetained(FallbackMountContext(manager: self, bsdName: bsdName)).toOpaque()
        DADiskMount(disk, nil, DADiskMountOptions(kDADiskMountOptionDefault), daStandardMountDoneCallback, ctx)
    }

    fileprivate func handleStandardMountFinished(disk: DADisk, bsdName: String) {
        pendingStandardMountBSDNames.remove(bsdName)
        managedSilentBSDNames.remove(bsdName)
        if let desc = DADiskCopyDescription(disk) as? [String: Any],
           let volURL = desc[kDADiskDescriptionVolumePathKey as String] as? URL {
            mountedURLByBSDName[bsdName] = volURL
        }
        notifyMountStateChanged()
    }

    private func notifyMountStateChanged() {
        let handler = mountStateChangedHandler
        if let handler {
            DispatchQueue.global(qos: .userInitiated).async {
                handler()
            }
        }
    }

    // MARK: - 唤醒冷却与辅助工具调用

    private func shouldAttemptAutoWake(deviceKey: String, forced: Bool) -> Bool {
        if forced { return true }
        let norm = deviceKey.uppercased()
        return queue.sync {
            guard let record = wakeAttempts[norm] else { return true }
            if record.count >= 2 { return false }
            return Date().timeIntervalSince(record.lastTime) >= 8.0
        }
    }

    private func recordWakeAttempt(deviceKey: String) {
        let norm = deviceKey.uppercased()
        queue.sync {
            let prevCount = wakeAttempts[norm]?.count ?? 0
            wakeAttempts[norm] = (Date(), prevCount + 1)
        }
    }

    private func waitForMountCompletion(timeoutSeconds: Double) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            let partitions = discoverClassicIPodPartitions()
            let hasMounted = partitions.contains { !$0.isWhole && $0.volumeURL != nil }
            if hasMounted {
                // 再给文件系统 180ms 稳定落盘
                try? await Task.sleep(nanoseconds: 180_000_000)
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private func runUSBRemountHelper(helperURL: URL, productId: Int) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = helperURL
                proc.arguments = ["usb-remount", "--pid", "\(productId)"]
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func unmountAndEject(bsdName: String, wholeBSDName: String) async throws {
        guard let daSession = queue.sync(execute: { self.session }) else { return }

        // 1. 先卸载数据分区（若当前已挂载）
        if let partDisk = DADiskCreateFromBSDName(kCFAllocatorDefault, daSession, bsdName),
           let desc = DADiskCopyDescription(partDisk) as? [String: Any],
           desc[kDADiskDescriptionVolumePathKey as String] != nil {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let ctx = Unmanaged.passRetained(AsyncDAContext(continuation: continuation)).toOpaque()
                DADiskUnmount(partDisk, DADiskUnmountOptions(kDADiskUnmountOptionDefault), daAsyncOperationCallback, ctx)
            }
        }

        // 2. 再安全推出整盘，使 iPod 屏幕解除连接状态
        if let wholeDisk = DADiskCreateFromBSDName(kCFAllocatorDefault, daSession, wholeBSDName) {
            try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let ctx = Unmanaged.passRetained(AsyncDAContext(continuation: continuation)).toOpaque()
                DADiskEject(wholeDisk, DADiskEjectOptions(kDADiskEjectOptionDefault), daAsyncOperationCallback, ctx)
            }
        }
    }

    public static func isPathNoBrowse(_ path: String) -> Bool {
        var st = statfs()
        guard statfs(path, &st) == 0 else { return false }
        return (st.f_flags & UInt32(MNT_DONTBROWSE)) != 0
    }
}

// MARK: - C 回调函数与桥接上下文

private final class LegacyRemountContext {
    let manager: IPodDiskArbitrationManager
    let bsdName: String
    let wholeBSDName: String
    init(manager: IPodDiskArbitrationManager, bsdName: String, wholeBSDName: String) {
        self.manager = manager
        self.bsdName = bsdName
        self.wholeBSDName = wholeBSDName
    }
}

private final class FallbackMountContext {
    let manager: IPodDiskArbitrationManager
    let bsdName: String
    init(manager: IPodDiskArbitrationManager, bsdName: String) {
        self.manager = manager
        self.bsdName = bsdName
    }
}

private final class AsyncDAContext {
    let continuation: CheckedContinuation<Void, Error>
    init(continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }
}

private final class UnmountWaitContext {
    let group: DispatchGroup
    init(group: DispatchGroup) {
        self.group = group
    }
}

private func daMountApprovalCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) -> Unmanaged<DADissenter>? {
    guard let context else { return nil }
    let manager = Unmanaged<IPodDiskArbitrationManager>.fromOpaque(context).takeUnretainedValue()
    return manager.handleMountApproval(disk: disk)
}

private func daUnmountApprovalCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) -> Unmanaged<DADissenter>? {
    guard let context else { return nil }
    let manager = Unmanaged<IPodDiskArbitrationManager>.fromOpaque(context).takeUnretainedValue()
    return manager.handleUnmountOrEjectApproval(disk: disk)
}

private func daEjectApprovalCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) -> Unmanaged<DADissenter>? {
    guard let context else { return nil }
    let manager = Unmanaged<IPodDiskArbitrationManager>.fromOpaque(context).takeUnretainedValue()
    return manager.handleUnmountOrEjectApproval(disk: disk)
}

private func daDiskAppearedCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let manager = Unmanaged<IPodDiskArbitrationManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleDiskAppeared(disk: disk)
}

private func daDiskDescriptionChangedCallback(_ disk: DADisk, _ keys: CFArray, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let manager = Unmanaged<IPodDiskArbitrationManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleDiskDescriptionChanged(disk: disk)
}

private func daLegacyUnmountDoneCallback(_ disk: DADisk, _ dissenter: DADissenter?, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let box = Unmanaged<LegacyRemountContext>.fromOpaque(context).takeRetainedValue()
    box.manager.handleLegacyUnmountFinished(bsdName: box.bsdName, wholeBSDName: box.wholeBSDName)
}

private func daStandardMountDoneCallback(_ disk: DADisk, _ dissenter: DADissenter?, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let box = Unmanaged<FallbackMountContext>.fromOpaque(context).takeRetainedValue()
    box.manager.handleStandardMountFinished(disk: disk, bsdName: box.bsdName)
}

private func daAsyncOperationCallback(_ disk: DADisk, _ dissenter: DADissenter?, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let box = Unmanaged<AsyncDAContext>.fromOpaque(context).takeRetainedValue()
    if let dissenter {
        let msg = (DADissenterGetStatusString(dissenter) as String?) ?? "设备正忙，无法安全断开"
        box.continuation.resume(throwing: IPodSyncError.helperFailed(msg))
    } else {
        box.continuation.resume(returning: ())
    }
}

private func daTerminationUnmountCallback(_ disk: DADisk, _ dissenter: DADissenter?, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let box = Unmanaged<UnmountWaitContext>.fromOpaque(context).takeRetainedValue()
    box.group.leave()
}
