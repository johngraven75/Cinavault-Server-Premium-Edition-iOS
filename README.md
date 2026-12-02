# CinaVault Server Premium Edition iOS

CinaVault Premium iOS v1.0.3 Pre-Beta Build 103. The release workflow publishes a
clearly labeled, unsigned iOS Simulator TEST application with SHA-256 checksum
and installation notes. Physical-device and App Store distribution still
requires Apple signing credentials and provisioning.

## Current status (2026-12-01)

- The performance pass (PR #12) is merged to `main`: artwork caching,
  faster search and sort, refresh coalescing, player reuse, and a cast
  grant cache.
- DLNA casting is designed but not yet implemented in this edition; it
  is pending owner decisions on App Transport Security / local-network
  access and on the iOS multicast entitlement.
