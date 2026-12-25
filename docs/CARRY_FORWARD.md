# CinaVault iOS Carry-Forward Registry

Every release must retain these capabilities unless the owner explicitly approves removal and replacement validation is merged with the change.

## Premium mobile parity

- HTTPS-only communication with the CinaVault Premium Windows server.
- Apple Keychain storage for the authenticated mobile session.
- Opaque remote media keys; server paths and provider credentials never enter client models.
- Authenticated library, artwork, metadata, playback, AirPlay, and Google Cast access.
- Stable media-key reconciliation after every refresh so enriched metadata and posters update the visible media card and current selection.
- HF token ownership remains in the Windows secure store; iOS displays only server-reported readiness.
- Metadata provider readiness is synchronized from Windows at startup and after remote control actions.
- AI Autopilot actions refresh the library and preserve the current media context.
- Windows reference paired to v2.1.7-beta-7 (main 2a7638dd); the iOS bundle remains 1.0.3 (1003), simulator-only. The Phase 7 skin family shipping in Beta 7 Build 219 is ported natively: Aurum Noir default, Neon Dynasty and Aurora Royale selectable, previous look preserved as Spatial Neon. Platform-set green rule: nothing counts as green until ALL OS versions are greenlit through publish and release; iOS green alone does not make the set green, and any Windows change left unported must stay explicitly flagged as left behind.

## Change policy

- No registered capability may be removed or weakened unless the repository owner explicitly requests its removal.
- Build-to-build changes must preserve all prior contracts and regression gates.
- Fix the implementation or environment; never delete functionality merely to make a build pass.
- Windows Premium is the credential and metadata authority for Android and iOS parity.
