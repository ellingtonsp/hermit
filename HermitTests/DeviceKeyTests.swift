import Foundation
import Testing
@testable import Hermit

@Suite struct DeviceKeyTests {
    @Test func aPairingWithADeviceKeyCarriesNoProfileKeys() throws {
        let json = #"{"url": "https://mac.example", "device": "ab12", "token": "hd_x", "bots": [{"profile": "default"}, {"profile": "family"}]}"#
        let code = try JSONDecoder().decode(PairingCode.self, from: Data(json.utf8))
        #expect(code.token == "hd_x")
        #expect(code.device == "ab12")
        #expect(code.bots.map(\.profile) == ["default", "family"])
        #expect(code.bots.allSatisfy { $0.key == nil })
    }

    @Test func anOlderBridgesPairingStillReads() throws {
        let json = #"{"url": "https://mac.example", "bots": [{"profile": "default", "key": "k"}]}"#
        let code = try JSONDecoder().decode(PairingCode.self, from: Data(json.utf8))
        #expect(code.token == nil)
        #expect(code.bots.first?.key == "k")
    }

    @Test func aKeyGivenToADeviceAlreadyPairedHasNoAddress() throws {
        let code = try JSONDecoder().decode(PairingCode.self, from: Data(#"{"device": "ab12", "token": "hd_x", "bots": []}"#.utf8))
        #expect(code.url.isEmpty)
        #expect(code.token == "hd_x")
    }

    @Test func theFirstTerminalDeviceIsChosenAtTheComputer() throws {
        func keys(_ approving: Bool, _ allowed: Bool) throws -> DeviceKeys {
            let json = #"{"only": false, "terminalApproving": \#(approving), "devices": [{"id": "a", "this": true}, {"id": "b", "this": false, "terminal": \#(allowed)}]}"#
            return try JSONDecoder().decode(DeviceKeys.self, from: Data(json.utf8))
        }
        #expect(try keys(false, false).terminalNeedsSetup)
        // Another device is allowed, so that one can allow this one: nothing to do at the computer.
        #expect(try !keys(false, true).terminalNeedsSetup)
        // An older bridge still lets the first device allow itself, and says so.
        #expect(try !keys(true, false).terminalNeedsSetup)
        #expect(DeviceKeys.terminalSetupCommand == "hermes hermit setup --terminal")
    }

    @Test func theFirstComputerDeviceIsChosenAtTheComputer() throws {
        func keys(_ approving: String, _ allowed: Bool) throws -> DeviceKeys {
            let json = #"{"only": false\#(approving), "devices": [{"id": "a", "this": true}, {"id": "b", "this": false, "computer": \#(allowed)}]}"#
            return try JSONDecoder().decode(DeviceKeys.self, from: Data(json.utf8))
        }
        #expect(try keys(#", "computerApproving": false"#, false).computerNeedsSetup)
        #expect(try !keys(#", "computerApproving": false"#, true).computerNeedsSetup)
        #expect(try !keys(#", "computerApproving": true"#, true).computerNeedsSetup)
        // An older bridge allows every device with a key, so there's nothing to set up.
        #expect(try !keys("", false).computerNeedsSetup)
        #expect(DeviceKeys.computerSetupCommand == "hermes hermit setup --computer")
    }

    @Test func theFirstSendingDeviceIsChosenAtTheComputer() throws {
        func keys(_ approving: String, _ allowed: Bool) throws -> DeviceKeys {
            let json = #"{"only": false\#(approving), "devices": [{"id": "a", "this": true}, {"id": "b", "this": false, "mail": \#(allowed)}]}"#
            return try JSONDecoder().decode(DeviceKeys.self, from: Data(json.utf8))
        }
        #expect(try keys(#", "mailApproving": false"#, false).mailNeedsSetup)
        #expect(try !keys(#", "mailApproving": false"#, true).mailNeedsSetup)
        #expect(try !keys("", false).mailNeedsSetup)
    }

    @Test func theSwitchSaysWhetherAnythingStillUsesTheSharedKeys() throws {
        func said(_ fields: String, now: Double = 1_000_000) throws -> String? {
            try JSONDecoder().decode(DeviceKeys.self, from: Data(#"{"only": false, "devices": []\#(fields)}"#.utf8))
                .sharedUse(now: Date(timeIntervalSince1970: now))
        }
        #expect(try said("") == nil)
        #expect(try said(#", "sharedSince": 999000"#) == nil)
        #expect(try said(#", "sharedSince": 500000"#)?.contains("safe to turn on") == true)
        #expect(try said(#", "sharedSince": 500000, "sharedSeen": 900000"#)?.contains("last used the shared keys") == true)
    }

    @Test func aDevicesRequestsGoThroughTheBridge() async throws {
        // The demo's made-up Mac answers the same paths either way, so this only shows where a request goes.
        let direct = HermesAPI(baseURL: URL(string: "https://mac.example:8444")!, profile: "family", key: "k")
        let device = HermesAPI(baseURL: URL(string: "https://mac.example:8444")!, profile: "family", key: "hd_x", viaBridge: true)
        #expect(direct.address(of: "/v1/capabilities") == "https://mac.example:8444/p/family/v1/capabilities")
        #expect(device.address(of: "/v1/capabilities") == "https://mac.example:8444/app/hermes/family/v1/capabilities")
        let main = HermesAPI(baseURL: URL(string: "https://mac.example:8444/")!, profile: "default", key: "hd_x", viaBridge: true)
        #expect(main.address(of: "/api/sessions") == "https://mac.example:8444/app/hermes/default/api/sessions")
    }
}
