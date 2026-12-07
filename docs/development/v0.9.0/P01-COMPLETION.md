# AeroScience v0.9.0 · P01 completion

**Checkpoint:** Technical research, architecture audit and scientific feasibility. **Branch:** `dev/0.9.0`. **Accepted base:** published [v0.8.2 Beta 1](https://github.com/JustSeanC/AeroScience/releases/tag/v0.8.2-beta.1), `60fb987052fd5cd308125c2616b6e9a6fc502009`. The new branch was created at that exact source. Remote `main` was 15 commits behind the accepted base at initialization. P01 changes are research, reporting and isolated experiments.

## Deliverables

| Area | P01 result and link |
|---|---|
| Product scope | Owner-approved [v0.9.0 product design](PRODUCT-DESIGN.md). Preserves all seven mission families, independent guided/custom, Universal/Realistic and operating modes, and the v0.8.2 workspace structure. |
| Simulator weather and native radar | [MSFS and X-Plane matrices](../../research/v0.9.0-p01-simulator-weather.md) cover live/custom weather candidates, exact interfaces, units, coordinate reference, numerical and rendered radar differences, deprecated APIs and actual qualification gates. |
| Scientific sources and mission families | [Atmospheric sources, dropsondes, hurricane research, imaging, wildfire, ocean, environment and radar](../../research/v0.9.0-p01-scientific-feasibility.md), with bounded genuine-data and offline simulation results. |
| Baseline reuse and migration | [v0.8.2 source audit](../../research/v0.9.0-p01-architecture-audit.md) maps existing components to extensions, dependencies, upgrade risks and checkpoints. |
| Toolbar and live visualization | [Capability-driven toolbar and shared visual projections](../../research/v0.9.0-p01-toolbar-visualization.md), including command ownership, compatibility, view budgets and design sketches. |
| Simulator switching | [P02 runtime switching design](../../research/v0.9.0-p01-simulator-switching.md), including exclusive source ownership, active-session guards, failures, reconnection, preferences and preserved offline access. |
| Community science | [Sharing assessment](../../research/v0.9.0-p01-community-science.md), with portable and organization reuse, distinct public catalog decision, privacy, moderation, storage/deletion and imported origin. |
| Research and next work | [Research reproduction and SDK follow-up](../../research/v0.9.0-p01.md), [dependency plan](IMPLEMENTATION-PLAN.md), and [capability categories and unresolved risks](BACKLOG.md). |

## Decision and evidence

| Finding | Evidence level | Consequence |
|---|---|---|
| Existing AeroScience selects one provider and freezes it for the companion process | Verified against published source, provider/mission policy and compatibility fixtures | P02 can add a single serialized switch owner around the existing adapters and preserve the shared science workspace. |
| MSFS aircraft-local weather, camera-local smoke and legacy requests | Official documentation, installed SDK and existing source mappings. Current live/custom per-channel behavior not tested. | Preserve separate scopes, qualify candidates and leave arbitrary-position native MSFS weather unsupported with current interfaces. |
| MSFS weather renderer | Official documentation and installed MapView header. Standalone classic JS compiled and synthetic mock host demonstrated. Native research SPB and genuine profile not tested. | Prove actual toolbar host, weather output, controls, closure, bridge coexistence and resource use. No verified calibrated MSFS radar-bin or Doppler endpoint. |
| X-Plane `RADR` and independent location | Official protocol and plugin API documentation. Synthetic packed Windows records demonstrated. Actual UDP packets, current wiring and per-build behavior not tested. | Keep potential numerical column ratios separate from calibrated reflectivity or altitude-specific weather. Optional local plugin remains a later experiment. |
| External atmospheric dataset access and field math | Genuine NOAA GFS subset retrieved and decoded. Independent 4D sampling, pause, missing-data and probe lifecycle exercised on synthetic fixtures. | Develop a bounded provider/field qualification lane. Pin model and time and retain synthetic versus genuine evidence distinctions. |
| Imagery, environmental products and sharing | Documented source options and repository reuse audit. Native camera pixels, automatic image acquisition, validated water probes, public catalog and public hosting unresolved. | Start with defensible coverage and source-qualified derived studies. Gate adoption and redistribution explicitly. |

## Test boundary

The broader Standard run started before the complete briefing arrived. It was cancelled after the new focused-validation constraint was received, before its browser phase. Its partial logs were retained. There was no complete Standard receipt or pass claim. The cancelled run’s test processes had exited and its verified scratch directory was removed.

Genuine MSFS and X-Plane live/custom observations, toolbar proof, real RADR capture, external provider adoption and validated field/sonde parameters are outstanding. The separate MSFS research project has an isolated build procedure. P01 installs no experimental packages, publishes no release, adds no production feature and does not start P02.

## Recommended P02

Implement exclusive in-process simulator ownership and explicit idle-only switching. Keep the existing adapters, mission/collection authority, storage, archive provenance and offline workspaces. Prove safe transitions and preference recovery even when both simulators are running, the target is unavailable, an old callback arrives late, or recording and switching contend. Track genuine installed qualification separately. [P02 design](../../research/v0.9.0-p01-simulator-switching.md)
