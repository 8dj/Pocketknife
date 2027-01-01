import Foundation

/// Companies that follow people across apps. An app talking to one of their addresses is probably reporting to it.
enum Trackers {
    static let hosts = [
        "googleads.g.doubleclick.net", "pagead2.googlesyndication.com", "www.googleadservices.com", "app-measurement.com",
        "firebaselogging-pa.googleapis.com", "an.facebook.com", "analytics.tiktok.com", "log.byteoversea.com",
        "t.appsflyer.com", "events.appsflyer.com", "inapps.appsflyer.com", "app.adjust.com", "app.adjust.io", "api2.branch.io",
        "api.mixpanel.com", "api2.amplitude.com", "cdn.segment.com", "api.segment.io", "ms.applovin.com", "d.applovin.com",
        "rt.applovin.com", "auction.unityads.unity3d.com", "publisher-config.unityads.unity3d.com", "ads.mopub.com",
        "config.ads.vungle.com", "events.ads.vungle.com", "live.chartboost.com", "ads.pubmatic.com", "b.scorecardresearch.com",
        "sb.scorecardresearch.com", "data.flurry.com", "logs.ironsrc.mobi", "outcome-ssp.supersonicads.com", "control.kochava.com",
        "ads.inmobi.com", "config.inmobi.com", "sdk.iad-03.braze.com", "api.singular.net", "sdk-api-v1.singular.net",
        "ads-api.twitter.com", "analytics.pinterest.com", "tr.snapchat.com", "bat.bing.com", "c.clarity.ms", "ib.adnxs.com",
        "fastlane.rubiconproject.com", "x.bidswitch.net", "cm.g.doubleclick.net", "ade.googlesyndication.com"
    ]

    /// Ordinary services from the same companies. They share addresses with their trackers now and then.
    static let ordinaryHosts = [
        "www.google.com", "www.youtube.com", "youtubei.googleapis.com", "www.gstatic.com", "fonts.gstatic.com", "play.googleapis.com",
        "oauth2.googleapis.com", "www.facebook.com", "www.instagram.com", "i.instagram.com", "g.whatsapp.net", "api.twitter.com",
        "x.com", "www.tiktok.com", "www.snapchat.com", "www.bing.com", "login.live.com", "www.pinterest.com", "www.apple.com",
        "gateway.icloud.com", "www.cloudflare.com", "one.one.one.one"
    ]

    /// Companies that do nothing but ads and tracking, so everything under their name counts.
    private static let domains: Set<String> = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "app-measurement.com", "appsflyer.com", "appsflyersdk.com", "adjust.com", "adjust.io",
        "branch.io", "mixpanel.com", "amplitude.com", "segment.com", "segment.io", "applovin.com", "applvn.com", "unityads.unity3d.com", "vungle.com", "chartboost.com",
        "pubmatic.com", "scorecardresearch.com", "flurry.com", "ironsrc.mobi", "supersonicads.com", "supersonic.com", "kochava.com", "inmobi.com", "singular.net",
        "braze.com", "clarity.ms", "adnxs.com", "rubiconproject.com", "bidswitch.net", "criteo.com", "taboola.com", "outbrain.com", "moloco.com", "liftoff.io",
        "pangle.io", "pangleglobal.com", "smaato.net", "mopub.com", "adcolony.com", "tapjoy.com", "digitalturbine.com", "fyber.com", "casalemedia.com", "openx.net"
    ]

    static func isTracker(_ host: String) -> Bool {
        if hosts.contains(host) { return true }
        let parts = host.split(separator: ".")
        return parts.indices.contains { domains.contains(parts[$0...].joined(separator: ".")) }
    }

    /// Which tracker each address belongs to. Addresses that an ordinary service also uses prove nothing.
    static func addresses(trackers: [(host: String, addresses: [String])], ordinary: Set<String>) -> [String: String] {
        var owners: [String: String] = [:]
        for (host, addresses) in trackers {
            for address in addresses where !ordinary.contains(address) && owners[address] == nil { owners[address] = host }
        }
        return owners
    }
}

enum HostName {
    /// "lb-140-82-121-4-fra.github.com" says more as "github.com".
    static func short(_ name: String) -> String {
        let parts = name.split(separator: ".").map(String.init)
        guard parts.count > 2 else { return name }
        let isShortSuffix = parts[parts.count - 1].count == 2 && parts[parts.count - 2].count <= 3
        let site = parts.suffix(isShortSuffix ? 3 : 2).joined(separator: ".")
        return owners[site] ?? site
    }

    /// The companies behind the names of big data centers.
    private static let owners = [
        "1e100.net": "Google", "googleusercontent.com": "Google Cloud", "amazonaws.com": "Amazon’s servers",
        "cloudfront.net": "Amazon’s servers", "akamaitechnologies.com": "Akamai’s servers", "akamaiedge.net": "Akamai’s servers",
        "fbcdn.net": "Meta", "facebook.com": "Meta", "apple.com": "Apple", "aaplimg.com": "Apple", "icloud.com": "iCloud",
        "fastly.net": "Fastly’s servers", "msedge.net": "Microsoft", "microsoft.com": "Microsoft"
    ]
}
