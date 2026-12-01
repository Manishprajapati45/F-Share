# Local Network (mDNS / DNS-SD) Platform Notes

Service type: `_fileshare._tcp` (RFC 6762 / RFC 6763)

## 1. Platform Permission & Entitlement Status

| Platform | Status | Requirements Configured |
| --- | --- | --- |
| **macOS** | Configured | `NSLocalNetworkUsageDescription` + `NSBonjourServices` (`_fileshare._tcp`) in `macos/Runner/Info.plist`; `com.apple.security.network.client` & `com.apple.security.network.server` in `DebugProfile.entitlements` and `Release.entitlements`. |
| **iOS** | Configured | `NSLocalNetworkUsageDescription` + `NSBonjourServices` (`_fileshare._tcp`) in `ios/Runner/Info.plist`. Note: iOS suspends background sockets rapidly; active transfers should remain foregrounded. |
| **Android** | Configured | `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, and `NEARBY_WIFI_DEVICES` (`usesPermissionFlags="neverForLocation"`) in `AndroidManifest.xml`. |
| **Windows** | Supported via Bonsoir | First local listener launch triggers a Windows Defender Firewall prompt; users must allow Private Networks. |
| **Linux** | Supported via Avahi | Requires `avahi-daemon` running and UDP port `5353` open in UFW/firewalld. |
| **Web** | Unsupported | Browser sandboxes forbid raw UDP multicast (mDNS) and local HTTPS servers; UI displays clear fallback to Cloud Transfer. |

## 2. Operational Edge Cases
- **Guest Wi-Fi / AP Client Isolation:** Public/hotel/campus Wi-Fi often drops multicast UDP `5353` and blocks peer-to-peer LAN IP connections. In Hybrid mode, the app informs the user and recommends Cloud Transfer rather than silently uploading files to the cloud.
- **Sleep / Wake & IP Changes:** Stopping and restarting `LocalDiscoveryService` re-registers the Bonjour/NSD service with the current LAN interface IP.
