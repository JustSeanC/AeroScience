# AeroScience v0.9.0 · Airborne Science & Exploration

The owner approved this product direction for v0.9.0. P01 is the research, architecture audit and bounded feasibility checkpoint. The historical [scope inventory](../../roadmap/v0.9.0-scope.md), [future science architecture](../../roadmap/v0.7.0-future-science-architecture.md) and [technical research](../../roadmap/v0.7.0-technical-research.md) remain historical records. The build base is published v0.8.2 Beta 1, `60fb987052fd5cd308125c2616b6e9a6fc502009`.

## Pilot experience

Explain through design. Keep the v0.8.2 separation between Missions, My Research, Current Flight, Results & History, Organizations, and Scientific Library. On a guided mission, offer a concrete objective, a survey pattern or locations, suggested instruments and a visible readiness check. The pilot can customize the same plan, payload, triggers and objectives without moving to a separate platform. Preserve linked cards, templates, historical routes and independently evaluated results. [v0.8.2 information architecture](../../roadmap/v0.8.2-information-architecture.md)

| Choice | Pilot-facing behavior |
|---|---|
| Guided or Custom | Guided is the entry point. Custom exposes independent planning, objectives, payload and sampling conditions. Both use the same planner, recorder, collection controls and evidence. |
| Universal or Realistic | Universal simplifies operation. Realistic adds applicable inventory, calibration, warm-up, readiness, constraints, modeled equipment power and data storage, optional simulated failures and stated uncertainty. These affect scientific equipment behavior inside AeroScience. |
| Manual, Assisted or Automatic | Set separately per instrument. Manual uses a pilot command. Assisted surfaces a due action and asks for authorization. Automatic uses the same authorization path after the pilot arms the plan and may be paused, cancelled or overridden. |

The three choices are independent. Guided is scientifically capable, including a Realistic automatic experiment. Custom can use Universal and Manual. Show unavailable measurements as a concise state with a recoverable action where one exists. Present detail about assumptions, units, lineage and exclusions at the affected reading or result. Preserve native aircraft controls, payload, weather and electrical state across each choice.

## Simulator continuity

One desktop and browser experience supports MSFS 2024 and X-Plane 12. The planner, Library, research and templates, Results & History, and organization connections are shared. Persist simulator and connection provenance on each flight and science session. The user can switch source in Settings with AeroScience running. During recording or collection, show the activity that must be explicitly ended. Paused or held activity still owns its source. Source switching preserves saved work and runs through a single telemetry owner.

The MSFS in-flight toolbar should show guidance, progress, acquisition controls, probe inventory, calibration and readiness, live instrument readings, maps and compact previews. Desktop/browser provides the equivalent supported actions and more detailed plots and previews. The native X-Plane panel remains deferred. Recorder and instrument lifecycles remain independent of views. Closing a view returns its rendering resources while collection continues.

## Scientific sources and products

Use actual simulator-reported observations, simulator-native visualization, explicit external datasets and models, modeled instruments and transparent derivations. Identify the production path for each measurement. Native weather live and custom scenarios can use the qualified simulator-reported source. Historical weather and independent external fields are selectable research scenarios with their own time and source identity. When sources are incompatible or absent, show the mismatch or coverage gap and keep the respective results separate. Simulator pause, rate changes, reset, and network loss require explicit acquisition state.

Examples of live displays to qualify include weather visualization, profiles and probe trajectories, multiple active probes, timelines, coverage, instrument readings, imaging previews and LiDAR point previews. Compact displays can prioritize instrument state and next actions. Detailed products retain full axes, time and spatial references, quality, uncertainty and source lineage. Recording, evaluation and display consume the same durable identities. A rendered image is a visual product with different evidence privileges from a numerically sampled field.

## Mission family inventory

| Family | v0.9.0 research direction | Qualification gate |
|---|---|---|
| Atmospheric research | Reconnaissance, flight-level transects and profiles, and independent modeled probes | Verify available channels, fresh pose and clocks, field coverage at probe positions and pressure/height semantics. Grade turbulence proxies only under a supported method. |
| Hurricane and severe weather | Guided and custom storm-relative patterns, profiles, sondes, comparisons and multi-flight analysis | Pin storm track/time, distinct simulator context and matching field. Demonstrate the supported spatial and temporal scale before claiming storm structure. |
| Scientific aerial imaging | Camera survey plans, imagery/footprint/overlap, georeferencing and retained products | Qualify a documented acquisition path and legal use. Until then, support planned geometry and explicitly sourced imagery as separate products. |
| Wildfire research | Thermal and multispectral comparisons, smoke observations, burn mapping and repeat visits | Distinguish camera-local smoke fractions, modeled smoke, satellite hotspots, burn products and thermal units. Validate proprietary and external source access separately. |
| Ocean science | Coastal and offshore transects, surface and temperature observations | Qualify dated surface temperature and sea-state sources, land masks and vertical semantics. An ocean surface product does not establish a subsurface measurement. |
| Environmental monitoring | Land cover, ecosystems, pollution context and repeated surveys | Require compatible acquisition, class/units, cloud and quality masks, resolution and time before evaluating change. |
| Airborne radar | Native view when supported, documented numerical simulator output where available, and separately modeled products | Verify toolbar host and resource lifecycle. Keep rendered images, ratios, calibrated quantities and external derivatives as distinct evidence. |

The feasibility gates qualify particular products, while the seven families stay in the scope inventory. [Community science research](../../research/v0.9.0-p01-community-science.md) considers portable packages, organization galleries and an optional public catalog independently. Postflight, opt-in submitted campaign evidence can support cross-flight comparisons. Public discovery or sharing under #34 requires its own authorization. Solar-eclipse research under #30 remains post-1.0. [Issue #34](https://github.com/JustSeanC/AeroScience/issues/34) · [Issue #30](https://github.com/JustSeanC/AeroScience/issues/30)

## Proposed implementation order for approval

1. Freeze additive source, clock and product evidence contracts with original archive and submission fixtures. Define the simulator switch lock and prove one authoritative source through fault/restart cases.
2. Qualify read-only MSFS/X-Plane observations and rendering. Validate the external field and storage path with bounded real data. Keep separate gates for source coverage and UI rendering.
3. Qualify one atmospheric mission using the shared planner, automatic authority and independent field/probe to establish the complete evidence path. Add storm-relative planning and supported radar views against the same contracts.
4. Qualify the available imaging and environmental pathways. Add concise partial-capability states and take performance measurements before setting release targets or ordering feature delivery.

The [P01 research handoff](../../research/v0.9.0-p01.md) records the findings. The [implementation plan](IMPLEMENTATION-PLAN.md) records the proposed sequence. Subsequent production work requires separate authorization.
