import Foundation
import WhoopProtocol

// Result types of the calculations, taken from NOOP Forge's WhoopStore without its database.

/// One cached sleep session pulled from the server's /v1/sleep. Natural key (deviceId, startTs).
/// `stagesJSON` is the verbatim JSON array of stage segments ([{start,end,stage}]) — stored as a
/// string so the cache stays schema-agnostic about the staging shape.
public struct CachedSleepSession: Equatable, Codable, Sendable {
    public let startTs: Int          // unix seconds
    public let endTs: Int            // unix seconds
    public let efficiency: Double?
    public let restingHr: Int?
    public let avgHrv: Double?
    public let stagesJSON: String?
    /// True once the user has hand-corrected this session's wake/sleep bounds. The recompute/import
    /// upsert preserves an edited session's `endTs`/`stagesJSON` instead of overwriting them with the
    /// strap-detected values (see `upsertSleepSessions`). Defaults false so every cache/recompute path
    /// that doesn't know about edits keeps producing un-edited rows.
    public let userEdited: Bool
    /// The user's hand-corrected sleep ONSET, or nil when the onset wasn't edited. `startTs` remains the
    /// immutable detected key; display + re-staging use `effectiveStartTs`. (#318)
    public let startTsAdjusted: Int?
    /// The onset to display / stage from: the user's correction if present, else the detected `startTs`.
    public var effectiveStartTs: Int { startTsAdjusted ?? startTs }
    /// True when this night's on-device staging ran on SPARSE motion coverage (`SleepStager.isGravitySparse`
    /// — the same signal that downgrades Rest confidence, #345). A sparse night is unreliable and can
    /// UNDER-detect: the gravity-only spine fragments and the sub-60-min pieces are dropped, so a real ~8h
    /// night can collapse to ~1h. The UI reads this to caption "sleep may be incomplete" honestly instead
    /// of presenting the short total as fact. nil for imported nights and pre-migration rows (unknown, not
    /// flagged). Set per session to the DAY's value; only NOOP-computed nights populate it. Byte-parity twin.
    public let stagingSparse: Bool?
    /// Which device's row this is, when the read that produced it knew.
    ///
    /// The Kotlin `SleepSession` entity has carried `deviceId` all along; this type never did, so a caller
    /// holding a block had no way to say where it came from and had to ask the store which device owned it,
    /// once per block. That probe is the expensive half of the Sleep screen's load.
    ///
    /// Optional, and defaulted, for two reasons. Seventy-six construction sites build these by hand, and a
    /// required field would churn every one of them to state something most of them do not know. And the
    /// honest value for a hand-built session IS absent: claiming a device it was never read from would be
    /// worse than saying nothing. Readers treat nil as "ask", so provenance is a shortcut where the store
    /// supplied it and never a silent wrong answer where it did not. `Codable` decodes a missing key to nil,
    /// so persisted payloads written before this field stay readable.
    ///
    /// The WRITE never reads it. `upsertSleepSessions` takes its device as a separate argument, so
    /// setting this on a session being stored cannot route the row into another device's namespace,
    /// and a row always reads back stamped with the id it was actually written under.
    public let deviceId: String?
    public init(startTs: Int, endTs: Int, efficiency: Double?, restingHr: Int?,
                avgHrv: Double?, stagesJSON: String?, userEdited: Bool = false,
                startTsAdjusted: Int? = nil, stagingSparse: Bool? = nil,
                deviceId: String? = nil) {
        self.startTs = startTs; self.endTs = endTs
        self.efficiency = efficiency; self.restingHr = restingHr
        self.avgHrv = avgHrv; self.stagesJSON = stagesJSON
        self.userEdited = userEdited
        self.startTsAdjusted = startTsAdjusted
        self.deviceId = deviceId
        self.stagingSparse = stagingSparse
    }

    /// A copy re-keyed to `newStartTs`, every other field (including the stage segments) unchanged. Used by
    /// the #1284 generation-side onset keying to set the session's PK to the rounded 0x49 onset (the stable
    /// per-night anchor); the onset key differs from the end-anchored first-code time by at most the grid.
    public func withStartTs(_ newStartTs: Int) -> CachedSleepSession {
        CachedSleepSession(startTs: newStartTs, endTs: endTs, efficiency: efficiency, restingHr: restingHr,
                           avgHrv: avgHrv, stagesJSON: stagesJSON, userEdited: userEdited,
                           startTsAdjusted: startTsAdjusted, stagingSparse: stagingSparse,
                           // Carried: a re-keyed session is the same row from the same device, and
                           // dropping it here would turn a known provenance back into a store probe.
                           deviceId: deviceId)
    }
}

/// One cached daily-metrics row pulled from the server's /v1/daily. Natural key (deviceId, day).
public struct DailyMetric: Equatable, Codable, Sendable {
    public let day: String           // YYYY-MM-DD
    public let totalSleepMin: Double?
    public let efficiency: Double?
    public let deepMin: Double?
    public let remMin: Double?
    public let lightMin: Double?
    public let disturbances: Int?
    public let restingHr: Int?
    public let avgHrv: Double?
    public let recovery: Double?
    public let strain: Double?
    public let exerciseCount: Int?
    // In-sleep signal aggregates (v7 columns). All nullable; computed server-side.
    public let spo2Pct: Double?        // mean SpO2 (%) during sleep
    public let skinTempDevC: Double?   // skin-temperature deviation (°C) from baseline
    public let respRateBpm: Double?    // mean respiration rate (breaths/min) during sleep
    // On-device daily activity totals (v11 columns, APPROXIMATE estimates). Both nullable, so
    // imported/cloud rows that never carry them stay nil and old call sites are unaffected.
    public let steps: Int?             // daily/file step total from the cumulative @57 counter or activity import
    public let activeKcalEst: Double?  // whole-day HR-only calorie estimate (kcal)
    /// Distinct local-day seconds for which the on-device calorie estimate had a heart-rate sample.
    /// Nil for imported/legacy rows. This is coverage, not a calorie value, and is what allows the
    /// energy UI to top up only the genuinely unobserved basal seconds instead of guessing wear time
    /// from `activeKcalEst` itself (activity makes that quotient meaningless).
    public let energyCoverageSeconds: Int?
    // WHOOP 4.0 raw SpO2 PPG ADC means over detected sleep (v23 columns, #93). These are the RAW
    // red/IR optical channels banked on the v24 historical layout (spo2_red@68 / spo2_ir@70), NOT a
    // calibrated blood-oxygen % — that needs WHOOP's proprietary curve. Both nullable and on-device
    // only (imports/cloud never carry them), so old rows + non-4.0 nights stay nil and every existing
    // call site is unaffected.
    public let spo2Red: Int?           // mean raw red PPG ADC during detected sleep
    public let spo2Ir: Int?            // mean raw IR PPG ADC during detected sleep
    /// Nightly SDNN (ms — the Task Force 5-min SDNN INDEX: mean of per-5-min-segment SDNN, ddof=1). The
    /// BROAD autonomic-variability twin of `avgHrv` (which is RMSSD for the strap: the fast, vagal,
    /// "recovered today?" metric). The 5-min index — not a single whole-night SD — is stored deliberately:
    /// whole-night SD is dominated by the slow HR drift across sleep stages (reads 2-3× high) and is not
    /// comparable to a watch's short-window SDNN; the index is. v31 column, nullable: WHOOP/on-device nights
    /// compute it from the night's R-R (`HRVAnalyzer.sdnnIndex`); Apple rows mirror their own SDNN reading;
    /// Oura/other imports carry no SDNN so it stays nil.
    public let avgSdnn: Double?
    /// Nightly ABSOLUTE skin temperature (°C) — the wear-gated mean over the night's detected sleep, the
    /// value `skinTempDevC` is derived FROM (#1636).
    ///
    /// The engine already computed this on every scoring pass and threw it away once the deviation was
    /// taken, so a wearer could see "+0.5 Δ°C" with no way to learn what it moved from — and a febrile
    /// night reads as a small delta while the absolute reads as a fever. v40 column, nullable: nights
    /// scored before it shipped stay nil until a re-score re-derives them from the same raw samples.
    ///
    /// Distinct from `skinTempDevC`, which is bimodal — Apple imports write an ABSOLUTE wrist °C into that
    /// column and `SkinTempDisplay.isAbsoluteSkinTemp` separates them by magnitude. This column is
    /// unambiguous: it is always an absolute, written by the strap pipeline and the WHOOP CSV import (which
    /// derives that import's `skinTempDevC` from it).
    public let skinTempC: Double?
    /// Kotlin twin: `DailyMetric.sleepHrOnly`. Every session that night staged from heart rate alone.
    public let sleepHrOnly: Bool?
    public init(day: String, totalSleepMin: Double?, efficiency: Double?, deepMin: Double?,
                remMin: Double?, lightMin: Double?, disturbances: Int?, restingHr: Int?,
                avgHrv: Double?, recovery: Double?, strain: Double?, exerciseCount: Int?,
                spo2Pct: Double? = nil, skinTempDevC: Double? = nil, respRateBpm: Double? = nil,
                steps: Int? = nil, activeKcalEst: Double? = nil,
                spo2Red: Int? = nil, spo2Ir: Int? = nil, avgSdnn: Double? = nil,
                energyCoverageSeconds: Int? = nil,
                skinTempC: Double? = nil,
                sleepHrOnly: Bool? = nil) {
        self.day = day; self.totalSleepMin = totalSleepMin; self.efficiency = efficiency
        self.deepMin = deepMin; self.remMin = remMin; self.lightMin = lightMin
        self.disturbances = disturbances; self.restingHr = restingHr; self.avgHrv = avgHrv
        self.recovery = recovery; self.strain = strain; self.exerciseCount = exerciseCount
        self.spo2Pct = spo2Pct; self.skinTempDevC = skinTempDevC; self.respRateBpm = respRateBpm
        self.steps = steps; self.activeKcalEst = activeKcalEst
        self.spo2Red = spo2Red; self.spo2Ir = spo2Ir; self.avgSdnn = avgSdnn
        self.energyCoverageSeconds = energyCoverageSeconds
        self.skinTempC = skinTempC
        self.sleepHrOnly = sleepHrOnly
    }

    /// The freshest STRICTLY-PRIOR day that carries at least one overnight vital (HRV / resting HR /
    /// respiratory), or nil. This is the recovery-INDEPENDENT twin of the whole-row Charge carry: it never
    /// gates on `recovery != nil`, so a night whose recovery is null but which still recorded real HRV/RHR
    /// is a valid vitals source (the whole-row carry would skip it). It only supplies the FALLBACK — each
    /// vital is read today-first at the call site (`displayDay?.field ?? vitalsDay?.field`), so today's own
    /// value always wins and this never overrides it. `days` is oldest→newest.
    ///
    /// `todayKey` must be the future-clock-safe "today" key (the later of the logical/local day key,
    /// mirroring `Repository.widgetAnchor`'s `carriedKey`); the `$0.day < todayKey` bound (yyyy-MM-dd
    /// compares lexicographically) keeps only genuine prior days, so today's own still-forming row and any
    /// stray future-dated row (a bad-clock strap) can never be picked up as "last night's" vitals.
    public nonisolated static func lastVitalsDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { ($0.avgHrv != nil || $0.restingHr != nil || $0.respRateBpm != nil) && $0.day < todayKey })
    }

    /// PER-FIELD twin of `lastVitalsDay` for SpO₂: the freshest STRICTLY-PRIOR day with a non-nil `spo2Pct`.
    /// `lastVitalsDay`'s predicate only checks HRV / resting-HR / respiratory, so it can land on a row whose
    /// `spo2Pct` is nil (the on-device engine writes `spo2Pct = nil` — it banks only raw `spo2Red`/`spo2Ir`;
    /// only imported rows carry a percentage) while an OLDER imported row holds a real reading. Resolving
    /// SpO₂ per field keeps the Blood Oxygen card honest instead of "No Data". Same `$0.day < todayKey`
    /// future-clock guard as `lastVitalsDay`; `days` is oldest→newest. Byte-twin of the Android `lastSpo2Row`.
    public nonisolated static func lastSpo2Day(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.spo2Pct != nil && $0.day < todayKey })
    }

    /// PER-FIELD twin of `lastVitalsDay` for skin-temperature deviation. See `lastSpo2Day`. Byte-twin of the
    /// Android `lastSkinTempRow`.
    public nonisolated static func lastSkinTempDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.skinTempDevC != nil && $0.day < todayKey })
    }

    /// The freshest strictly-prior row carrying EITHER skin-temp number (#1844), so a surface can lead
    /// with the absolute and fall back to the deviation from ONE night rather than mixing two.
    ///
    /// The OR here is deliberate and is NOT the #1842 defect. That bug read field X off a row selected on
    /// (X or Y), so a row holding only Y blanked X. This selects a row for a value that is "whichever of
    /// the two this night has", and the caller reads both fields off THAT row and lets
    /// `SkinTempDisplay.leadReading` pick — so the chosen row always supplies the number shown, and an
    /// absolute is never paired with another night's deviation. `lastSkinTempDay` stays as-is for the
    /// deviation-only surfaces. Byte-twin of the Android `lastSkinTempReadingRow`.
    public nonisolated static func lastSkinTempReadingDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { ($0.skinTempC != nil || $0.skinTempDevC != nil) && $0.day < todayKey })
    }

    /// PER-FIELD HRV carry — the twin of `lastSpo2Day` for a field `lastVitalsDay` DOES check, which is
    /// precisely why it needs one. That predicate is an OR across HRV / resting-HR / respiratory, so it
    /// resolves the freshest row carrying ANY of the three — including a respiratory-only row whose
    /// `avgHrv` is nil. The HRV card then reads that nil and renders "—" while a tile carrying a different
    /// row shows a real number on the same screen (#1842). Resolving per field picks the freshest row that
    /// actually holds an HRV, the same correction `lastSpo2Day` and `lastSkinTempDay` already make.
    ///
    /// Deliberately NOT staleness-bounded, unlike `Repository.lastRespDay`: an old HRV/RHR carry is
    /// disclosed rather than suppressed — the call sites stamp the row's own date and `carriedCaption`
    /// relabels a weeks-old one to "Latest sleep" (#779). Respiratory took a hard bound instead because a
    /// single CSV import's value was reading as today's for a fortnight (#1331). Same `$0.day < todayKey`
    /// future-clock guard; `days` is oldest→newest. Byte-twin of the Android `lastHrvRow`.
    public nonisolated static func lastHrvDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.avgHrv != nil && $0.day < todayKey })
    }

    /// PER-FIELD resting-HR carry — twin of `lastHrvDay`, same OR-predicate cause and same unbounded-by-
    /// design carry (#1842). Byte-twin of the Android `lastRestingHrRow`.
    public nonisolated static func lastRestingHrDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        days.last(where: { $0.restingHr != nil && $0.day < todayKey })
    }
}

/// One workout. Natural key (deviceId, startTs, sport). All metric columns nullable.
/// `zonesJSON` is verbatim JSON of HR-zone percentages, stored as a string so the cache stays
/// schema-agnostic about the zone shape.
public struct WorkoutRow: Equatable, Codable, Sendable {
    public let startTs: Int          // unix seconds
    public let endTs: Int            // unix seconds
    public let sport: String
    public let source: String
    public let durationS: Double?
    public let energyKcal: Double?
    public let avgHr: Int?
    public let maxHr: Int?
    public let strain: Double?
    public let distanceM: Double?
    public let zonesJSON: String?
    public let notes: String?
    public let steps: Int?               // #1058: per-session steps (activity-file foot sports); nil otherwise
    /// NO DEFAULTS HERE, deliberately (#1444). Swift rebuilds a row field by field, so a defaulted
    /// parameter lets an existing call site keep compiling while it silently starts writing nothing.
    /// That is exactly how `steps` was dropped at six sites — two of which persisted the loss — with
    /// nothing in the read path able to tell "never had steps" from "had steps, then lost them".
    /// Requiring every field makes each call site state its intent and turns the next added column into
    /// a compile error instead of silent data loss. Keep it that way: add a field WITHOUT a default and
    /// fix the call sites the compiler points at. (Kotlin needs no equivalent rule because `copy()`
    /// carries unmentioned fields — but note that only protects a rebuild whose receiver IS the stored
    /// row, which is why the Android edit sheet lost `steps` anyway.)
    public init(startTs: Int, endTs: Int, sport: String, source: String, durationS: Double?,
                energyKcal: Double?, avgHr: Int?, maxHr: Int?, strain: Double?, distanceM: Double?,
                zonesJSON: String?, notes: String?, steps: Int?) {
        self.startTs = startTs; self.endTs = endTs; self.sport = sport; self.source = source
        self.durationS = durationS; self.energyKcal = energyKcal; self.avgHr = avgHr
        self.maxHr = maxHr; self.strain = strain; self.distanceM = distanceM
        self.zonesJSON = zonesJSON; self.notes = notes; self.steps = steps
    }
}
