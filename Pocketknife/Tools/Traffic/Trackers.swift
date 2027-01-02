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
}
