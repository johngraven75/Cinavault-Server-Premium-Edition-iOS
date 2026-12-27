# CinaVault Server Premium Edition iOS

CinaVault Premium iOS v1.0.3 Pre-Beta Build 103. The release workflow publishes a
clearly labeled, unsigned iOS Simulator TEST application with SHA-256 checksum
and installation notes. Physical-device and App Store distribution still
requires Apple signing credentials and provisioning.

Windows pairing: this iOS build pairs to Windows CinaVault-Premium
v2.1.7-beta-7 (main commit 2991d7e8); see docs/platform-parity.json and
Settings > Platform parity for what Beta 7 carries over and what remains
explicitly left behind. The iOS bundle identity is unchanged by that pairing.

## Current status (2026-12-01)

- The performance pass (PR #12) is merged to `main`: artwork caching,
  faster search and sort, refresh coalescing, player reuse, and a cast
  grant cache.
- DLNA casting is designed but not yet implemented in this edition; it
  is pending owner decisions on App Transport Security / local-network
  access and on the iOS multicast entitlement.
