#if DEBUG
import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import AudioWaveform
import OpusBinding
import LegacyComponents
import DustEffect
import TelegramNotices
import ChatMessageItemView
import ChatMessageItemCommon
import WallpaperBackgroundNode

/// Seeds an isolated offline Telegram account and chat so the real `ChatControllerImpl`,
/// `ChatMessageItemView`, `ChatViewOnceMessageContextExtractedContentSource`, and
/// `VoiceEmberEffectView` run without logging into Telegram servers.
/// Includes an offline send/echo loopback and an interactive Fire Debug Menu.
enum VoiceEmberOfflineDemo {
    static var isActive: Bool = false
    static let demoInputActivities = Promise<[(PeerId, PeerInputActivity)]>([])
    static let selfPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(100_001))
    static let demoPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(100_002))
    static let voiceMessageId = MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: 105)

    private static var nextCloudMessageId: Int32 = 106
    private static var nextVoiceFileId: Int64 = 900_106
    private static var unsentDisposable: Disposable?
    private static var processingUnsentIds = Set<MessageId>()
    private static var debugOverlayWindow: VoiceEmberOverlayWindow?
    private static weak var activeAuthorizedContext: AuthorizedApplicationContext?
    private static weak var activeChatController: ChatControllerImpl?
    private static var isDarkTheme: Bool = false
    private static var cachedPreviewVoiceFile: TelegramMediaFile?
    private static var cachedDemoPeer: TelegramUser?
    private static var seedTimestamp: Int32 = 0
    private static var loopGeneration: Int = 0

    static func prepareAccountManager(
        accountManager: AccountManager<TelegramAccountManagerTypes>,
        dark: Bool
    ) -> Signal<Void, NoError> {
        self.isActive = true
        self.isDarkTheme = dark
        self.nextCloudMessageId = 106
        self.nextVoiceFileId = 900_106
        self.processingUnsentIds.removeAll()

        if let styleArg = CommandLine.arguments.first(where: { $0.hasPrefix("--ember-style=") }),
           let raw = Int32(styleArg.replacingOccurrences(of: "--ember-style=", with: "")),
           let style = VoiceEmberStyle(rawValue: raw) {
            VoiceEmberEffectView.debugParameters = VoiceEmberParameters.preset(for: style)
        } else if VoiceEmberEffectView.debugParameters == nil {
            VoiceEmberEffectView.debugParameters = VoiceEmberParameters()
        }
        if let colorArg = CommandLine.arguments.first(where: { $0.hasPrefix("--ember-color=") }),
           let raw = Int32(colorArg.replacingOccurrences(of: "--ember-color=", with: "")),
           let colorMode = VoiceEmberColorMode(rawValue: raw) {
            var current = VoiceEmberEffectView.debugParameters ?? VoiceEmberParameters()
            current.colorMode = colorMode
            VoiceEmberEffectView.debugParameters = current
        }
        if let originArg = CommandLine.arguments.first(where: { $0.hasPrefix("--ember-origin=") }),
           let raw = Int32(originArg.replacingOccurrences(of: "--ember-origin=", with: "")),
           let origin = VoiceEmberOrigin(rawValue: raw) {
            var current = VoiceEmberEffectView.debugParameters ?? VoiceEmberParameters()
            current.burnOrigin = origin
            VoiceEmberEffectView.debugParameters = current
        }

        let backupData = AccountBackupData(
            masterDatacenterId: 2,
            peerId: selfPeerId.toInt64(),
            masterDatacenterKey: Data(repeating: 0x42, count: 256),
            masterDatacenterKeyId: 0x1122334455667788,
            notificationEncryptionKeyId: nil,
            notificationEncryptionKey: nil,
            additionalDatacenterKeys: [:]
        )
        let blackholeProxy = ProxyServerSettings(
            host: "127.0.0.1",
            port: 1,
            connection: .socks5(username: nil, password: nil)
        )
        let proxySettings = ProxySettings(
            enabled: true,
            servers: [blackholeProxy],
            activeServer: blackholeProxy,
            useForCalls: false
        )
        let themeReference: PresentationThemeReference = dark ? .builtin(.night) : .builtin(.dayClassic)
        let themeSpecificChatWallpapers: [Int64: TelegramWallpaper] = CommandLine.arguments.contains("--ember-black-bg")
            ? [themeReference.index: .color(0x000000)]
            : [:]
        let themeSettings = PresentationThemeSettings(
            theme: themeReference,
            themePreferredBaseTheme: [:],
            themeSpecificAccentColors: [:],
            themeSpecificChatWallpapers: themeSpecificChatWallpapers,
            useSystemFont: true,
            fontSize: .regular,
            listsFontSize: .regular,
            chatBubbleSettings: .default,
            automaticThemeSwitchSetting: AutomaticThemeSwitchSetting(
                force: false,
                trigger: .explicitNone,
                theme: .builtin(.night)
            ),
            largeEmoji: true,
            reduceMotion: false
        )

        return accountManager.transaction { transaction -> Void in
            let id = transaction.createRecord([
                .environment(AccountEnvironmentAttribute(environment: .production)),
                .sortOrder(AccountSortOrderAttribute(order: 0)),
                .backupData(AccountBackupDataAttribute(data: backupData))
            ])
            transaction.setCurrentId(id)
            transaction.removeAuth()
            transaction.updateSharedData(SharedDataKeys.proxySettings, { _ in
                return PreferencesEntry(proxySettings)
            })
            transaction.updateSharedData(ApplicationSpecificSharedDataKeys.presentationThemeSettings, { _ in
                return PreferencesEntry(themeSettings)
            })
        }
        |> then(ApplicationSpecificNotice.incrementChatMediaMediaRecordingTips(accountManager: accountManager, count: 3))
    }

    static func seedChatData(account: Account) -> Signal<Void, NoError> {
        let voiceFile = makeVoiceMediaFile(account: account, durationSeconds: 3, fileId: 900_105)
        let duckStickerFile = makeCleanDuckStickerMediaFile(account: account, fileId: 900_102)
        self.cachedPreviewVoiceFile = voiceFile

        let selfUser = TelegramUser(
            id: selfPeerId,
            accessHash: .personal(100_001),
            firstName: "Sam",
            lastName: nil,
            username: "sam",
            phone: nil,
            photo: [],
            botInfo: nil,
            restrictionInfo: nil,
            flags: [],
            emojiStatus: nil,
            usernames: [],
            storiesHidden: nil,
            nameColor: .preset(.blue),
            backgroundEmojiId: nil,
            profileColor: nil,
            profileBackgroundEmojiId: nil,
            subscriberCount: nil,
            verificationIconFileId: nil
        )
        let demoPeer = TelegramUser(
            id: demoPeerId,
            accessHash: .personal(100_002),
            firstName: "Alex",
            lastName: nil,
            username: "alex",
            phone: nil,
            photo: [],
            botInfo: nil,
            restrictionInfo: nil,
            flags: [],
            emojiStatus: nil,
            usernames: [],
            storiesHidden: nil,
            nameColor: .preset(.red),
            backgroundEmojiId: nil,
            profileColor: nil,
            profileBackgroundEmojiId: nil,
            subscriberCount: nil,
            verificationIconFileId: nil
        )
        self.cachedDemoPeer = demoPeer

        let now = Int32(Date().timeIntervalSince1970)
        self.seedTimestamp = now
        let autoplay = CommandLine.arguments.contains("--ember-autoplay")
        if autoplay {
            self.demoInputActivities.set(.single([(demoPeerId, .recordingVoice)]))
        } else {
            self.demoInputActivities.set(.single([]))
        }
        var messages: [StoreMessage] = [
            StoreMessage(
                id: MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: 101),
                customStableId: 101,
                globallyUniqueId: nil,
                groupingKey: nil,
                threadId: nil,
                timestamp: now,
                flags: [.Incoming],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: demoPeerId,
                text: "Can I tell you a secret?",
                attributes: [],
                media: []
            )
        ]
        if let duckStickerFile {
            messages.append(
                StoreMessage(
                    id: MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: 102),
                    customStableId: 102,
                    globallyUniqueId: nil,
                    groupingKey: nil,
                    threadId: nil,
                    timestamp: now,
                    flags: [],
                    tags: [],
                    globalTags: [],
                    localTags: [],
                    forwardInfo: nil,
                    authorId: selfPeerId,
                    text: "",
                    attributes: [],
                    media: [duckStickerFile]
                )
            )
        }
        messages.append(contentsOf: [
            StoreMessage(
                id: MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: 103),
                customStableId: 103,
                globallyUniqueId: nil,
                groupingKey: nil,
                threadId: nil,
                timestamp: now,
                flags: [.Incoming],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: demoPeerId,
                text: "But you have to promise\nnot to tell anyone 🤫",
                attributes: [],
                media: []
            ),
            StoreMessage(
                id: MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: 104),
                customStableId: 104,
                globallyUniqueId: nil,
                groupingKey: nil,
                threadId: nil,
                timestamp: now,
                flags: [],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: selfPeerId,
                text: "I promise! 👼",
                attributes: [],
                media: []
            )
        ])
        if !autoplay {
            messages.append(
                StoreMessage(
                    id: voiceMessageId,
                    customStableId: 105,
                    globallyUniqueId: nil,
                    groupingKey: nil,
                    threadId: nil,
                    timestamp: now,
                    flags: [.Incoming],
                    tags: [.voiceOrInstantVideo],
                    globalTags: [],
                    localTags: [],
                    forwardInfo: nil,
                    authorId: demoPeerId,
                    text: "",
                    attributes: [
                        AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil),
                        ConsumableContentMessageAttribute(consumed: false)
                    ],
                    media: [voiceFile]
                )
            )
        }
        let initialMaxReadId: Int32 = autoplay ? 104 : 105

        return account.postbox.transaction { transaction -> Void in
            transaction.setPreferencesEntry(
                key: PreferencesKeys.contactsSettings,
                value: PreferencesEntry(ContactsSettings(synchronizeContacts: false))
            )
            if let state = transaction.getState() as? AuthorizedAccountState {
                transaction.setState(state.changedState(AuthorizedAccountState.State(pts: 1, qts: 1, date: now, seq: 1)))
            }
            let initialChatListHoleIndex = MessageIndex(
                id: MessageId(
                    peerId: PeerId(namespace: Namespaces.Peer.Empty, id: PeerId.Id._internalFromInt64Value(0)),
                    namespace: Namespaces.Message.Cloud,
                    id: 1
                ),
                timestamp: Int32.max - 1
            )
            transaction.replaceChatListHole(groupId: .root, index: initialChatListHoleIndex, hole: nil)
            updatePeersCustom(transaction: transaction, peers: [selfUser, demoPeer], update: { _, updated in
                return updated
            })
            transaction.updatePeerPresencesInternal(presences: [
                demoPeerId: TelegramUserPresence(status: .present(until: now + 3600), lastActivity: now)
            ], merge: { _, updated in updated })
            transaction.updatePeerCachedData(peerIds: Set([demoPeerId]), update: { _, _ in
                return CachedUserData().withUpdatedBusinessIntro(nil)
            })
            let _ = transaction.addMessages(messages, location: .Random)
            transaction.removeHole(
                peerId: demoPeerId,
                threadId: nil,
                namespace: Namespaces.Message.Cloud,
                space: .everywhere,
                range: 1 ... (Int32.max - 1)
            )
            transaction.resetIncomingReadStates([
                demoPeerId: [
                    Namespaces.Message.Cloud: .idBased(
                        maxIncomingReadId: initialMaxReadId,
                        maxOutgoingReadId: initialMaxReadId,
                        maxKnownId: initialMaxReadId,
                        count: 0,
                        markedUnread: false
                    )
                ]
            ])
            transaction.updatePeerChatListInclusion(
                demoPeerId,
                inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil)
            )
        }
    }

    static func openChat(authorizedContext: AuthorizedApplicationContext, autoplay: Bool) {
        self.activeAuthorizedContext = authorizedContext
        self.startOfflineLoopback(account: authorizedContext.context.account)

        let hidePredictionBar = CommandLine.arguments.contains("--ember-clean-ui")
        authorizedContext.openChatWithPeerId(
            peerId: demoPeerId,
            threadId: nil,
            messageId: nil,
            activateInput: !hidePredictionBar,
            storyId: nil
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak authorizedContext] in
            guard let authorizedContext else { return }
            if !CommandLine.arguments.contains("--ember-clean-ui") {
                self.installDebugButton(in: authorizedContext)
            }
            if CommandLine.arguments.contains("--ember-open-debug") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self.presentDebugMenu()
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak authorizedContext] in
            guard let authorizedContext,
                  let chatController = authorizedContext.rootController.topViewController as? ChatControllerImpl else {
                return
            }
            self.activeChatController = chatController
            let _ = (chatController.ready.get()
            |> filter { $0 }
            |> take(1)
            |> deliverOnMainQueue).start(next: { [weak authorizedContext, weak chatController] _ in
                if hidePredictionBar, let chatController {
                    chatController.chatDisplayNode.setEnablePredictiveTextInput(false)
                    self.disableKeyboardPredictionBar(in: chatController.view)
                }
                chatController?.activateInput(type: .text)
                if hidePredictionBar, let chatController {
                    DispatchQueue.main.async {
                        chatController.chatDisplayNode.setEnablePredictiveTextInput(false)
                        self.disableKeyboardPredictionBar(in: chatController.view)
                    }
                }
                guard autoplay, let authorizedContext, let chatController else { return }
                self.demoInputActivities.set(.single([(demoPeerId, .recordingVoice)]))
                self.scheduleAutoplayVoiceCycle(
                    authorizedContext: authorizedContext,
                    chatController: chatController,
                    recordingDuration: 1.95
                )
            })
        }
    }

    private static func disableKeyboardPredictionBar(in view: UIView) {
        if let textView = view as? UITextView {
            textView.autocorrectionType = .no
            textView.spellCheckingType = .no
            if #available(iOS 17.0, *) {
                textView.inlinePredictionType = .no
            }
            textView.inputAssistantItem.leadingBarButtonGroups = []
            textView.inputAssistantItem.trailingBarButtonGroups = []
            textView.reloadInputViews()
        } else if let textField = view as? UITextField {
            textField.autocorrectionType = .no
            textField.spellCheckingType = .no
            if #available(iOS 17.0, *) {
                textField.inlinePredictionType = .no
            }
            textField.inputAssistantItem.leadingBarButtonGroups = []
            textField.inputAssistantItem.trailingBarButtonGroups = []
            textField.reloadInputViews()
        }
        for subview in view.subviews {
            self.disableKeyboardPredictionBar(in: subview)
        }
    }

    private static func scheduleAutoplayVoiceCycle(
        authorizedContext: AuthorizedApplicationContext,
        chatController: ChatControllerImpl,
        recordingDuration: TimeInterval
    ) {
        // Let `recording voice` animate visibly in the header, then transition to `online`
        // as the incoming 0:03 view-once voice note arrives live in the chat.
        DispatchQueue.main.asyncAfter(deadline: .now() + recordingDuration) { [weak authorizedContext, weak chatController] in
            guard let authorizedContext, let chatController, let voiceFile = self.cachedPreviewVoiceFile else { return }
            self.demoInputActivities.set(.single([]))
            let timestamp = self.seedTimestamp > 0 ? self.seedTimestamp : Int32(Date().timeIntervalSince1970)
            let incomingVoice = StoreMessage(
                id: voiceMessageId,
                customStableId: 105,
                globallyUniqueId: nil,
                groupingKey: nil,
                threadId: nil,
                timestamp: timestamp,
                flags: [.Incoming],
                tags: [.voiceOrInstantVideo],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: demoPeerId,
                text: "",
                attributes: [
                    AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil),
                    ConsumableContentMessageAttribute(consumed: false)
                ],
                media: [voiceFile]
            )
            let _ = (authorizedContext.context.account.postbox.transaction { transaction -> Message? in
                let _ = transaction.addMessages([incomingVoice], location: .Random)
                transaction.resetIncomingReadStates([
                    demoPeerId: [
                        Namespaces.Message.Cloud: .idBased(
                            maxIncomingReadId: 105,
                            maxOutgoingReadId: 105,
                            maxKnownId: 105,
                            count: 0,
                            markedUnread: false
                        )
                    ]
                ])
                return transaction.getMessage(voiceMessageId)
            }
            |> deliverOnMainQueue).start(next: { [weak chatController] message in
                guard let message else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.45) { [weak chatController] in
                    chatController?.openViewOnceMediaMessage(EngineMessage(message))
                }
            })
        }
    }

    static func notifyVoiceBurnStarted(messageId: MessageId) {
        guard self.isActive,
              CommandLine.arguments.contains("--ember-autoplay"),
              messageId == self.voiceMessageId else {
            return
        }
        self.loopGeneration += 1
        let generation = self.loopGeneration
        // 0.30s burn/blur + 0.50s upward push + 1.25s clean hold on "Expired voice message"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.05) {
            guard self.loopGeneration == generation,
                  let authorizedContext = self.activeAuthorizedContext,
                  let chatController = self.activeChatController else {
                return
            }
            // First fade & gently slip the expired capsule out early so it vanishes cleanly
            // before the bubbles above glide smoothly down into the cleared space.
            var expiredItemNode: ChatMessageItemView?
            chatController.chatDisplayNode.historyNode.forEachItemNode { itemNode in
                guard let itemNode = itemNode as? ChatMessageItemView, let item = itemNode.item else {
                    return
                }
                if item.content.contains(where: { $0.0.id == voiceMessageId }) {
                    expiredItemNode = itemNode
                }
            }
            if let expiredItemNode {
                expiredItemNode.alpha = 0.0
                expiredItemNode.layer.animateAlpha(
                    from: 1.0,
                    to: 0.0,
                    duration: 0.14,
                    timingFunction: CAMediaTimingFunctionName.easeOut.rawValue
                )
                if let superview = expiredItemNode.view.superview {
                    let chatView = chatController.chatDisplayNode.view
                    let p0 = superview.convert(CGPoint.zero, from: chatView)
                    let pDown = superview.convert(CGPoint(x: 0.0, y: 10.0), from: chatView)
                    let downOffset = CGPoint(x: pDown.x - p0.x, y: pDown.y - p0.y)
                    expiredItemNode.layer.animatePosition(
                        from: .zero,
                        to: downOffset,
                        duration: 0.16,
                        timingFunction: CAMediaTimingFunctionName.easeOut.rawValue,
                        removeOnCompletion: false,
                        additive: true
                    )
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
                guard self.loopGeneration == generation else { return }
                let _ = (authorizedContext.context.account.postbox.transaction { transaction -> Void in
                    transaction.deleteMessages([voiceMessageId], forEachMedia: nil)
                    transaction.resetIncomingReadStates([
                        demoPeerId: [
                            Namespaces.Message.Cloud: .idBased(
                                maxIncomingReadId: 104,
                                maxOutgoingReadId: 104,
                                maxKnownId: 104,
                                count: 0,
                                markedUnread: false
                            )
                        ]
                    ])
                }
                |> deliverOnMainQueue).start(completed: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                        guard self.loopGeneration == generation else { return }
                        self.demoInputActivities.set(.single([(demoPeerId, .recordingVoice)]))
                        self.scheduleAutoplayVoiceCycle(
                            authorizedContext: authorizedContext,
                            chatController: chatController,
                            recordingDuration: 2.60
                        )
                    }
                })
            }
        }
    }

    /// Watches local outgoing messages in the offline demo chat, delivers them locally as
    /// cloud messages (clearing the pending clock), and echoes back a playable incoming
    /// view-once voice message so the user can test burning endlessly offline.
    private static func startOfflineLoopback(account: Account) {
        self.unsentDisposable?.dispose()
        self.unsentDisposable = (account.postbox.unsentMessageIdsView()
        |> deliverOnMainQueue).start(next: { [weak account] view in
            guard let account else { return }
            let targetIds = view.ids.filter {
                $0.peerId == demoPeerId && $0.namespace == Namespaces.Message.Local
            }
            for unsentId in targetIds {
                if self.processingUnsentIds.contains(unsentId) {
                    continue
                }
                self.processingUnsentIds.insert(unsentId)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak account] in
                    guard let account else { return }
                    let _ = (account.postbox.transaction { transaction -> TelegramMediaFile? in
                        guard let message = transaction.getMessage(unsentId) else { return nil }
                        let deliveredId = self.nextCloudMessageId
                        self.nextCloudMessageId += 1
                        let cloudId = MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: deliveredId)
                        let delivered = StoreMessage(
                            id: cloudId,
                            customStableId: UInt32(deliveredId),
                            globallyUniqueId: nil,
                            groupingKey: message.groupingKey,
                            threadId: message.threadId,
                            timestamp: Int32(Date().timeIntervalSince1970),
                            flags: [],
                            tags: message.tags,
                            globalTags: message.globalTags,
                            localTags: message.localTags,
                            forwardInfo: nil,
                            authorId: selfPeerId,
                            text: message.text,
                            attributes: message.attributes,
                            media: message.media
                        )
                        transaction.deleteMessages([unsentId], forEachMedia: nil)
                        let _ = transaction.addMessages([delivered], location: .Random)
                        transaction.resetIncomingReadStates([
                            demoPeerId: [
                                Namespaces.Message.Cloud: .idBased(
                                    maxIncomingReadId: deliveredId,
                                    maxOutgoingReadId: deliveredId,
                                    maxKnownId: deliveredId,
                                    count: 0,
                                    markedUnread: false
                                )
                            ]
                        ])
                        return message.media.compactMap { $0 as? TelegramMediaFile }.first(where: { $0.isVoice })
                    }
                    |> deliverOnMainQueue).start(next: { [weak account] sentVoiceFile in
                        self.processingUnsentIds.remove(unsentId)
                        guard let account else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak account] in
                            guard let account else { return }
                            self.dropIncomingViewOnceVoice(account: account, reuseVoiceFile: sentVoiceFile, durationSeconds: 2, autoOpen: false)
                        }
                    })
                }
            }
        })
    }

    static func dropIncomingViewOnceVoice(
        account: Account,
        reuseVoiceFile: TelegramMediaFile? = nil,
        durationSeconds: Int = 2,
        autoOpen: Bool = false
    ) {
        let voiceFile: TelegramMediaFile
        if let reuseVoiceFile {
            let newFileId = self.nextVoiceFileId
            self.nextVoiceFileId += 1
            voiceFile = TelegramMediaFile(
                fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: newFileId),
                partialReference: nil,
                resource: reuseVoiceFile.resource,
                previewRepresentations: reuseVoiceFile.previewRepresentations,
                videoThumbnails: reuseVoiceFile.videoThumbnails,
                immediateThumbnailData: reuseVoiceFile.immediateThumbnailData,
                mimeType: reuseVoiceFile.mimeType,
                size: reuseVoiceFile.size,
                attributes: reuseVoiceFile.attributes,
                alternativeRepresentations: reuseVoiceFile.alternativeRepresentations
            )
        } else {
            let newFileId = self.nextVoiceFileId
            self.nextVoiceFileId += 1
            voiceFile = makeVoiceMediaFile(account: account, durationSeconds: durationSeconds, fileId: newFileId)
        }

        let incomingId = self.nextCloudMessageId
        self.nextCloudMessageId += 1
        let messageId = MessageId(peerId: demoPeerId, namespace: Namespaces.Message.Cloud, id: incomingId)
        let now = Int32(Date().timeIntervalSince1970)
        let storeMessage = StoreMessage(
            id: messageId,
            customStableId: UInt32(incomingId),
            globallyUniqueId: nil,
            groupingKey: nil,
            threadId: nil,
            timestamp: now,
            flags: [.Incoming],
            tags: [.voiceOrInstantVideo],
            globalTags: [],
            localTags: [],
            forwardInfo: nil,
            authorId: demoPeerId,
            text: "",
            attributes: [
                AutoclearTimeoutMessageAttribute(timeout: viewOnceTimeout, countdownBeginTime: nil),
                ConsumableContentMessageAttribute(consumed: false)
            ],
            media: [voiceFile]
        )

        let _ = (account.postbox.transaction { transaction -> Message? in
            let _ = transaction.addMessages([storeMessage], location: .Random)
            transaction.resetIncomingReadStates([
                demoPeerId: [
                    Namespaces.Message.Cloud: .idBased(
                        maxIncomingReadId: incomingId - 1,
                        maxOutgoingReadId: incomingId - 1,
                        maxKnownId: incomingId,
                        count: 1,
                        markedUnread: false
                    )
                ]
            ])
            return transaction.getMessage(messageId)
        }
        |> deliverOnMainQueue).start(next: { message in
            guard autoOpen, let message else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard let authorizedContext = self.activeAuthorizedContext,
                      let chatController = authorizedContext.rootController.topViewController as? ChatControllerImpl else {
                    return
                }
                chatController.openViewOnceMediaMessage(EngineMessage(message))
            }
        })
    }

    static func toggleTheme() {
        guard let authorizedContext = self.activeAuthorizedContext else { return }
        self.isDarkTheme.toggle()
        let dark = self.isDarkTheme
        let themeRef: PresentationThemeReference = dark ? .builtin(.night) : .builtin(.dayClassic)
        let _ = updatePresentationThemeSettingsInteractively(
            accountManager: authorizedContext.context.sharedContext.accountManager,
            { current in
                return current
                    .withUpdatedTheme(themeRef)
                    .withUpdatedAutomaticThemeSwitchSetting(
                        AutomaticThemeSwitchSetting(force: false, trigger: .explicitNone, theme: .builtin(.night))
                    )
            }
        ).start()
    }

    private static func installDebugButton(in authorizedContext: AuthorizedApplicationContext) {
        if self.debugOverlayWindow != nil {
            return
        }
        guard let hostWindow = authorizedContext.mainWindow.hostView.containerView.window,
              let windowScene = hostWindow.windowScene else {
            return
        }
        let overlayWindow = VoiceEmberOverlayWindow(windowScene: windowScene)
        overlayWindow.onTap = {
            self.presentDebugMenu()
        }
        overlayWindow.isHidden = false
        self.debugOverlayWindow = overlayWindow
    }

    static func snapshotRealVoiceBubble() -> (image: UIImage, size: CGSize, isDark: Bool)? {
        guard let authorizedContext = self.activeAuthorizedContext else {
            return nil
        }
        let presentationData = authorizedContext.context.sharedContext.currentPresentationData.with { $0 }
        let isDark = presentationData.theme.overallDarkAppearance

        // Prefer capturing the live laid-out Telegram voice bubble directly from the chat when available.
        if let chatController = authorizedContext.rootController.topViewController as? ChatControllerImpl,
           chatController.isNodeLoaded {
            var liveSnapshot: (UIImage, CGSize)?
            chatController.chatDisplayNode.historyNode.forEachItemNode { itemNode in
                guard liveSnapshot == nil,
                      let messageNode = itemNode as? ChatMessageItemView,
                      let item = messageNode.item else {
                    return
                }
                let hasVoice = item.content.contains(where: { entry in
                    entry.0.media.contains { ($0 as? TelegramMediaFile)?.isVoice == true }
                })
                if hasVoice, let (img, subFrame) = messageNode.makeContentSnapshot(), subFrame.width > 40, subFrame.height > 30 {
                    liveSnapshot = (img, subFrame.size)
                }
            }
            if let liveSnapshot {
                return (liveSnapshot.0, liveSnapshot.1, isDark)
            }
        }

        // Theme-matched fallback using Telegram's exact incoming bubble & waveform palette.
        let incoming = presentationData.theme.chat.message.incoming
        let bubbleFill = incoming.bubble.withWallpaper.fill.first ?? (isDark ? UIColor(white: 0.16, alpha: 1.0) : .white)
        let accent = incoming.accentControlColor
        let waveActive = incoming.mediaActiveControlColor
        let waveInactive = incoming.mediaInactiveControlColor
        let secondaryText = incoming.secondaryTextColor
        let size = CGSize(width: 224, height: 74)
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let bubbleRect = CGRect(x: 6, y: 2, width: size.width - 8, height: size.height - 4)
            bubbleFill.setFill()
            UIBezierPath(roundedRect: bubbleRect, cornerRadius: 18).fill()
            // Incoming bottom-left tail
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: 12, y: bubbleRect.maxY - 12))
            tail.addQuadCurve(to: CGPoint(x: 1, y: bubbleRect.maxY - 1), controlPoint: CGPoint(x: 7, y: bubbleRect.maxY - 2))
            tail.addQuadCurve(to: CGPoint(x: 18, y: bubbleRect.maxY), controlPoint: CGPoint(x: 10, y: bubbleRect.maxY + 1))
            tail.close()
            tail.fill()

            // Play circle
            let circleRect = CGRect(x: 18, y: 15, width: 42, height: 42)
            accent.setFill()
            UIBezierPath(ovalIn: circleRect).fill()
            let playIconColor: UIColor = isDark ? bubbleFill : .white
            if let playImg = UIImage(systemName: "play.fill")?.withTintColor(playIconColor, renderingMode: .alwaysOriginal) {
                playImg.draw(in: CGRect(x: 32, y: 27, width: 16, height: 18))
            }

            // View-once ① badge
            let badgeRect = CGRect(x: 45, y: 40, width: 20, height: 20)
            bubbleFill.setFill()
            UIBezierPath(ovalIn: badgeRect.insetBy(dx: -1.5, dy: -1.5)).fill()
            accent.setFill()
            UIBezierPath(ovalIn: badgeRect).fill()
            ("1" as NSString).draw(
                at: CGPoint(x: 52, y: 43),
                withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: playIconColor]
            )

            // Waveform bars
            let heights: [CGFloat] = [7, 13, 18, 11, 22, 16, 9, 20, 24, 15, 11, 19, 13, 8, 17, 23, 14, 10, 18, 21, 12, 9, 16, 11, 8, 14, 19, 12, 7]
            for (i, h) in heights.enumerated() {
                (i < 10 ? waveActive : waveInactive).setFill()
                let x = 72 + CGFloat(i) * 4.6
                UIBezierPath(roundedRect: CGRect(x: x, y: 29 - h * 0.5, width: 2.6, height: h), cornerRadius: 1.3).fill()
            }

            ("0:04 •" as NSString).draw(
                at: CGPoint(x: 72, y: 45),
                withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: secondaryText]
            )
            ("00:49" as NSString).draw(
                at: CGPoint(x: size.width - 42, y: 52),
                withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: secondaryText]
            )
        }
        return (image, size, isDark)
    }

    static func presentDebugMenu() {
        guard let overlayWindow = self.debugOverlayWindow,
              let rootVC = overlayWindow.rootViewController else {
            return
        }
        if let presented = rootVC.presentedViewController as? VoiceEmberDebugPanelController {
            presented.dismiss(animated: true)
            return
        }
        let initialParams = VoiceEmberEffectView.debugParameters ?? VoiceEmberParameters()
        var looping = true
        var pendingRestart: DispatchWorkItem?

        let triggerPreview: (VoiceEmberParameters, Bool) -> Void = { [weak overlayWindow] params, immediate in
            pendingRestart?.cancel()
            let run = DispatchWorkItem {
                guard let overlayWindow, let snap = self.snapshotRealVoiceBubble() else { return }
                let previewAccent: UIColor = {
                    guard let context = self.activeAuthorizedContext?.context else {
                        return UIColor(red: 0.04, green: 0.48, blue: 1.0, alpha: 1.0)
                    }
                    let theme = context.sharedContext.currentPresentationData.with { $0 }.theme
                    let candidate = theme.chat.message.incoming.accentControlColor
                    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    if candidate.getHue(&h, saturation: &s, brightness: &b, alpha: &a), s >= 0.20 {
                        return candidate
                    }
                    if theme.list.itemAccentColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a), s >= 0.20 {
                        return theme.list.itemAccentColor
                    }
                    return UIColor(red: 0.04, green: 0.48, blue: 1.0, alpha: 1.0)
                }()
                overlayWindow.playPreview(
                    image: snap.image,
                    bubbleSize: snap.size,
                    isDark: snap.isDark,
                    accentColor: previewAccent,
                    parameters: params,
                    looping: looping
                )
            }
            pendingRestart = run
            if immediate {
                run.perform()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: run)
            }
        }

        let panel = VoiceEmberDebugPanelController(
            initialParameters: initialParams,
            initialLooping: looping,
            isDarkTheme: { self.isDarkTheme },
            onParametersChanged: { params, immediate in
                VoiceEmberEffectView.debugParameters = params
                triggerPreview(params, immediate)
            },
            onLoopingChanged: { isLooping in
                looping = isLooping
                let current = VoiceEmberEffectView.debugParameters ?? initialParams
                triggerPreview(current, true)
            },
            onDropVoice: {
                guard let account = self.activeAuthorizedContext?.context.account else { return }
                self.dropIncomingViewOnceVoice(account: account, durationSeconds: 3, autoOpen: false)
            },
            onBurnNow: {
                let current = VoiceEmberEffectView.debugParameters ?? initialParams
                triggerPreview(current, true)
            },
            onToggleTheme: {
                self.toggleTheme()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    let current = VoiceEmberEffectView.debugParameters ?? initialParams
                    triggerPreview(current, true)
                }
            },
            onDismiss: { [weak overlayWindow] in
                pendingRestart?.cancel()
                overlayWindow?.stopPreview()
            }
        )
        panel.modalPresentationStyle = .pageSheet
        if let sheet = panel.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.largestUndimmedDetentIdentifier = .medium
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
            sheet.preferredCornerRadius = 24
        }
        rootVC.present(panel, animated: true) {
            triggerPreview(initialParams, true)
        }
    }


    private static func makeCleanDuckStickerMediaFile(account: Account, fileId: Int64) -> TelegramMediaFile? {
        guard let tgsData = Data(base64Encoded: Self.cleanDuckTgsBase64, options: .ignoreUnknownCharacters),
              !tgsData.isEmpty else {
            return nil
        }
        let resource = LocalFileMediaResource(fileId: fileId)
        account.postbox.mediaBox.storeResourceData(resource.id, data: tgsData, synchronous: true)
        return TelegramMediaFile(
            fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: fileId),
            partialReference: nil,
            resource: resource,
            previewRepresentations: [],
            videoThumbnails: [],
            immediateThumbnailData: nil,
            mimeType: "application/x-tgsticker",
            size: Int64(tgsData.count),
            attributes: [
                .ImageSize(size: PixelDimensions(width: 820, height: 512)),
                .Sticker(displayText: "👍", packReference: nil, maskData: nil),
                .FileName(fileName: "sticker.tgs")
            ],
            alternativeRepresentations: []
        )
    }

    private static let cleanDuckTgsBase64: String = """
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
"""


    private static func makeVoiceMediaFile(account: Account, durationSeconds: Int, fileId: Int64) -> TelegramMediaFile {
        let (oggData, duration, waveform) = Self.generateVoiceAudio(durationSeconds: durationSeconds)
        let resource = LocalFileMediaResource(fileId: fileId)
        account.postbox.mediaBox.storeResourceData(resource.id, data: oggData, synchronous: true)
        return TelegramMediaFile(
            fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: fileId),
            partialReference: nil,
            resource: resource,
            previewRepresentations: [],
            videoThumbnails: [],
            immediateThumbnailData: nil,
            mimeType: "audio/ogg",
            size: Int64(oggData.count),
            attributes: [
                .Audio(
                    isVoice: true,
                    duration: max(1, Int(round(duration))),
                    title: nil,
                    performer: nil,
                    waveform: waveform
                )
            ],
            alternativeRepresentations: []
        )
    }

    private static func generateVoiceAudio(durationSeconds: Int) -> (Data, Double, Data?) {
        let sampleRate = 48_000
        let packetSamples = 960
        let targetDuration = Double(durationSeconds)
        let dataItem = TGDataItem()
        let oggWriter = TGOggOpusWriter()
        oggWriter.begin(with: dataItem)

        var packet = [Int16](repeating: 0, count: packetSamples)
        var sampleIndex = 0
        let maxPackets = max(1, durationSeconds) * 120
        var packetsWritten = 0
        while oggWriter.encodedDuration() < targetDuration && packetsWritten < maxPackets {
            let currentSec = oggWriter.encodedDuration()
            for i in 0 ..< packetSamples {
                let t = Double(sampleIndex + i) / Double(sampleRate)
                let envelope = min(1.0, currentSec * 6.0) * min(1.0, max(0.0, targetDuration - currentSec) * 4.0)
                let syllable = 0.55 + 0.45 * sin(t * 2.0 * .pi * 2.7)
                let tone = sin(t * 2.0 * .pi * (290.0 + 75.0 * sin(t * 3.1)))
                packet[i] = Int16(clamping: Int(tone * envelope * syllable * 2600.0))
            }
            packet.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    oggWriter.writeFrame(base.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(packetSamples * 2))
                }
            }
            sampleIndex += packetSamples
            packetsWritten += 1
        }
        let _ = oggWriter.writeFrame(nil, frameByteCount: 0)
        let encodedDuration = oggWriter.encodedDuration()
        let data = dataItem.data() ?? Data()

        var waveformSamples = [Int16](repeating: 0, count: 100)
        for i in 0 ..< 100 {
            let phase = Double(i) / 100.0
            let wave = 0.25 + 0.75 * abs(sin(phase * .pi * 6.5) * cos(phase * .pi * 2.3 + 0.4))
            waveformSamples[i] = Int16(clamping: Int(wave * 31.0))
        }
        let samplesData = waveformSamples.withUnsafeBytes { Data($0) }
        let bitstream = AudioWaveform(samples: samplesData, peak: 31).makeBitstream()
        return (data, encodedDuration > 0 ? encodedDuration : Double(durationSeconds), bitstream)
    }
}

private final class VoiceEmberOverlayWindow: UIWindow {
    private let flameButton: DraggableFlameButton
    let stageView = UIView()
    private let previewBubbleView = UIImageView()
    private var activeEmberView: VoiceEmberEffectView?
    private var igniteWorkItem: DispatchWorkItem?
    private var loopWorkItem: DispatchWorkItem?

    var onTap: (() -> Void)? {
        get { self.flameButton.onTap }
        set { self.flameButton.onTap = newValue }
    }

    override init(windowScene: UIWindowScene) {
        let bounds = windowScene.coordinateSpace.bounds
        let button = DraggableFlameButton(frame: CGRect(x: bounds.width - 62, y: 122, width: 48, height: 48))
        self.flameButton = button
        super.init(windowScene: windowScene)
        self.windowLevel = .statusBar + 10
        self.backgroundColor = .clear
        let vc = UIViewController()
        vc.view.backgroundColor = .clear

        self.stageView.frame = bounds
        self.stageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.stageView.isUserInteractionEnabled = false
        self.stageView.backgroundColor = .clear
        self.stageView.layer.zPosition = 500
        self.previewBubbleView.isUserInteractionEnabled = false
        self.previewBubbleView.isHidden = true
        self.stageView.addSubview(self.previewBubbleView)

        vc.view.addSubview(button)
        self.rootViewController = vc
        self.addSubview(self.stageView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func playPreview(
        image: UIImage,
        bubbleSize: CGSize,
        isDark: Bool,
        accentColor: UIColor,
        parameters: VoiceEmberParameters,
        looping: Bool
    ) {
        self.stopPreview()
        self.stageView.frame = self.bounds
        self.bringSubviewToFront(self.stageView)
        let stageBounds = self.stageView.bounds
        // Position the real Telegram voice bubble cleanly in the open wallpaper area above the medium sheet.
        let topLimit: CGFloat = 128.0
        let bottomLimit: CGFloat = stageBounds.height * 0.46
        let centerY = floor((topLimit + bottomLimit) * 0.5)
        let bubbleRect = CGRect(
            x: floor((stageBounds.width - bubbleSize.width) * 0.5),
            y: floor(centerY - bubbleSize.height * 0.5),
            width: bubbleSize.width,
            height: bubbleSize.height
        )
        self.previewBubbleView.image = image
        self.previewBubbleView.frame = bubbleRect
        self.previewBubbleView.isHidden = false

        let ignite = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.previewBubbleView.isHidden = true
            let ember = VoiceEmberEffectView(
                frame: stageBounds,
                itemFrame: bubbleRect,
                image: image,
                isDark: isDark,
                accentColor: accentColor,
                parameters: parameters
            )
            if let ember {
                self.stageView.addSubview(ember)
                self.activeEmberView = ember
            }
            if looping {
                let nextCycle = DispatchWorkItem { [weak self] in
                    guard let self, self.rootViewController?.presentedViewController != nil else { return }
                    let latest = VoiceEmberEffectView.debugParameters ?? parameters
                    self.playPreview(image: image, bubbleSize: bubbleSize, isDark: isDark, accentColor: accentColor, parameters: latest, looping: true)
                }
                self.loopWorkItem = nextCycle
                DispatchQueue.main.asyncAfter(deadline: .now() + parameters.totalDuration + 0.35, execute: nextCycle)
            }
        }
        self.igniteWorkItem = ignite
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: ignite)
    }

    func stopPreview() {
        self.igniteWorkItem?.cancel()
        self.igniteWorkItem = nil
        self.loopWorkItem?.cancel()
        self.loopWorkItem = nil
        self.activeEmberView?.removeFromSuperview()
        self.activeEmberView = nil
        self.previewBubbleView.isHidden = true
        self.previewBubbleView.image = nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let ptInFlame = self.convert(point, to: self.flameButton)
        if self.flameButton.point(inside: ptInFlame, with: event) {
            return self.flameButton
        }
        if let presentedView = self.rootViewController?.presentedViewController?.view {
            let ptInSheet = self.convert(point, to: presentedView)
            if presentedView.point(inside: ptInSheet, with: event) {
                return super.hitTest(point, with: event)
            }
            return nil
        }
        return nil
    }
}

private final class DraggableFlameButton: UIButton {
    var onTap: (() -> Void)?
    private var dragStartCenter: CGPoint = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = UIColor(red: 0.96, green: 0.36, blue: 0.08, alpha: 0.94)
        self.tintColor = .white
        self.layer.cornerRadius = frame.width / 2.0
        self.layer.shadowColor = UIColor.black.cgColor
        self.layer.shadowOpacity = 0.28
        self.layer.shadowRadius = 8
        self.layer.shadowOffset = CGSize(width: 0, height: 3)
        let config = UIImage.SymbolConfiguration(pointSize: 21, weight: .semibold)
        self.setImage(UIImage(systemName: "flame.fill", withConfiguration: config), for: .normal)
        self.accessibilityLabel = "Open Fire Debug Menu"
        self.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        self.addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        self.onTap?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let superview = self.superview else { return }
        switch gesture.state {
        case .began:
            self.dragStartCenter = self.center
        case .changed:
            let translation = gesture.translation(in: superview)
            let safe = superview.safeAreaInsets
            let halfW = self.bounds.width / 2.0
            let halfH = self.bounds.height / 2.0
            let nx = max(safe.left + halfW + 8, min(superview.bounds.width - safe.right - halfW - 8, self.dragStartCenter.x + translation.x))
            let ny = max(safe.top + halfH + 8, min(superview.bounds.height - safe.bottom - halfH - 8, self.dragStartCenter.y + translation.y))
            self.center = CGPoint(x: nx, y: ny)
        case .ended, .cancelled:
            let safe = superview.safeAreaInsets
            let halfW = self.bounds.width / 2.0
            let snapLeft = self.center.x < superview.bounds.midX
            let targetX = snapLeft ? (safe.left + halfW + 10) : (superview.bounds.width - safe.right - halfW - 10)
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5, options: []) {
                self.center.x = targetX
            }
        default:
            break
        }
    }
}

private final class VoiceEmberDebugPanelController: UIViewController {
    private struct SliderSpec {
        let title: String
        let subtitle: String
        let min: Float
        let max: Float
        let format: String
        let get: (VoiceEmberParameters) -> Float
        let set: (inout VoiceEmberParameters, Float) -> Void
    }

    private var params: VoiceEmberParameters
    private var looping: Bool
    private let isDarkTheme: () -> Bool
    private let onParametersChanged: (VoiceEmberParameters, Bool) -> Void
    private let onLoopingChanged: (Bool) -> Void
    private let onDropVoice: () -> Void
    private let onBurnNow: () -> Void
    private let onToggleTheme: () -> Void
    private let onDismiss: () -> Void

    private let durationBadge = UILabel()
    private let styleDescriptionLabel = UILabel()
    private var styleButtons: [VoiceEmberStyle: UIButton] = [:]
    private let colorDescriptionLabel = UILabel()
    private var colorButtons: [VoiceEmberColorMode: UIButton] = [:]
    private var originButtons: [VoiceEmberOrigin: UIButton] = [:]
    private var sliderBindings: [(spec: SliderSpec, slider: UISlider, valueLabel: UILabel)] = []
    private let copyButton = UIButton(type: .system)
    private let themeButton = UIButton(type: .system)
    private let loopButton = UIButton(type: .system)

    private lazy var sections: [(String, [SliderSpec])] = [
        ("Timing", [
            SliderSpec(title: "Ignition Delay", subtitle: "Pause before the fire edge starts cutting the bubble", min: 0.0, max: 0.50, format: "%.2fs", get: { $0.ignitionDelay }, set: { $0.ignitionDelay = $1 }),
            SliderSpec(title: "Burn Duration", subtitle: "How long the flame takes to consume the whole bubble", min: 0.25, max: 2.50, format: "%.2fs", get: { $0.burnDuration }, set: { $0.burnDuration = $1 }),
            SliderSpec(title: "Spark Life", subtitle: "How long detached ember sparks glow before fading", min: 0.20, max: 2.00, format: "%.2fs", get: { $0.sparkLife }, set: { $0.sparkLife = $1 }),
            SliderSpec(title: "Smoke Life", subtitle: "How long rising smoke wisps linger before clearing", min: 0.20, max: 2.50, format: "%.2fs", get: { $0.smokeLife }, set: { $0.smokeLife = $1 })
        ]),
        ("Flame & Char", [
            SliderSpec(title: "Sweep Weight", subtitle: "Directional wave strength (higher keeps bubble cleaner)", min: 0.20, max: 0.90, format: "%.2f", get: { $0.seamWeight }, set: { $0.seamWeight = $1 }),
            SliderSpec(title: "Noise Scale", subtitle: "Ripple frequency (lower = smooth waves, higher = jagged)", min: 0.05, max: 0.60, format: "%.2f", get: { $0.noiseScale }, set: { $0.noiseScale = $1 }),
            SliderSpec(title: "Organic Edge", subtitle: "How wavy and irregular the burning paper contour is", min: 0.00, max: 0.50, format: "%.2f", get: { $0.organicAmount }, set: { $0.organicAmount = $1 }),
            SliderSpec(title: "Ember Band", subtitle: "Thickness of the glowing orange rim along the cut line", min: 0.005, max: 0.080, format: "%.3f", get: { $0.bandWidth }, set: { $0.bandWidth = $1 }),
            SliderSpec(title: "Hot Core", subtitle: "Width of the bright yellow-white inner heat line", min: 0.002, max: 0.030, format: "%.3f", get: { $0.coreWidth }, set: { $0.coreWidth = $1 }),
            SliderSpec(title: "Char Darkness", subtitle: "Intensity of the dark singed edge right behind the rim", min: 0.00, max: 1.00, format: "%.2f", get: { $0.charStrength }, set: { $0.charStrength = $1 }),
            SliderSpec(title: "Glow Intensity", subtitle: "Brightness of the orange-gold ember edge glow", min: 0.20, max: 2.00, format: "%.2f", get: { $0.glowIntensity }, set: { $0.glowIntensity = $1 })
        ]),
        ("Sparks & Smoke", [
            SliderSpec(title: "Particle Count", subtitle: "Total number of ember sparks and smoke puffs", min: 100, max: 3000, format: "%.0f", get: { Float($0.particleCount) }, set: { $0.particleCount = Int($1.rounded()) }),
            SliderSpec(title: "Rise Speed", subtitle: "Upward float speed of sparks and smoke", min: 10, max: 140, format: "%.0f", get: { $0.riseSpeed }, set: { $0.riseSpeed = $1 }),
            SliderSpec(title: "Horizontal Spread", subtitle: "Sideways drift and scatter of emitted embers", min: 0, max: 80, format: "%.0f", get: { $0.spread }, set: { $0.spread = $1 }),
            SliderSpec(title: "Wind Sway", subtitle: "Gentle side-to-side flutter as particles rise", min: 0, max: 20, format: "%.1f", get: { $0.swayAmplitude }, set: { $0.swayAmplitude = $1 }),
            SliderSpec(title: "Spark Size", subtitle: "Dot size of individual glowing ember sparks", min: 0.4, max: 3.5, format: "%.2f", get: { $0.sparkSize }, set: { $0.sparkSize = $1 }),
            SliderSpec(title: "Smoke Size", subtitle: "Radius of rising soft smoke puffs", min: 3.0, max: 26.0, format: "%.1f", get: { $0.smokeSize }, set: { $0.smokeSize = $1 }),
            SliderSpec(title: "Smoke Opacity", subtitle: "Visibility and density of the smoke trail", min: 0.0, max: 0.60, format: "%.2f", get: { $0.smokeOpacity }, set: { $0.smokeOpacity = $1 })
        ])
    ]

    init(
        initialParameters: VoiceEmberParameters,
        initialLooping: Bool,
        isDarkTheme: @escaping () -> Bool,
        onParametersChanged: @escaping (VoiceEmberParameters, Bool) -> Void,
        onLoopingChanged: @escaping (Bool) -> Void,
        onDropVoice: @escaping () -> Void,
        onBurnNow: @escaping () -> Void,
        onToggleTheme: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.params = initialParameters
        self.looping = initialLooping
        self.isDarkTheme = isDarkTheme
        self.onParametersChanged = onParametersChanged
        self.onLoopingChanged = onLoopingChanged
        self.onDropVoice = onDropVoice
        self.onBurnNow = onBurnNow
        self.onToggleTheme = onToggleTheme
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if self.isBeingDismissed {
            self.onDismiss()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        self.view.addSubview(scrollView)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: self.view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28)
        ])

        // Header
        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        let titleLabel = UILabel()
        titleLabel.text = "Fire Animation Lab"
        titleLabel.font = .systemFont(ofSize: 19, weight: .bold)

        self.durationBadge.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        self.durationBadge.textColor = UIColor(red: 0.95, green: 0.36, blue: 0.06, alpha: 1)
        self.durationBadge.backgroundColor = UIColor(red: 0.95, green: 0.36, blue: 0.06, alpha: 0.14)
        self.durationBadge.layer.cornerRadius = 8
        self.durationBadge.clipsToBounds = true
        self.durationBadge.textAlignment = .center
        self.durationBadge.setContentHuggingPriority(.required, for: .horizontal)

        let closeButton = UIButton(type: .close)
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        headerRow.addArrangedSubview(titleLabel)
        headerRow.addArrangedSubview(UIView())
        headerRow.addArrangedSubview(self.durationBadge)
        headerRow.addArrangedSubview(closeButton)
        stack.addArrangedSubview(headerRow)

        // Quick action buttons
        let actionsRow = UIStackView()
        actionsRow.axis = .horizontal
        actionsRow.distribution = .fillEqually
        actionsRow.spacing = 8

        let burnButton = makeActionButton(title: "Burn Now", symbol: "flame.fill", tint: UIColor(red: 0.95, green: 0.36, blue: 0.06, alpha: 1))
        burnButton.addTarget(self, action: #selector(handleBurnNow), for: .touchUpInside)

        self.loopButton.addTarget(self, action: #selector(handleToggleLoop), for: .touchUpInside)

        self.themeButton.addTarget(self, action: #selector(handleToggleTheme), for: .touchUpInside)

        actionsRow.addArrangedSubview(burnButton)
        actionsRow.addArrangedSubview(self.loopButton)
        actionsRow.addArrangedSubview(self.themeButton)
        stack.addArrangedSubview(actionsRow)

        // 6 Fire animation presets
        let presetHeader = UILabel()
        presetHeader.text = "FIRE ANIMATIONS (\(VoiceEmberStyle.allCases.count))"
        presetHeader.font = .systemFont(ofSize: 11, weight: .semibold)
        presetHeader.textColor = .secondaryLabel
        stack.addArrangedSubview(presetHeader)

        let presetScroll = UIScrollView()
        presetScroll.showsHorizontalScrollIndicator = false
        presetScroll.translatesAutoresizingMaskIntoConstraints = false
        presetScroll.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let presetStack = UIStackView()
        presetStack.axis = .horizontal
        presetStack.spacing = 8
        presetStack.translatesAutoresizingMaskIntoConstraints = false
        presetScroll.addSubview(presetStack)
        NSLayoutConstraint.activate([
            presetStack.topAnchor.constraint(equalTo: presetScroll.contentLayoutGuide.topAnchor),
            presetStack.bottomAnchor.constraint(equalTo: presetScroll.contentLayoutGuide.bottomAnchor),
            presetStack.leadingAnchor.constraint(equalTo: presetScroll.contentLayoutGuide.leadingAnchor),
            presetStack.trailingAnchor.constraint(equalTo: presetScroll.contentLayoutGuide.trailingAnchor),
            presetStack.heightAnchor.constraint(equalTo: presetScroll.frameLayoutGuide.heightAnchor)
        ])

        for style in VoiceEmberStyle.allCases {
            var config = UIButton.Configuration.filled()
            config.title = style.title
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
            config.cornerStyle = .capsule
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 13, weight: .semibold)
                return out
            }
            let btn = UIButton(configuration: config)
            btn.tag = Int(style.rawValue)
            btn.addTarget(self, action: #selector(handleSelectStyle(_:)), for: .touchUpInside)
            presetStack.addArrangedSubview(btn)
            self.styleButtons[style] = btn
        }
        stack.addArrangedSubview(presetScroll)

        self.styleDescriptionLabel.font = .systemFont(ofSize: 12)
        self.styleDescriptionLabel.textColor = .secondaryLabel
        self.styleDescriptionLabel.numberOfLines = 0
        stack.addArrangedSubview(self.styleDescriptionLabel)

        // 4 Burn origins (Fire Center + Bottom directions)
        let originHeader = UILabel()
        originHeader.text = "BURN ORIGIN (TELEGRAM FIRE)"
        originHeader.font = .systemFont(ofSize: 11, weight: .semibold)
        originHeader.textColor = .secondaryLabel
        stack.addArrangedSubview(originHeader)

        let originScroll = UIScrollView()
        originScroll.showsHorizontalScrollIndicator = false
        originScroll.translatesAutoresizingMaskIntoConstraints = false
        originScroll.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let originStack = UIStackView()
        originStack.axis = .horizontal
        originStack.spacing = 8
        originStack.translatesAutoresizingMaskIntoConstraints = false
        originScroll.addSubview(originStack)
        NSLayoutConstraint.activate([
            originStack.topAnchor.constraint(equalTo: originScroll.contentLayoutGuide.topAnchor),
            originStack.bottomAnchor.constraint(equalTo: originScroll.contentLayoutGuide.bottomAnchor),
            originStack.leadingAnchor.constraint(equalTo: originScroll.contentLayoutGuide.leadingAnchor),
            originStack.trailingAnchor.constraint(equalTo: originScroll.contentLayoutGuide.trailingAnchor),
            originStack.heightAnchor.constraint(equalTo: originScroll.frameLayoutGuide.heightAnchor)
        ])

        for origin in VoiceEmberOrigin.allCases {
            var config = UIButton.Configuration.filled()
            config.title = origin.title
            config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 13, bottom: 7, trailing: 13)
            config.cornerStyle = .capsule
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 13, weight: .semibold)
                return out
            }
            let btn = UIButton(configuration: config)
            btn.tag = Int(origin.rawValue)
            btn.addTarget(self, action: #selector(handleSelectOrigin(_:)), for: .touchUpInside)
            originStack.addArrangedSubview(btn)
            self.originButtons[origin] = btn
        }
        stack.addArrangedSubview(originScroll)

        // 4 Flame color palettes
        let colorHeader = UILabel()
        colorHeader.text = "FLAME COLOR"
        colorHeader.font = .systemFont(ofSize: 11, weight: .semibold)
        colorHeader.textColor = .secondaryLabel
        stack.addArrangedSubview(colorHeader)

        let colorScroll = UIScrollView()
        colorScroll.showsHorizontalScrollIndicator = false
        colorScroll.translatesAutoresizingMaskIntoConstraints = false
        colorScroll.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let colorStack = UIStackView()
        colorStack.axis = .horizontal
        colorStack.spacing = 8
        colorStack.translatesAutoresizingMaskIntoConstraints = false
        colorScroll.addSubview(colorStack)
        NSLayoutConstraint.activate([
            colorStack.topAnchor.constraint(equalTo: colorScroll.contentLayoutGuide.topAnchor),
            colorStack.bottomAnchor.constraint(equalTo: colorScroll.contentLayoutGuide.bottomAnchor),
            colorStack.leadingAnchor.constraint(equalTo: colorScroll.contentLayoutGuide.leadingAnchor),
            colorStack.trailingAnchor.constraint(equalTo: colorScroll.contentLayoutGuide.trailingAnchor),
            colorStack.heightAnchor.constraint(equalTo: colorScroll.frameLayoutGuide.heightAnchor)
        ])

        for mode in VoiceEmberColorMode.allCases {
            var config = UIButton.Configuration.filled()
            config.title = mode.title
            config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 13, bottom: 7, trailing: 13)
            config.cornerStyle = .capsule
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 13, weight: .semibold)
                return out
            }
            let btn = UIButton(configuration: config)
            btn.tag = Int(mode.rawValue)
            btn.addTarget(self, action: #selector(handleSelectColorMode(_:)), for: .touchUpInside)
            colorStack.addArrangedSubview(btn)
            self.colorButtons[mode] = btn
        }
        stack.addArrangedSubview(colorScroll)

        self.colorDescriptionLabel.font = .systemFont(ofSize: 12)
        self.colorDescriptionLabel.textColor = .secondaryLabel
        self.colorDescriptionLabel.numberOfLines = 0
        stack.addArrangedSubview(self.colorDescriptionLabel)

        // Parameter sliders
        for (sectionTitle, specs) in self.sections {
            let sectionLabel = UILabel()
            sectionLabel.text = sectionTitle.uppercased()
            sectionLabel.font = .systemFont(ofSize: 11, weight: .semibold)
            sectionLabel.textColor = .secondaryLabel
            stack.addArrangedSubview(sectionLabel)

            let card = UIStackView()
            card.axis = .vertical
            card.spacing = 10
            card.isLayoutMarginsRelativeArrangement = true
            card.layoutMargins = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
            card.backgroundColor = .secondarySystemBackground
            card.layer.cornerRadius = 14

            for (index, spec) in specs.enumerated() {
                let row = UIStackView()
                row.axis = .vertical
                row.spacing = 2

                let topRow = UIStackView()
                topRow.axis = .horizontal
                let nameLabel = UILabel()
                nameLabel.text = spec.title
                nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
                let valLabel = UILabel()
                valLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
                valLabel.textColor = .secondaryLabel
                topRow.addArrangedSubview(nameLabel)
                topRow.addArrangedSubview(UIView())
                topRow.addArrangedSubview(valLabel)

                let subtitleLabel = UILabel()
                subtitleLabel.text = spec.subtitle
                subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
                subtitleLabel.textColor = .secondaryLabel
                subtitleLabel.numberOfLines = 0

                let slider = UISlider()
                slider.minimumValue = spec.min
                slider.maximumValue = spec.max
                slider.minimumTrackTintColor = UIColor(red: 0.95, green: 0.36, blue: 0.06, alpha: 1)
                slider.tag = self.sliderBindings.count
                slider.addTarget(self, action: #selector(handleSliderChanged(_:)), for: .valueChanged)

                row.addArrangedSubview(topRow)
                row.addArrangedSubview(subtitleLabel)
                row.addArrangedSubview(slider)
                card.addArrangedSubview(row)

                if index + 1 < specs.count {
                    let divider = UIView()
                    divider.backgroundColor = .separator.withAlphaComponent(0.35)
                    divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                    card.addArrangedSubview(divider)
                }

                self.sliderBindings.append((spec: spec, slider: slider, valueLabel: valLabel))
            }
            stack.addArrangedSubview(card)
        }

        // Footer actions
        let footerRow = UIStackView()
        footerRow.axis = .horizontal
        footerRow.distribution = .fillEqually
        footerRow.spacing = 8

        let dropBtn = makeActionButton(title: "Drop Voice", symbol: "waveform", tint: .systemBlue)
        dropBtn.addTarget(self, action: #selector(handleDropVoice), for: .touchUpInside)

        let resetBtn = makeActionButton(title: "Reset", symbol: "arrow.counterclockwise", tint: .secondaryLabel)
        resetBtn.addTarget(self, action: #selector(handleResetPreset), for: .touchUpInside)

        self.configureActionButton(self.copyButton, title: "Copy", symbol: "doc.on.doc", tint: .systemGreen)
        self.copyButton.addTarget(self, action: #selector(handleCopyParams), for: .touchUpInside)

        footerRow.addArrangedSubview(dropBtn)
        footerRow.addArrangedSubview(resetBtn)
        footerRow.addArrangedSubview(self.copyButton)
        stack.addArrangedSubview(footerRow)

        self.syncUI()
    }

    private func makeActionButton(title: String, symbol: String, tint: UIColor) -> UIButton {
        let button = UIButton(type: .system)
        self.configureActionButton(button, title: title, symbol: symbol, tint: tint)
        return button
    }

    private func configureActionButton(_ button: UIButton, title: String, symbol: String, tint: UIColor) {
        var config = UIButton.Configuration.tinted()
        config.title = title
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        config.imagePadding = 5
        config.baseForegroundColor = tint
        config.baseBackgroundColor = tint
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = .systemFont(ofSize: 13, weight: .semibold)
            return out
        }
        button.configuration = config
    }

    private func tintColor(for mode: VoiceEmberColorMode) -> UIColor {
        switch mode {
        case .adaptive, .blueFlame:
            return UIColor(red: 0.04, green: 0.48, blue: 1.0, alpha: 1.0)
        case .whiteGold:
            return UIColor(red: 0.72, green: 0.58, blue: 0.36, alpha: 1.0)
        case .classic:
            return UIColor(red: 0.95, green: 0.36, blue: 0.06, alpha: 1.0)
        }
    }

    private func syncUI() {
        let activeTint = self.tintColor(for: self.params.colorMode)
        self.durationBadge.text = String(format: "  %.2fs  ", self.params.totalDuration)
        self.durationBadge.textColor = activeTint
        self.durationBadge.backgroundColor = activeTint.withAlphaComponent(0.14)
        self.styleDescriptionLabel.text = self.params.style.subtitle
        self.colorDescriptionLabel.text = self.params.colorMode.subtitle
        for (style, button) in self.styleButtons {
            let selected = (style == self.params.style)
            var config = button.configuration ?? UIButton.Configuration.filled()
            config.baseBackgroundColor = selected ? activeTint : .secondarySystemBackground
            config.baseForegroundColor = selected ? .white : .label
            button.configuration = config
        }
        for (mode, button) in self.colorButtons {
            let selected = (mode == self.params.colorMode)
            var config = button.configuration ?? UIButton.Configuration.filled()
            config.baseBackgroundColor = selected ? self.tintColor(for: mode) : .secondarySystemBackground
            config.baseForegroundColor = selected ? .white : .label
            button.configuration = config
        }
        for (origin, button) in self.originButtons {
            let selected = (origin == self.params.burnOrigin)
            var config = button.configuration ?? UIButton.Configuration.filled()
            config.baseBackgroundColor = selected ? activeTint : .secondarySystemBackground
            config.baseForegroundColor = selected ? .white : .label
            button.configuration = config
        }
        for binding in self.sliderBindings {
            let v = binding.spec.get(self.params)
            binding.slider.value = v
            binding.slider.minimumTrackTintColor = activeTint
            binding.valueLabel.text = String(format: binding.spec.format, v)
        }
        self.configureActionButton(
            self.loopButton,
            title: self.looping ? "Loop On" : "Loop Off",
            symbol: "repeat",
            tint: self.looping ? .systemBlue : .secondaryLabel
        )
        self.configureActionButton(
            self.themeButton,
            title: self.isDarkTheme() ? "Day" : "Night",
            symbol: self.isDarkTheme() ? "sun.max.fill" : "moon.fill",
            tint: .systemIndigo
        )
    }

    @objc private func handleClose() {
        self.dismiss(animated: true)
    }

    @objc private func handleDropVoice() {
        self.onDropVoice()
    }

    @objc private func handleBurnNow() {
        self.onBurnNow()
    }

    @objc private func handleToggleLoop() {
        self.looping.toggle()
        self.syncUI()
        self.onLoopingChanged(self.looping)
    }

    @objc private func handleToggleTheme() {
        self.onToggleTheme()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.syncUI()
        }
    }

    @objc private func handleSelectStyle(_ sender: UIButton) {
        guard let style = VoiceEmberStyle(rawValue: Int32(sender.tag)) else { return }
        let preservedColor = self.params.colorMode
        let preservedOrigin = self.params.burnOrigin
        var next = VoiceEmberParameters.preset(for: style)
        next.colorMode = preservedColor
        next.burnOrigin = preservedOrigin
        self.params = next
        self.onParametersChanged(self.params, true)
        self.syncUI()
    }

    @objc private func handleSelectOrigin(_ sender: UIButton) {
        guard let origin = VoiceEmberOrigin(rawValue: Int32(sender.tag)) else { return }
        self.params.style = .playfulTelegram
        self.params.burnOrigin = origin
        self.onParametersChanged(self.params, true)
        self.syncUI()
    }

    @objc private func handleSelectColorMode(_ sender: UIButton) {
        guard let mode = VoiceEmberColorMode(rawValue: Int32(sender.tag)) else { return }
        self.params.colorMode = mode
        self.onParametersChanged(self.params, true)
        self.syncUI()
    }

    @objc private func handleSliderChanged(_ sender: UISlider) {
        let index = sender.tag
        guard index >= 0 && index < self.sliderBindings.count else { return }
        let binding = self.sliderBindings[index]
        binding.spec.set(&self.params, sender.value)
        binding.valueLabel.text = String(format: binding.spec.format, binding.spec.get(self.params))
        self.durationBadge.text = String(format: "  %.2fs  ", self.params.totalDuration)
        self.onParametersChanged(self.params, false)
    }

    @objc private func handleResetPreset() {
        self.params = VoiceEmberParameters.preset(for: self.params.style)
        self.onParametersChanged(self.params, true)
        self.syncUI()
    }

    @objc private func handleCopyParams() {
        let p = self.params
        let snippet = """
        VoiceEmberParameters(
            style: .\(p.style),
            colorMode: .\(p.colorMode),
            burnOrigin: .\(p.burnOrigin),
            ignitionDelay: \(String(format: "%.3f", p.ignitionDelay)),
            burnDuration: \(String(format: "%.3f", p.burnDuration)),
            sparkLife: \(String(format: "%.3f", p.sparkLife)),
            smokeLife: \(String(format: "%.3f", p.smokeLife)),
            seamWeight: \(String(format: "%.3f", p.seamWeight)),
            noiseScale: \(String(format: "%.3f", p.noiseScale)),
            organicAmount: \(String(format: "%.3f", p.organicAmount)),
            bandWidth: \(String(format: "%.4f", p.bandWidth)),
            coreWidth: \(String(format: "%.4f", p.coreWidth)),
            charStrength: \(String(format: "%.3f", p.charStrength)),
            glowIntensity: \(String(format: "%.3f", p.glowIntensity)),
            particleCount: \(p.particleCount),
            riseSpeed: \(String(format: "%.1f", p.riseSpeed)),
            spread: \(String(format: "%.1f", p.spread)),
            swayAmplitude: \(String(format: "%.1f", p.swayAmplitude)),
            sparkSize: \(String(format: "%.2f", p.sparkSize)),
            smokeSize: \(String(format: "%.1f", p.smokeSize)),
            smokeOpacity: \(String(format: "%.3f", p.smokeOpacity))
        )
        """
        UIPasteboard.general.string = snippet
        self.configureActionButton(self.copyButton, title: "Copied!", symbol: "checkmark", tint: .systemGreen)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.configureActionButton(self.copyButton, title: "Copy", symbol: "doc.on.doc", tint: .systemGreen)
        }
    }
}
#endif
