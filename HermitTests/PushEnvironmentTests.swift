import Testing
@testable import Hermit

struct PushEnvironmentTests {
    @Test func developmentProfileUsesSandbox() {
        #expect(PushEnvironment.isDevelopment(profile: "<key>aps-environment</key>\n\t\t<string>development</string>"))
    }

    @Test func productionProfileDoesNot() {
        #expect(!PushEnvironment.isDevelopment(profile: "<key>aps-environment</key>\n\t\t<string>production</string>"))
    }

    @Test func profileWithoutPushDoesNot() {
        #expect(!PushEnvironment.isDevelopment(profile: "<key>get-task-allow</key><true/>"))
    }
}
