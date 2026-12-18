import Foundation
import MultipeerConnectivity
import Observation
import UIKit

/// Swaps friend cards with Koach users nearby over peer-to-peer Wi-Fi and Bluetooth.
/// Both phones open "Swap nearby"; each sees the other, one taps it, the other accepts, and both cards are exchanged.
@Observable
final class NearbyExchange: NSObject {
    static let serviceType = "koach-card"

    struct Peer: Identifiable, Hashable {
        var id: MCPeerID
        var name: String { id.displayName }
    }

    enum State: Equatable { case idle, searching, connecting(String), swapped(String), failed(String) }

    private(set) var peers: [Peer] = []
    private(set) var invitation: (peer: MCPeerID, reply: (Bool, MCSession?) -> Void)?
    var state: State = .idle
    /// Cards received, handed to the view to store with SwiftData.
    var received: [Data] = []

    private var myPeer: MCPeerID
    private var session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var outgoing: Data?

    init(displayName: String) {
        let name = displayName.isEmpty ? UIDevice.current.name : displayName
        let peer = MCPeerID(displayName: String(name.prefix(60)))
        myPeer = peer
        session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    var invitingName: String? { invitation?.peer.displayName }

    func start(card: Data) {
        outgoing = card
        let advertiser = MCNearbyServiceAdvertiser(peer: myPeer, discoveryInfo: ["app": "koach"], serviceType: Self.serviceType)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        let browser = MCNearbyServiceBrowser(peer: myPeer, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.advertiser = advertiser
        self.browser = browser
        state = .searching
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session.disconnect()
        advertiser = nil
        browser = nil
        peers = []
        invitation = nil
        state = .idle
    }

    func invite(_ peer: Peer) {
        state = .connecting(peer.name)
        browser?.invitePeer(peer.id, to: session, withContext: nil, timeout: 30)
    }

    func answerInvitation(_ accept: Bool) {
        guard let invitation else { return }
        invitation.reply(accept, accept ? session : nil)
        if accept { state = .connecting(invitation.peer.displayName) }
        self.invitation = nil
    }

    private func send(to peer: MCPeerID) {
        guard let outgoing else { return }
        do {
            try session.send(outgoing, toPeers: [peer], with: .reliable)
        } catch {
            onMain { self.state = .failed("Couldn't send your card: \(error.localizedDescription)") }
        }
    }

    private func onMain(_ work: @escaping () -> Void) { DispatchQueue.main.async(execute: work) }
}

extension NearbyExchange: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        switch state {
        case .connected:
            send(to: peerID)
        case .notConnected:
            onMain {
                if case .connecting = self.state { self.state = .failed("\(peerID.displayName) didn't connect. Try again side by side.") }
            }
        default:
            break
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        onMain {
            self.received.append(data)
            self.state = .swapped(peerID.displayName)
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension NearbyExchange: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        onMain { self.invitation = (peerID, invitationHandler) }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        onMain { self.state = .failed("Nearby sharing is off: \(error.localizedDescription)") }
    }
}

extension NearbyExchange: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        onMain {
            if !self.peers.contains(where: { $0.id == peerID }) { self.peers.append(Peer(id: peerID)) }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        onMain { self.peers.removeAll { $0.id == peerID } }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        onMain { self.state = .failed("Nearby sharing is off: \(error.localizedDescription)") }
    }
}
