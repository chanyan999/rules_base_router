import Foundation

@main
enum WhitelistTests {
    static func main() throws {
        try legacyMigration()
        try missingExitKeepsDrafts()
        try persistenceKeepsEditingState()
        try backwardCompatibleDecodeWithoutGroups()
        try groupRoutingAndActiveExitDeletion()
        print("Unified whitelist legacy migration, group routing, active exit deletion and persistence tests passed")
    }
    private static func profile() -> SavedProfile {
        SavedProfile(id: "existing-keychain-id", name: "Japan", summary: ProfileSummary(endpointHost: "jp.example.com", endpointPort: 51820, addresses: ["10.1.0.2/32"], dns: ["1.1.1.1"], mtu: 1400, hasIpv6: false))
    }
    private static func legacyMigration() throws {
        var policy = RoutingPolicy()
        policy.mode = "full"
        policy.apps = [AppRule(id: "app-1", name: "Browser", path: "/Applications/Browser.app", enabled: false, identities: []),
                       AppRule(id: "app-2", name: "Browser", path: "/Applications/Other Browser.app", enabled: true, identities: [])]
        policy.domains = [DomainRule(id: "domain-1", domain: "example.com", enabled: true)]
        let migrated = WhitelistDocument.migrated(profile: profile(), policy: policy, dnsVia: "vpn", dnsStrategy: "ipv4_only")
        assert(migrated.profiles.count == 1)
        assert(migrated.profiles[0].keychainID == "existing-keychain-id")
        assert(migrated.profiles[0].profilePath == nil)
        assert(migrated.preferredExitID == "vpn")
        assert(migrated.defaultVia == "vpn" && migrated.dnsVia == "vpn" && migrated.dnsStrategy == "ipv4_only")
        assert(migrated.rules.map(\.id) == ["app-1", "app-2", "domain-1"])
        assert(migrated.rules.map(\.enabled) == [false, true, true])
        assert(migrated.rules[0].match.apps == ["/Applications/Browser.app"])
        assert(migrated.rules[1].name == "Browser (2)")
        assert(migrated.rules[2].match.domainSuffixes == ["example.com"])
        assert(migrated.rules.allSatisfy { $0.via == "vpn" })
        let config = migrated.engineConfig(profilePaths: ["vpn": "/protected/profile.conf"])
        let rules = (config["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        assert(rules.count == 2, "Disabled legacy rules must stay disabled after migration")
        assert((config["vpns"] as! [String: [String: String]])["vpn"]?["wireguard_config"] == "/protected/profile.conf")
    }
    private static func missingExitKeepsDrafts() throws {
        var policy = RoutingPolicy()
        policy.mode = "full"
        policy.apps = [AppRule(name: "Example", path: "/Applications/Example.app", identities: [])]
        policy.domains = [DomainRule(domain: "example.com")]
        let migrated = WhitelistDocument.migrated(profile: nil, policy: policy, dnsVia: "vpn")
        assert(migrated.profiles.isEmpty && migrated.preferredExitID.isEmpty)
        assert(migrated.defaultVia == "direct" && migrated.dnsVia == "direct")
        assert(migrated.rules.count == 2 && migrated.rules.allSatisfy { !$0.enabled })
        assert(migrated.rules[0].match.apps == ["/Applications/Example.app"])
        assert(migrated.rules[1].match.domainSuffixes == ["example.com"])
    }
    private static func persistenceKeepsEditingState() throws {
        let document = WhitelistDocument(profiles: [VPNExit(id: "japan", name: "Japan", profilePath: "/profiles/japan.conf")],
            rules: [WhitelistRule(id: "rule-id", name: "Browser websites", enabled: false, via: "japan",
                match: WhitelistMatch(apps: ["/Applications/Browser.app"], processNames: ["Helper"], domains: ["exact.example"], domainSuffixes: ["example.com"], ipCIDRs: ["203.0.113.0/24"]))],
            dnsVia: "japan", dnsStrategy: "ipv4_only", dnsServer: "1.1.1.1", defaultVia: "direct", preferredExitID: "japan")
        let encoded = try JSONEncoder().encode(document)
        let restored = try JSONDecoder().decode(WhitelistDocument.self, from: encoded)
        assert(restored == document)
        assert(restored.rules[0].match.hasApplications && restored.rules[0].match.hasDestinations)
        assert(restored.rules[0].match.summary.contains("只限"))
        assert(!String(data: encoded, encoding: .utf8)!.contains("private_key"))
        assert(restored.preferredExit?.id == "japan")
    }

    private static func backwardCompatibleDecodeWithoutGroups() throws {
        let oldJSON = Data(#"""
        {
          "profiles": [{"id": "jp", "name": "Japan", "profilePath": "/profiles/jp.conf", "endpoint": "jp.example.com"}],
          "rules": [{"id": "r1", "name": "Chrome", "enabled": true, "via": "jp", "match": {"apps": ["/Applications/Google Chrome.app"], "process_names": [], "domains": [], "domain_suffixes": [], "ip_cidrs": []}}],
          "dnsVia": "jp",
          "dnsStrategy": "auto",
          "dnsServer": "",
          "defaultVia": "direct",
          "preferredExitID": "jp"
        }
        """#.utf8)
        let decoded = try JSONDecoder().decode(WhitelistDocument.self, from: oldJSON)
        assert(decoded.groups.isEmpty)
        assert(decoded.rules.count == 1 && decoded.rules[0].groupID == nil)
        assert(decoded.effectiveVia(for: decoded.rules[0]) == "jp")
        assert(decoded.usesAnyVPNExit)
    }

    private static func groupRoutingAndActiveExitDeletion() throws {
        var doc = WhitelistDocument(
            profiles: [
                VPNExit(id: "jp", name: "Japan", profilePath: "/profiles/jp.conf"),
                VPNExit(id: "us", name: "USA", profilePath: "/profiles/us.conf")
            ],
            groups: [
                RuleGroup(id: "g_work", name: "Work", via: "jp"),
                RuleGroup(id: "g_ai", name: "AI", via: "us")
            ],
            rules: [
                WhitelistRule(id: "r1", name: "Slack", enabled: true, via: "direct", groupID: "g_work", match: WhitelistMatch(apps: ["/Applications/Slack.app"])),
                WhitelistRule(id: "r2", name: "Portal", enabled: true, via: "jp", groupID: "g_work", match: WhitelistMatch(domainSuffixes: ["corp.example"])),
                WhitelistRule(id: "r3", name: "Claude", enabled: true, via: "direct", groupID: "g_ai", match: WhitelistMatch(domainSuffixes: ["claude.ai"])),
                WhitelistRule(id: "r4", name: "StandaloneJP", enabled: true, via: "jp", groupID: nil, match: WhitelistMatch(apps: ["/Applications/Safari.app"]))
            ],
            dnsVia: "jp",
            dnsStrategy: "auto",
            dnsServer: "",
            defaultVia: "jp",
            preferredExitID: "jp"
        )

        // Grouped items use group.via; standalone items use rule.via.
        let initialRules = (doc.engineConfig()["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        assert(initialRules.map { $0["via"] as! String } == ["jp", "jp", "us", "jp"])

        // Switching a group's config updates all members in that group at once.
        doc.groups[0].via = "us"
        let switchedRules = (doc.engineConfig()["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        assert(switchedRules.map { $0["via"] as! String } == ["us", "us", "us", "jp"])
        doc.groups[0].via = "jp"

        // Deleting an in-use VPN exit switches affected groups, standalone rules, defaultVia, and dnsVia to direct.
        doc.removeVPNExit("jp")
        assert(doc.profiles.map(\.id) == ["us"])
        assert(doc.preferredExitID == "us")
        assert(doc.groups[0].via == "direct")
        assert(doc.groups[1].via == "us")
        assert(doc.rules[1].via == "direct") // underlying fallback also sanitized
        assert(doc.rules[3].via == "direct") // standalone rule jumped to direct
        assert(doc.defaultVia == "direct" && doc.dnsVia == "direct")
        assert(doc.usesAnyVPNExit) // "us" is still used by g_ai

        let afterFirstDelete = (doc.engineConfig()["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        assert(afterFirstDelete.map { $0["via"] as! String } == ["direct", "direct", "us", "direct"])

        // Deleting the last remaining active VPN exit leaves all groups and rules on direct.
        doc.removeVPNExit("us")
        assert(doc.profiles.isEmpty && doc.preferredExitID.isEmpty)
        assert(!doc.usesAnyVPNExit)
        let afterAllDeleted = (doc.engineConfig()["routing"] as! [String: Any])["rules"] as! [[String: Any]]
        assert(afterAllDeleted.allSatisfy { ($0["via"] as? String) == "direct" })

        // Deleting a group preserves its member rules as standalone rules.
        doc.removeGroup("g_work")
        assert(doc.groups.map(\.id) == ["g_ai"])
        assert(doc.rules[0].groupID == nil && doc.rules[1].groupID == nil)
        assert(doc.rules.count == 4)
    }
}
